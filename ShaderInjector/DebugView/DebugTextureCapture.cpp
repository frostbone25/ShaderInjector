#include "DebugView/DebugTextureCapture.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <memory>
#include <mutex>

#include <wrl/client.h>

#include "HookD3D12/HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderPass/RenderPassRuntime.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "StringHelper.h"

namespace DebugTextureCapture
{
	namespace
	{
		using Microsoft::WRL::ComPtr;

		//published selection plus its per-frame occurrence counter. Requests are never freed: hooks read the
		//pointer without a lock, and one small object per GUI change is negligible for a session.
		struct Request
		{
			Selection selection;
			mutable std::atomic<uint32_t> occurrenceCounter{0};
		};

		//a replaced preview texture stays alive until command lists that copied into it and overlay frames
		//that sampled it have retired; frames are a conservative stand-in for fences here.
		struct RetiredTexture
		{
			ComPtr<ID3D12Resource> resource;
			uint64_t retireFrame = 0;
		};

		//local copies of d3dcommon.h's debug-name GUIDs, so the DLL needs no dxguid.lib for two lookups.
		constexpr GUID debugObjectNameGuid = {0x429b8c22, 0x9188, 0x4b0c, {0x87, 0x42, 0xac, 0xb0, 0xbf, 0x85, 0xc2, 0x00}};
		constexpr GUID debugObjectNameWideGuid = {0x4cca5fd8, 0x921f, 0x42c8, {0x85, 0x66, 0x70, 0xca, 0xf2, 0xa9, 0xb7, 0x41}};

		constexpr uint64_t retiredTextureFrameDelay = 120;
		constexpr size_t descriptorRingSize = 8;
		constexpr D3D12_RESOURCE_STATES previewRestingState = D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE;

		std::mutex gRequestMutex;
		std::vector<std::unique_ptr<const Request>> gOwnedRequests;
		std::atomic<const Request*> gPublishedRequest = nullptr;
		std::atomic<bool> gActive = false;
		std::atomic<uint64_t> gFrameIndex = 1;
		std::atomic<uint32_t> gChannelView = static_cast<uint32_t>(ChannelView::RGB);
		std::atomic<bool> gFullscreen = false;
		std::atomic<uint32_t> gPreviewMip = 0;

		//guards the preview texture, its description, and the retire list (capture path and Present thread).
		std::mutex gCaptureMutex;
		ComPtr<ID3D12Resource> gPreviewTexture;
		uint64_t gPreviewGeneration = 0;
		DXGI_FORMAT gPreviewCopyFormat = DXGI_FORMAT_UNKNOWN;
		PreviewInfo gInfo;
		std::vector<RetiredTexture> gRetiredTextures;
		uint32_t gOccurrencesLastFrame = 0;

		//Present-thread only: overlay descriptors that show the preview.
		struct DescriptorSlot
		{
			D3D12_CPU_DESCRIPTOR_HANDLE cpu{};
			D3D12_GPU_DESCRIPTOR_HANDLE gpu{};
		};
		std::array<DescriptorSlot, descriptorRingSize> gDescriptorSlots{};
		uint64_t gDescriptorHeapGeneration = 0;
		bool gDescriptorSlotsAllocated = false;
		size_t gCurrentDescriptorSlot = 0;
		uint64_t gDescriptorTextureGeneration = 0;
		uint32_t gDescriptorChannelView = UINT32_MAX;
		uint32_t gDescriptorMip = UINT32_MAX;
		DXGI_FORMAT gDescriptorViewFormat = DXGI_FORMAT_UNKNOWN;
		bool gDescriptorValid = false;

		struct FormatTraits
		{
			//format the preview texture is created with (typeless where a family exists, so any view can be used).
			DXGI_FORMAT copyFormat = DXGI_FORMAT_UNKNOWN;
			//view used when the source gives no typed view format of its own.
			DXGI_FORMAT defaultViewFormat = DXGI_FORMAT_UNKNOWN;
			bool integer = false;
			bool supported = true;
		};

		FormatTraits Traits(DXGI_FORMAT copyFormat, DXGI_FORMAT defaultViewFormat, bool integer = false)
		{
			return {copyFormat, defaultViewFormat, integer, true};
		}

		FormatTraits GetFormatTraits(DXGI_FORMAT format)
		{
			switch (format)
			{
			case DXGI_FORMAT_R32G32B32A32_TYPELESS:
			case DXGI_FORMAT_R32G32B32A32_FLOAT:
				return Traits(DXGI_FORMAT_R32G32B32A32_TYPELESS, DXGI_FORMAT_R32G32B32A32_FLOAT);
			case DXGI_FORMAT_R32G32B32A32_UINT:
			case DXGI_FORMAT_R32G32B32A32_SINT:
				return Traits(DXGI_FORMAT_R32G32B32A32_TYPELESS, format, true);
			case DXGI_FORMAT_R32G32B32_TYPELESS:
			case DXGI_FORMAT_R32G32B32_FLOAT:
				return Traits(DXGI_FORMAT_R32G32B32_TYPELESS, DXGI_FORMAT_R32G32B32_FLOAT);
			case DXGI_FORMAT_R32G32B32_UINT:
			case DXGI_FORMAT_R32G32B32_SINT:
				return Traits(DXGI_FORMAT_R32G32B32_TYPELESS, format, true);
			case DXGI_FORMAT_R16G16B16A16_TYPELESS:
			case DXGI_FORMAT_R16G16B16A16_FLOAT:
			case DXGI_FORMAT_R16G16B16A16_UNORM:
			case DXGI_FORMAT_R16G16B16A16_SNORM:
				return Traits(DXGI_FORMAT_R16G16B16A16_TYPELESS, DXGI_FORMAT_R16G16B16A16_FLOAT);
			case DXGI_FORMAT_R16G16B16A16_UINT:
			case DXGI_FORMAT_R16G16B16A16_SINT:
				return Traits(DXGI_FORMAT_R16G16B16A16_TYPELESS, format, true);
			case DXGI_FORMAT_R32G32_TYPELESS:
			case DXGI_FORMAT_R32G32_FLOAT:
				return Traits(DXGI_FORMAT_R32G32_TYPELESS, DXGI_FORMAT_R32G32_FLOAT);
			case DXGI_FORMAT_R32G32_UINT:
			case DXGI_FORMAT_R32G32_SINT:
				return Traits(DXGI_FORMAT_R32G32_TYPELESS, format, true);
			case DXGI_FORMAT_R10G10B10A2_TYPELESS:
			case DXGI_FORMAT_R10G10B10A2_UNORM:
				return Traits(DXGI_FORMAT_R10G10B10A2_TYPELESS, DXGI_FORMAT_R10G10B10A2_UNORM);
			case DXGI_FORMAT_R10G10B10A2_UINT:
				return Traits(DXGI_FORMAT_R10G10B10A2_TYPELESS, format, true);
			case DXGI_FORMAT_R11G11B10_FLOAT:
				return Traits(format, format);
			case DXGI_FORMAT_R8G8B8A8_TYPELESS:
			case DXGI_FORMAT_R8G8B8A8_UNORM:
			case DXGI_FORMAT_R8G8B8A8_UNORM_SRGB:
			case DXGI_FORMAT_R8G8B8A8_SNORM:
				return Traits(DXGI_FORMAT_R8G8B8A8_TYPELESS, DXGI_FORMAT_R8G8B8A8_UNORM);
			case DXGI_FORMAT_R8G8B8A8_UINT:
			case DXGI_FORMAT_R8G8B8A8_SINT:
				return Traits(DXGI_FORMAT_R8G8B8A8_TYPELESS, format, true);
			case DXGI_FORMAT_R16G16_TYPELESS:
			case DXGI_FORMAT_R16G16_FLOAT:
			case DXGI_FORMAT_R16G16_UNORM:
			case DXGI_FORMAT_R16G16_SNORM:
				return Traits(DXGI_FORMAT_R16G16_TYPELESS, DXGI_FORMAT_R16G16_FLOAT);
			case DXGI_FORMAT_R16G16_UINT:
			case DXGI_FORMAT_R16G16_SINT:
				return Traits(DXGI_FORMAT_R16G16_TYPELESS, format, true);
			case DXGI_FORMAT_R32_TYPELESS:
			case DXGI_FORMAT_D32_FLOAT:
			case DXGI_FORMAT_R32_FLOAT:
				return Traits(DXGI_FORMAT_R32_TYPELESS, DXGI_FORMAT_R32_FLOAT);
			case DXGI_FORMAT_R32_UINT:
			case DXGI_FORMAT_R32_SINT:
				return Traits(DXGI_FORMAT_R32_TYPELESS, format, true);
			case DXGI_FORMAT_R8G8_TYPELESS:
			case DXGI_FORMAT_R8G8_UNORM:
			case DXGI_FORMAT_R8G8_SNORM:
				return Traits(DXGI_FORMAT_R8G8_TYPELESS, DXGI_FORMAT_R8G8_UNORM);
			case DXGI_FORMAT_R8G8_UINT:
			case DXGI_FORMAT_R8G8_SINT:
				return Traits(DXGI_FORMAT_R8G8_TYPELESS, format, true);
			case DXGI_FORMAT_R16_TYPELESS:
			case DXGI_FORMAT_R16_FLOAT:
				return Traits(DXGI_FORMAT_R16_TYPELESS, DXGI_FORMAT_R16_FLOAT);
			case DXGI_FORMAT_D16_UNORM:
			case DXGI_FORMAT_R16_UNORM:
			case DXGI_FORMAT_R16_SNORM:
				return Traits(DXGI_FORMAT_R16_TYPELESS, DXGI_FORMAT_R16_UNORM);
			case DXGI_FORMAT_R16_UINT:
			case DXGI_FORMAT_R16_SINT:
				return Traits(DXGI_FORMAT_R16_TYPELESS, format, true);
			case DXGI_FORMAT_R8_TYPELESS:
			case DXGI_FORMAT_R8_UNORM:
			case DXGI_FORMAT_R8_SNORM:
				return Traits(DXGI_FORMAT_R8_TYPELESS, DXGI_FORMAT_R8_UNORM);
			case DXGI_FORMAT_R8_UINT:
			case DXGI_FORMAT_R8_SINT:
				return Traits(DXGI_FORMAT_R8_TYPELESS, format, true);
			case DXGI_FORMAT_A8_UNORM:
			case DXGI_FORMAT_R9G9B9E5_SHAREDEXP:
			case DXGI_FORMAT_B5G6R5_UNORM:
			case DXGI_FORMAT_B5G5R5A1_UNORM:
				return Traits(format, format);
			case DXGI_FORMAT_B8G8R8A8_TYPELESS:
			case DXGI_FORMAT_B8G8R8A8_UNORM:
			case DXGI_FORMAT_B8G8R8A8_UNORM_SRGB:
				return Traits(DXGI_FORMAT_B8G8R8A8_TYPELESS, DXGI_FORMAT_B8G8R8A8_UNORM);
			case DXGI_FORMAT_B8G8R8X8_TYPELESS:
			case DXGI_FORMAT_B8G8R8X8_UNORM:
			case DXGI_FORMAT_B8G8R8X8_UNORM_SRGB:
				return Traits(DXGI_FORMAT_B8G8R8X8_TYPELESS, DXGI_FORMAT_B8G8R8X8_UNORM);
			case DXGI_FORMAT_BC1_TYPELESS:
			case DXGI_FORMAT_BC1_UNORM:
			case DXGI_FORMAT_BC1_UNORM_SRGB:
				return Traits(DXGI_FORMAT_BC1_TYPELESS, DXGI_FORMAT_BC1_UNORM);
			case DXGI_FORMAT_BC2_TYPELESS:
			case DXGI_FORMAT_BC2_UNORM:
			case DXGI_FORMAT_BC2_UNORM_SRGB:
				return Traits(DXGI_FORMAT_BC2_TYPELESS, DXGI_FORMAT_BC2_UNORM);
			case DXGI_FORMAT_BC3_TYPELESS:
			case DXGI_FORMAT_BC3_UNORM:
			case DXGI_FORMAT_BC3_UNORM_SRGB:
				return Traits(DXGI_FORMAT_BC3_TYPELESS, DXGI_FORMAT_BC3_UNORM);
			case DXGI_FORMAT_BC4_TYPELESS:
			case DXGI_FORMAT_BC4_UNORM:
			case DXGI_FORMAT_BC4_SNORM:
				return Traits(DXGI_FORMAT_BC4_TYPELESS, DXGI_FORMAT_BC4_UNORM);
			case DXGI_FORMAT_BC5_TYPELESS:
			case DXGI_FORMAT_BC5_UNORM:
			case DXGI_FORMAT_BC5_SNORM:
				return Traits(DXGI_FORMAT_BC5_TYPELESS, DXGI_FORMAT_BC5_UNORM);
			case DXGI_FORMAT_BC6H_TYPELESS:
			case DXGI_FORMAT_BC6H_UF16:
			case DXGI_FORMAT_BC6H_SF16:
				return Traits(DXGI_FORMAT_BC6H_TYPELESS, DXGI_FORMAT_BC6H_UF16);
			case DXGI_FORMAT_BC7_TYPELESS:
			case DXGI_FORMAT_BC7_UNORM:
			case DXGI_FORMAT_BC7_UNORM_SRGB:
				return Traits(DXGI_FORMAT_BC7_TYPELESS, DXGI_FORMAT_BC7_UNORM);
			default:
				//planar depth/stencil, video and unknown formats.
				return {DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN, false, false};
			}
		}

		//pick a typed view in the source's family; typeless or depth hints fall back to the family default.
		DXGI_FORMAT ResolveViewFormat(DXGI_FORMAT resourceFormat, DXGI_FORMAT viewFormatHint, FormatTraits& outTraits)
		{
			outTraits = GetFormatTraits(resourceFormat);
			if (!outTraits.supported)
				return DXGI_FORMAT_UNKNOWN;

			if (viewFormatHint != DXGI_FORMAT_UNKNOWN && viewFormatHint != resourceFormat)
			{
				const FormatTraits hintTraits = GetFormatTraits(viewFormatHint);
				if (hintTraits.supported && hintTraits.copyFormat == outTraits.copyFormat)
				{
					outTraits.integer = hintTraits.integer;
					if (viewFormatHint != hintTraits.copyFormat && viewFormatHint != DXGI_FORMAT_D32_FLOAT &&
						viewFormatHint != DXGI_FORMAT_D16_UNORM)
						return viewFormatHint;
					return hintTraits.defaultViewFormat;
				}
			}

			if (resourceFormat != outTraits.copyFormat && resourceFormat != DXGI_FORMAT_D32_FLOAT &&
				resourceFormat != DXGI_FORMAT_D16_UNORM)
				return resourceFormat;
			return outTraits.defaultViewFormat;
		}

		const Request* CurrentRequest()
		{
			return gPublishedRequest.load(std::memory_order_acquire);
		}

		//true when this execution is the one the selection asked for.
		bool ClaimOccurrence(const Request& request)
		{
			const uint32_t occurrence = request.occurrenceCounter.fetch_add(1, std::memory_order_relaxed);
			return request.selection.everyOccurrence || occurrence == request.selection.occurrence;
		}

		std::string ReadResourceName(ID3D12Resource* resource)
		{
			wchar_t name[128]{};
			UINT nameSize = sizeof(name) - sizeof(wchar_t);
			if (FAILED(resource->GetPrivateData(debugObjectNameWideGuid, &nameSize, name)))
			{
				char narrowName[128]{};
				UINT narrowSize = sizeof(narrowName) - 1;
				if (FAILED(resource->GetPrivateData(debugObjectNameGuid, &narrowSize, narrowName)))
					return {};
				return std::string(narrowName, strnlen_s(narrowName, sizeof(narrowName)));
			}
			return StringHelper::WideToUtf8(std::wstring(name, wcsnlen_s(name, _countof(name))));
		}

		void SetStatus(const std::string& status)
		{
			std::lock_guard<std::mutex> lock(gCaptureMutex);
			gInfo.status = status;
		}

		const char* StateName(D3D12_RESOURCE_STATES state)
		{
			if (state == D3D12_RESOURCE_STATE_RENDER_TARGET)
				return "RenderTarget";
			if (state == (D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE | D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE))
				return "ShaderResource (pixel + non-pixel)";
			if (state == D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE)
				return "PixelShaderResource";
			if (state == D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE)
				return "NonPixelShaderResource";
			if (state == D3D12_RESOURCE_STATE_UNORDERED_ACCESS)
				return "UnorderedAccess";
			if (state == D3D12_RESOURCE_STATE_COPY_SOURCE)
				return "CopySource";
			if (state == D3D12_RESOURCE_STATE_COMMON)
				return "Common";
			return "Other";
		}

		//which subresources of the source the capture copies.
		struct CaptureRange
		{
			//first source mip copied; it lands in preview mip 0.
			uint32_t firstMip = 0;
			//1 for a bound render target (only its RTV mip is known to be RENDER_TARGET); the whole chain for
			//injector textures, whose subresources all rest in TextureView::initialState.
			uint32_t mipCount = 1;
		};

		constexpr uint32_t maximumCapturedMips = D3D12_REQ_MIP_LEVELS;

		//d3dx12.h's D3D12CalcSubresource without the extra header (plane slices are not previewed).
		UINT SubresourceIndex(uint32_t mip, uint32_t arraySlice, uint32_t mipLevels)
		{
			return mip + arraySlice * mipLevels;
		}

		//record barrier -> copy (or resolve) -> barrier on the game's command list. The source returns to
		//sourceState and the preview texture rests in PIXEL_SHADER_RESOURCE between command lists.
		void RecordCapture(
			ID3D12GraphicsCommandList* commandList,
			ID3D12Resource* source,
			D3D12_RESOURCE_STATES sourceState,
			DXGI_FORMAT viewFormatHint,
			CaptureRange range,
			const std::string& sourceLabel,
			const RenderPass::ActiveViewRegion& viewRegion)
		{
			if (!commandList || !source)
				return;

			const D3D12_RESOURCE_DESC description = source->GetDesc();
			if (description.Dimension != D3D12_RESOURCE_DIMENSION_TEXTURE2D)
			{
				SetStatus(sourceLabel + ": only 2D textures can be previewed.");
				return;
			}

			FormatTraits traits{};
			const DXGI_FORMAT viewFormat = ResolveViewFormat(description.Format, viewFormatHint, traits);
			if (!traits.supported || viewFormat == DXGI_FORMAT_UNKNOWN)
			{
				SetStatus(sourceLabel + ": format " + std::to_string(static_cast<int>(description.Format)) + " cannot be previewed (planar depth/stencil, video or unknown).");
				return;
			}
			if (traits.integer)
			{
				SetStatus(sourceLabel + ": integer formats cannot be sampled by the overlay.");
				return;
			}

			const bool multisampled = description.SampleDesc.Count > 1;
			if (multisampled && (traits.copyFormat == DXGI_FORMAT_BC1_TYPELESS || description.Format == DXGI_FORMAT_D32_FLOAT))
			{
				SetStatus(sourceLabel + ": this multisampled format cannot be resolved.");
				return;
			}

			const uint32_t sourceMipLevels = (std::max)(1u, static_cast<uint32_t>(description.MipLevels));
			range.firstMip = (std::min)(range.firstMip, sourceMipLevels - 1);
			range.mipCount = (std::clamp)(range.mipCount, 1u, (std::min)(sourceMipLevels - range.firstMip, maximumCapturedMips));
			const uint64_t previewWidth = (std::max)(1ull, static_cast<unsigned long long>(description.Width >> range.firstMip));
			const uint32_t previewHeight = (std::max)(1u, description.Height >> range.firstMip);

			ComPtr<ID3D12Resource> preview;
			{
				std::lock_guard<std::mutex> lock(gCaptureMutex);
				bool recreate = !gPreviewTexture || gPreviewCopyFormat != traits.copyFormat;
				if (!recreate)
				{
					const D3D12_RESOURCE_DESC previewDescription = gPreviewTexture->GetDesc();
					recreate = previewDescription.Width != previewWidth || previewDescription.Height != previewHeight ||
							   previewDescription.MipLevels != range.mipCount;
				}

				if (recreate)
				{
					ComPtr<ID3D12Device> device;
					if (FAILED(source->GetDevice(IID_PPV_ARGS(&device))))
					{
						gInfo.status = sourceLabel + ": could not query the device.";
						return;
					}

					D3D12_RESOURCE_DESC previewDescription{};
					previewDescription.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
					previewDescription.Width = previewWidth;
					previewDescription.Height = previewHeight;
					previewDescription.DepthOrArraySize = 1;
					previewDescription.MipLevels = static_cast<UINT16>(range.mipCount);
					previewDescription.Format = traits.copyFormat;
					previewDescription.SampleDesc.Count = 1;
					previewDescription.Layout = D3D12_TEXTURE_LAYOUT_UNKNOWN;

					D3D12_HEAP_PROPERTIES heapProperties{};
					heapProperties.Type = D3D12_HEAP_TYPE_DEFAULT;

					ComPtr<ID3D12Resource> created;
					HRESULT result = E_FAIL;
					{
						//the injector's own allocation must not enter the resource-tracking hooks.
						HookD3D12::ScopedRenderPassInjection injectionScope;
						result = device->CreateCommittedResource(&heapProperties, D3D12_HEAP_FLAG_NONE, &previewDescription, previewRestingState, nullptr, IID_PPV_ARGS(&created));
					}
					if (FAILED(result))
					{
						gInfo.status = sourceLabel + ": could not create the preview texture (" + StringHelper::FormatHRESULT(result) + ").";
						return;
					}
					created->SetName(L"ShaderInjector Debug Preview");

					if (gPreviewTexture)
						gRetiredTextures.push_back({gPreviewTexture, gFrameIndex.load(std::memory_order_relaxed)});
					gPreviewTexture = created;
					gPreviewCopyFormat = traits.copyFormat;
					++gPreviewGeneration;
					gInfo.available = false;
				}

				preview = gPreviewTexture;

				//describe what the copy shows; the name lookup only runs when the source changes.
				if (gInfo.resourcePointer != reinterpret_cast<uint64_t>(source) || gInfo.sourceLabel != sourceLabel)
					gInfo.resourceName = ReadResourceName(source);
				gInfo.sourceLabel = sourceLabel;
				gInfo.resourcePointer = reinterpret_cast<uint64_t>(source);
				gInfo.width = static_cast<uint32_t>(description.Width);
				gInfo.height = description.Height;
				gInfo.depthOrArraySize = description.DepthOrArraySize;
				gInfo.mipLevels = description.MipLevels;
				gInfo.sampleCount = description.SampleDesc.Count;
				gInfo.resourceFormat = description.Format;
				gInfo.viewFormat = viewFormat;
				gInfo.sourceState = StateName(sourceState);
				gInfo.capturedFirstMip = range.firstMip;
				gInfo.capturedMipLevels = range.mipCount;
				gInfo.viewFractionX = (std::clamp)(viewRegion.fractionX, 0.0f, 1.0f);
				gInfo.viewFractionY = (std::clamp)(viewRegion.fractionY, 0.0f, 1.0f);
				gInfo.status.clear();
				gInfo.available = true;
				++gInfo.captureCount;
				gInfo.lastCaptureFrame = gFrameIndex.load(std::memory_order_relaxed);
			}

			HookD3D12::ScopedRenderPassInjection injectionScope;
			D3D12_RESOURCE_STATES sourceCopyState = D3D12_RESOURCE_STATE_COPY_SOURCE;
			D3D12_RESOURCE_STATES previewCopyState = D3D12_RESOURCE_STATE_COPY_DEST;
			if (multisampled)
			{
				sourceCopyState = D3D12_RESOURCE_STATE_RESOLVE_SOURCE;
				previewCopyState = D3D12_RESOURCE_STATE_RESOLVE_DEST;
			}

			//one barrier per copied source mip (array slice 0 only) plus one for the whole preview texture.
			std::array<D3D12_RESOURCE_BARRIER, maximumCapturedMips + 1> barriers{};
			UINT barrierCount = 0;
			if (sourceState != sourceCopyState)
			{
				for (uint32_t mipOffset = 0; mipOffset < range.mipCount; ++mipOffset)
				{
					D3D12_RESOURCE_BARRIER& barrier = barriers[barrierCount++];
					barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
					barrier.Transition.pResource = source;
					barrier.Transition.Subresource = SubresourceIndex(range.firstMip + mipOffset, 0, sourceMipLevels);
					barrier.Transition.StateBefore = sourceState;
					barrier.Transition.StateAfter = sourceCopyState;
				}
			}
			{
				D3D12_RESOURCE_BARRIER& barrier = barriers[barrierCount++];
				barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
				barrier.Transition.pResource = preview.Get();
				barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
				barrier.Transition.StateBefore = previewRestingState;
				barrier.Transition.StateAfter = previewCopyState;
			}
			commandList->ResourceBarrier(barrierCount, barriers.data());

			if (multisampled)
				commandList->ResolveSubresource(preview.Get(), 0, source, 0, viewFormat);
			else
			{
				for (uint32_t mipOffset = 0; mipOffset < range.mipCount; ++mipOffset)
				{
					D3D12_TEXTURE_COPY_LOCATION destination{};
					destination.pResource = preview.Get();
					destination.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
					destination.SubresourceIndex = mipOffset;
					D3D12_TEXTURE_COPY_LOCATION sourceLocation{};
					sourceLocation.pResource = source;
					sourceLocation.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
					sourceLocation.SubresourceIndex = SubresourceIndex(range.firstMip + mipOffset, 0, sourceMipLevels);
					commandList->CopyTextureRegion(&destination, 0, 0, 0, &sourceLocation, nullptr);
				}
			}

			for (UINT barrierIndex = 0; barrierIndex < barrierCount; ++barrierIndex)
				std::swap(barriers[barrierIndex].Transition.StateBefore, barriers[barrierIndex].Transition.StateAfter);
			commandList->ResourceBarrier(barrierCount, barriers.data());
		}

		//a game render target bound at a graphics boundary is in RENDER_TARGET state for the draw.
		void CaptureBoundRenderTarget(
			ID3D12GraphicsCommandList* commandList,
			const std::vector<RenderPass::ResourceBindingDiagnostic>& outputBindings,
			uint32_t renderTargetSlot,
			const std::string& sourceLabel,
			const RenderPass::ActiveViewRegion& viewRegion)
		{
			for (const RenderPass::ResourceBindingDiagnostic& binding : outputBindings)
			{
				if (binding.bindingType != "RTV" || binding.descriptorIndex != renderTargetSlot)
					continue;

				RenderPass::ResourceBindingDiagnostic metadata{};
				if (!binding.cpuDescriptorHandle ||
					!RenderPassResourceRegistry::ResolveDescriptor({static_cast<SIZE_T>(binding.cpuDescriptorHandle)}, metadata) ||
					!metadata.resourcePointer)
				{
					SetStatus(sourceLabel + ": the bound RTV was never registered, so its texture is unknown (enable Debug Views before the game creates it).");
					return;
				}

				//other mips of a game texture can be in any state, so only the mip this RTV writes is copied.
				CaptureRange range{};
				range.firstMip = metadata.descriptorMostDetailedMip;
				range.mipCount = 1;
				RecordCapture(
					commandList,
					reinterpret_cast<ID3D12Resource*>(metadata.resourcePointer),
					D3D12_RESOURCE_STATE_RENDER_TARGET,
					static_cast<DXGI_FORMAT>(metadata.resourceFormat),
					range,
					sourceLabel,
					viewRegion);
				return;
			}

			SetStatus(sourceLabel + ": no render target is bound in slot " + std::to_string(renderTargetSlot) + ".");
		}

		void CaptureTextureView(
			ID3D12GraphicsCommandList* commandList,
			const RenderPassTexturePool::TextureView& texture,
			const std::string& sourceLabel,
			const RenderPass::ActiveViewRegion& viewRegion)
		{
			if (!texture.resource)
			{
				SetStatus(sourceLabel + ": the texture has not been allocated yet.");
				return;
			}

			//injector textures keep every subresource in initialState between passes, so the whole chain is copied.
			CaptureRange range{};
			range.mipCount = maximumCapturedMips;
			RecordCapture(commandList, texture.resource.Get(), texture.initialState, texture.description.shaderViewFormat, range, sourceLabel, viewRegion);
		}

		void PublishRequestLocked(const Selection& selection)
		{
			auto request = std::make_unique<Request>();
			request->selection = selection;
			const Request* requestPointer = request.get();
			gOwnedRequests.push_back(std::move(request));
			gPublishedRequest.store(requestPointer, std::memory_order_release);

			const bool active = selection.live && selection.kind != SourceKind::None && !selection.id.empty();
			gActive.store(active, std::memory_order_release);

			//shader targets need an After boundary on their draws; passes already run at theirs and only need
			//the bound render targets tracked.
			RenderPassRuntime::SetDebugCaptureTracking(active, active && selection.kind == SourceKind::ShaderTarget);
		}

		UINT ComponentMapping(ChannelView channelView)
		{
			constexpr uint32_t one = D3D12_SHADER_COMPONENT_MAPPING_FORCE_VALUE_1;
			switch (channelView)
			{
			case ChannelView::RGBA:
				return D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
			case ChannelView::Red:
				return D3D12_ENCODE_SHADER_4_COMPONENT_MAPPING(0, 0, 0, one);
			case ChannelView::Green:
				return D3D12_ENCODE_SHADER_4_COMPONENT_MAPPING(1, 1, 1, one);
			case ChannelView::Blue:
				return D3D12_ENCODE_SHADER_4_COMPONENT_MAPPING(2, 2, 2, one);
			case ChannelView::Alpha:
				return D3D12_ENCODE_SHADER_4_COMPONENT_MAPPING(3, 3, 3, one);
			case ChannelView::RGB:
			default:
				return D3D12_ENCODE_SHADER_4_COMPONENT_MAPPING(0, 1, 2, one);
			}
		}
	} //namespace

	void SetSelection(const Selection& selection)
	{
		std::lock_guard<std::mutex> lock(gRequestMutex);
		const Request* current = CurrentRequest();
		if (current && current->selection.kind == selection.kind && current->selection.id == selection.id &&
			current->selection.outputIndex == selection.outputIndex && current->selection.occurrence == selection.occurrence &&
			current->selection.everyOccurrence == selection.everyOccurrence && current->selection.live == selection.live)
		{
			return;
		}

		//a different source must not keep showing the previous one's image.
		if (!current || current->selection.kind != selection.kind || current->selection.id != selection.id ||
			current->selection.outputIndex != selection.outputIndex)
		{
			gPreviewMip.store(0, std::memory_order_relaxed);
			std::lock_guard<std::mutex> captureLock(gCaptureMutex);
			gInfo.available = false;
			gInfo.status.clear();
			gInfo.captureCount = 0;
			gInfo.lastCaptureFrame = 0;
		}

		PublishRequestLocked(selection);
	}

	Selection GetSelection()
	{
		const Request* request = CurrentRequest();
		if (!request)
			return {};
		return request->selection;
	}

	void SetChannelView(ChannelView channelView)
	{
		gChannelView.store(static_cast<uint32_t>(channelView), std::memory_order_relaxed);
	}

	ChannelView GetChannelView()
	{
		return static_cast<ChannelView>(gChannelView.load(std::memory_order_relaxed));
	}

	void SetFullscreen(bool fullscreen)
	{
		gFullscreen.store(fullscreen, std::memory_order_relaxed);
	}

	bool IsFullscreen()
	{
		return gFullscreen.load(std::memory_order_relaxed);
	}

	void SetPreviewMip(uint32_t mip)
	{
		gPreviewMip.store(mip, std::memory_order_relaxed);
	}

	uint32_t GetPreviewMip()
	{
		return gPreviewMip.load(std::memory_order_relaxed);
	}

	void Disable()
	{
		{
			std::lock_guard<std::mutex> requestLock(gRequestMutex);
			PublishRequestLocked({});
		}
		gFullscreen.store(false, std::memory_order_relaxed);
		gPreviewMip.store(0, std::memory_order_relaxed);

		//command lists recorded this frame may still copy into the texture: retire it instead of releasing it.
		std::lock_guard<std::mutex> lock(gCaptureMutex);
		if (gPreviewTexture)
			gRetiredTextures.push_back({gPreviewTexture, gFrameIndex.load(std::memory_order_relaxed)});
		gPreviewTexture.Reset();
		gPreviewCopyFormat = DXGI_FORMAT_UNKNOWN;
		++gPreviewGeneration;
		gInfo = {};
		gDescriptorValid = false;
	}

	void AdvanceFrame()
	{
		const uint64_t frameIndex = gFrameIndex.fetch_add(1, std::memory_order_relaxed) + 1;
		const Request* request = CurrentRequest();
		uint32_t occurrences = 0;
		if (request)
			occurrences = request->occurrenceCounter.exchange(0, std::memory_order_relaxed);

		std::lock_guard<std::mutex> lock(gCaptureMutex);
		gOccurrencesLastFrame = occurrences;
		if (gRetiredTextures.empty())
			return;
		gRetiredTextures.erase(
			std::remove_if(gRetiredTextures.begin(), gRetiredTextures.end(), [frameIndex](const RetiredTexture& retired)
						   { return frameIndex - retired.retireFrame > retiredTextureFrameDelay; }),
			gRetiredTextures.end());
	}

	PreviewInfo GetPreview()
	{
		PreviewInfo info;
		ComPtr<ID3D12Resource> preview;
		uint64_t previewGeneration = 0;
		{
			std::lock_guard<std::mutex> lock(gCaptureMutex);
			info = gInfo;
			info.currentFrame = gFrameIndex.load(std::memory_order_relaxed);
			info.occurrencesLastFrame = gOccurrencesLastFrame;
			preview = gPreviewTexture;
			previewGeneration = gPreviewGeneration;
		}

		if (!info.available || !preview)
		{
			info.textureId = 0;
			return info;
		}

		//the overlay heap is recreated on swap-chain resize; slots from an older heap are gone.
		const uint64_t heapGeneration = HookD3D12::GetOverlayDescriptorHeapGeneration();
		if (!gDescriptorSlotsAllocated || gDescriptorHeapGeneration != heapGeneration)
		{
			gDescriptorSlotsAllocated = true;
			gDescriptorHeapGeneration = heapGeneration;
			gDescriptorValid = false;
			for (DescriptorSlot& slot : gDescriptorSlots)
			{
				if (!HookD3D12::AllocateOverlayShaderResourceDescriptor(slot.cpu, slot.gpu))
				{
					gDescriptorSlotsAllocated = false;
					break;
				}
			}
			if (!gDescriptorSlotsAllocated)
			{
				info.textureId = 0;
				info.status = "The overlay descriptor heap has no free slot for the preview.";
				return info;
			}
		}

		const uint32_t channelView = gChannelView.load(std::memory_order_relaxed);
		const uint32_t mip = (std::min)(gPreviewMip.load(std::memory_order_relaxed), (std::max)(1u, info.capturedMipLevels) - 1);
		info.previewMip = mip;
		info.previewWidth = (std::max)(1u, info.width >> (info.capturedFirstMip + mip));
		info.previewHeight = (std::max)(1u, info.height >> (info.capturedFirstMip + mip));
		if (!gDescriptorValid || gDescriptorTextureGeneration != previewGeneration ||
			gDescriptorChannelView != channelView || gDescriptorViewFormat != info.viewFormat || gDescriptorMip != mip)
		{
			//rotate slots: an overlay frame still in flight may be sampling the previous descriptor.
			gCurrentDescriptorSlot = (gCurrentDescriptorSlot + 1) % descriptorRingSize;
			ComPtr<ID3D12Device> device;
			if (FAILED(preview->GetDevice(IID_PPV_ARGS(&device))))
			{
				info.textureId = 0;
				return info;
			}

			D3D12_SHADER_RESOURCE_VIEW_DESC viewDescription{};
			viewDescription.Format = info.viewFormat;
			viewDescription.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
			viewDescription.Shader4ComponentMapping = ComponentMapping(static_cast<ChannelView>(channelView));
			viewDescription.Texture2D.MostDetailedMip = mip;
			viewDescription.Texture2D.MipLevels = 1;
			{
				HookD3D12::ScopedRenderPassInjection injectionScope;
				device->CreateShaderResourceView(preview.Get(), &viewDescription, gDescriptorSlots[gCurrentDescriptorSlot].cpu);
			}

			gDescriptorTextureGeneration = previewGeneration;
			gDescriptorChannelView = channelView;
			gDescriptorMip = mip;
			gDescriptorViewFormat = info.viewFormat;
			gDescriptorValid = true;
		}

		info.textureId = gDescriptorSlots[gCurrentDescriptorSlot].gpu.ptr;
		return info;
	}

	std::vector<OutputOption> GetRenderPassOutputs(const RenderPass::RenderPassDisk& renderPass)
	{
		std::vector<OutputOption> options;
		for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
		{
			if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId.empty())
				continue;
			OutputOption option;
			option.resourceId = output.resourceId;
			option.label = output.resourceId;
			if (!output.hlslName.empty())
				option.label += " (" + output.hlslName + ")";
			options.push_back(std::move(option));
		}

		if (RenderPass::ResolvePassOperation(renderPass) == RenderPass::PassOperation::MipChain)
		{
			OutputOption option;
			option.resourceId = RenderPass::MipChainOutputResourceId(renderPass);
			option.label = option.resourceId + " (generated mip chain, mip 0)";
			option.mipChainOutput = true;
			options.push_back(std::move(option));
		}

		for (uint32_t slot = 0; slot < D3D12_SIMULTANEOUS_RENDER_TARGET_COUNT; ++slot)
		{
			OutputOption option;
			option.label = "Bound game render target " + std::to_string(slot);
			option.gameRenderTarget = true;
			option.renderTargetSlot = slot;
			options.push_back(std::move(option));
		}

		return options;
	}

	void ReleaseResources()
	{
		{
			std::lock_guard<std::mutex> requestLock(gRequestMutex);
			PublishRequestLocked({});
		}

		std::lock_guard<std::mutex> lock(gCaptureMutex);
		gPreviewTexture.Reset();
		gRetiredTextures.clear();
		gInfo = {};
		gDescriptorValid = false;
	}

	bool IsActive()
	{
		return gActive.load(std::memory_order_relaxed);
	}

	bool WantsShaderTarget(const RenderPassRuntime::ShaderTargetBinding& binding)
	{
		const Request* request = CurrentRequest();
		return request && gActive.load(std::memory_order_relaxed) && request->selection.kind == SourceKind::ShaderTarget &&
			   binding.type != ShaderTarget::ComputeShader && request->selection.id == binding.name;
	}

	void CaptureShaderTargetOutput(
		ID3D12GraphicsCommandList* commandList,
		const RenderPassRuntime::ShaderTargetBinding& binding,
		const std::vector<RenderPass::ResourceBindingDiagnostic>& outputBindings,
		const RenderPass::ActiveViewRegion& viewRegion)
	{
		const Request* request = CurrentRequest();
		if (!request || !WantsShaderTarget(binding) || !ClaimOccurrence(*request))
			return;

		const uint32_t slot = request->selection.outputIndex;
		CaptureBoundRenderTarget(commandList, outputBindings, slot, "Shader target " + binding.name + ", render target " + std::to_string(slot), viewRegion);
	}

	void CaptureRenderPassOutputs(
		ID3D12GraphicsCommandList* commandList,
		const RenderPass::RenderPassDisk& renderPass,
		bool executionSucceeded,
		bool computePipeline,
		const std::vector<RenderPass::ResourceBindingDiagnostic>& outputBindings,
		const RenderPassTexturePool::TextureView& generatedMipTexture,
		const RenderPass::ActiveViewRegion& viewRegion)
	{
		//explicit-size textures (exposure or view history) don't follow the view; show them whole.
		const auto regionFor = [&](const std::string& resourceId)
		{
			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
			{
				if (definition.id == resourceId && definition.reuseFromResourceId.empty() && !definition.texture.matchReferenceTexture &&
					definition.texture.resolution.mode == ShaderResource::ResolutionMode::Explicit)
					return RenderPass::ActiveViewRegion{};
			}
			return viewRegion;
		};
		const Request* request = CurrentRequest();
		if (!request || !executionSucceeded || !gActive.load(std::memory_order_relaxed))
			return;

		const Selection& selection = request->selection;
		if (selection.kind == SourceKind::RenderPass)
		{
			if (selection.id != renderPass.id)
				return;

			//resolve the index exactly as GetRenderPassOutputs lists it, without building the labels.
			uint32_t index = 0;
			for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
			{
				if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId.empty())
					continue;
				if (index++ != selection.outputIndex)
					continue;
				if (!ClaimOccurrence(*request))
					return;
				RenderPassTexturePool::TextureView texture;
				if (!RenderPassTexturePool::GetTexture(output.resourceId, ShaderResource::TemporalView::Current, texture))
				{
					SetStatus("Render pass " + renderPass.name + ": " + output.resourceId + " is not allocated.");
					return;
				}
				CaptureTextureView(commandList, texture, "Render pass " + renderPass.name + ", output " + output.resourceId, regionFor(output.resourceId));
				return;
			}

			if (RenderPass::ResolvePassOperation(renderPass) == RenderPass::PassOperation::MipChain)
			{
				if (index++ == selection.outputIndex)
				{
					if (ClaimOccurrence(*request))
						CaptureTextureView(commandList, generatedMipTexture, "Render pass " + renderPass.name + ", generated mip chain", viewRegion);
					return;
				}
			}

			const uint32_t slot = selection.outputIndex - index;
			if (selection.outputIndex < index || slot >= D3D12_SIMULTANEOUS_RENDER_TARGET_COUNT)
				return;
			if (computePipeline)
			{
				SetStatus("Render pass " + renderPass.name + " runs at a compute dispatch, which has no bound render targets.");
				return;
			}
			if (!ClaimOccurrence(*request))
				return;
			CaptureBoundRenderTarget(commandList, outputBindings, slot, "Render pass " + renderPass.name + ", game render target " + std::to_string(slot), viewRegion);
			return;
		}

		if (selection.kind != SourceKind::RenderTexture)
			return;

		for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
		{
			if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId != selection.id)
				continue;
			if (!ClaimOccurrence(*request))
				return;
			RenderPassTexturePool::TextureView texture;
			if (!RenderPassTexturePool::GetTexture(output.resourceId, ShaderResource::TemporalView::Current, texture))
			{
				SetStatus("Render texture " + output.resourceId + " is not allocated.");
				return;
			}
			CaptureTextureView(commandList, texture, "Render texture " + output.resourceId + " (written by " + renderPass.name + ")", regionFor(output.resourceId));
			return;
		}

		if (RenderPass::ResolvePassOperation(renderPass) == RenderPass::PassOperation::MipChain &&
			RenderPass::MipChainOutputResourceId(renderPass) == selection.id && ClaimOccurrence(*request))
		{
			CaptureTextureView(commandList, generatedMipTexture, "Render texture " + selection.id + " (mip chain of " + renderPass.name + ")", viewRegion);
		}
	}
} //namespace DebugTextureCapture

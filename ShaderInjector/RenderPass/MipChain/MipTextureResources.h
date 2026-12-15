#pragma once

#include <string>

#include <d3d12.h>
#include <wrl/client.h>

namespace RenderPassMipChain
{
	//own the generated mip texture and all views used to read or write its levels.
	struct MipTextureResources
	{
		Microsoft::WRL::ComPtr<ID3D12Resource> texture;
		Microsoft::WRL::ComPtr<ID3D12DescriptorHeap> sourceHeap;
		Microsoft::WRL::ComPtr<ID3D12DescriptorHeap> renderTargetHeap;
		Microsoft::WRL::ComPtr<ID3D12DescriptorHeap> fullMipChainHeap;
		UINT width = 0;
		UINT height = 0;
		UINT mipLevelCount = 0;
		DXGI_FORMAT format = DXGI_FORMAT_UNKNOWN;
		UINT shader4ComponentMapping = 0;
		D3D12_CPU_DESCRIPTOR_HANDLE fullMipChainDescriptor{};
		bool fullMipChainDescriptorInitialized = false;
		bool allSubresourcesShaderReadable = false;
		bool computePipeline = false;
		std::wstring eventName;
		//the shader-visible source heap holds descriptorRegionCount copies of the per-level views; each
		//recording writes its source SRV into its own region, so a recording never rewrites a descriptor
		//that GPU work recorded earlier (possibly with another history version as source) still reads.
		UINT descriptorRegionCount = 1;
		UINT descriptorRegionSize = 0;
		UINT nextDescriptorRegion = 0;
		//VRAM of the texture, for the video-memory gauges.
		UINT64 allocationBytes = 0;
	};
} //namespace RenderPassMipChain

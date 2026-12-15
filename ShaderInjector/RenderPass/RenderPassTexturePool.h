#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

#include <d3d12.h>
#include <wrl/client.h>

#include "RenderPass/RenderPass.h"
#include "RenderPass/ReferenceExtent.h"
#include "RenderPass/ResolvedTextureDescription.h"
#include "RenderPass/ScopedInputTextureOverrides.h"
#include "RenderPass/TextureView.h"
#include "RenderPass/TexturePoolPerformanceStatistics.h"

namespace RenderPassTexturePool
{
	void OverrideInputTexture(
		const std::string& resourceId,
		ShaderResource::TemporalView temporalView,
		const TextureView& texture);
	//Make a generated mip chain visible to later execution anchors in this frame.
	void PublishGeneratedMipTexture(const std::string& resourceId, const TextureView& texture);
	bool GetInputTexture(
		const std::string& resourceId,
		ShaderResource::TemporalView temporalView,
		TextureView& outTexture,
		bool requireCurrentFrame = false);
	//A previous-frame input has no producer on the first frame. A typed null SRV
	//reads zero without inventing a current-frame dependency or a GPU allocation.
	bool GetHistoryBootstrapTexture(
		ID3D12Device* device,
		const std::string& resourceId,
		TextureView& outTexture);
	void MarkPassOutputsWritten(const RenderPass::RenderPassDisk& renderPass, bool executionSucceeded = true);
	void InvalidateHistory();

	void PublishConfigurations(const std::vector<RenderPass::RenderPassDisk>& renderPasses);
	bool EnsurePassResources(
		const RenderPass::RenderPassDisk& renderPass,
		ID3D12GraphicsCommandList* commandList,
		const ReferenceExtent& referenceExtent,
		std::string& outError);
	bool GetTexture(
		const std::string& resourceId,
		ShaderResource::TemporalView temporalView,
		TextureView& outTexture);
	bool EnsureUpsampleChainStages(
		const RenderPass::RenderPassDisk& renderPass,
		ID3D12GraphicsCommandList* commandList,
		const TextureView& sourceTexture,
		const TextureView& destinationTexture,
		bool computePipeline,
		std::vector<TextureView>& outStageTargets,
		std::string& outError);
	bool EnsureDownsampleUpsampleStages(
		const RenderPass::RenderPassDisk& renderPass,
		ID3D12GraphicsCommandList* commandList,
		const TextureView& sourceTexture,
		const TextureView& destinationTexture,
		bool computePipeline,
		std::vector<TextureView>& outStageTargets,
		std::string& outError);
	//Called on every Present. Advances the history/frame index only when render-pass work ran since the last
	//advance, so frame-generation Presents do not flip history pairs. Returns whether the index advanced.
	bool AdvanceFrame();
	bool HasRecordedCommandListWork();
	void ResetCommandListRecording(ID3D12GraphicsCommandList* commandList);
	void NotifyCommandListsSubmitted(ID3D12CommandQueue* commandQueue, UINT commandListCount, ID3D12CommandList* const* commandLists);
	void LogPerformanceStatistics();
	PerformanceStatistics GetLastPerformanceStatistics();
	//VRAM of live pool textures (all versions). Never blocks: returns the previous value when the pool is busy.
	uint64_t GetLiveTextureBytes();
	void ReleaseResources();
} //namespace RenderPassTexturePool

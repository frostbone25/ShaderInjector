#pragma once
#include "Enum/RenderPassMipChainRootArgumentType.h"

#include <cstdint>
#include <string>
#include <vector>

#include <d3d12.h>

#include "RenderPass.h"
#include "RenderPass/ActiveViewRegion.h"
#include "RenderPassTexturePool.h"
#include "RenderPass/MipChain/DescriptorHeapBinding.h"
#include "RenderPass/MipChain/RootArgumentSnapshot.h"
#include "RenderPass/MipChain/GraphicsStateSnapshot.h"
#include "RenderPass/MipChain/ExecutionResult.h"

namespace RenderPassMipChain
{
	bool GenerateRuntimeMipChain(
		const RenderPass::RenderPassDisk& renderPass,
		ID3D12GraphicsCommandList* commandList,
		const RenderPassTexturePool::TextureView& source,
		const GraphicsStateSnapshot& gameState,
		const GraphicsStateSnapshot& oppositePipelineState,
		bool computePipeline,
		RenderPassTexturePool::TextureView& outTexture,
		std::string& outError,
		const RenderPass::ActiveViewRegion& activeRegion = {});

	void PrepareForTargetDraw(
		const std::vector<const RenderPass::RenderPassDisk*>& renderPasses,
		ID3D12GraphicsCommandList* commandList,
		const GraphicsStateSnapshot& gameState,
		bool computePipeline,
		std::vector<ExecutionResult>& outResults);
	void RestoreAfterTargetDraw(
		ID3D12GraphicsCommandList* commandList,
		const GraphicsStateSnapshot& gameState,
		bool computePipeline);
	void RestoreRootArguments(
		ID3D12GraphicsCommandList* commandList,
		const GraphicsStateSnapshot& gameState,
		bool computePipeline,
		bool includeDescriptorTables);
	bool HasRecordedCommandListWork();
	void ResetCommandListRecording(ID3D12GraphicsCommandList* commandList);
	void NotifyCommandListsSubmitted(
		ID3D12CommandQueue* commandQueue,
		UINT commandListCount,
		ID3D12CommandList* const* commandLists);
	void ReleaseResources();

	//VRAM held by generated mip chains: shared runtime chains (one per pass), chains still owned by
	//command-list execution slots (game-texture sources), and replaced chains awaiting release.
	struct MipChainMemoryStatistics
	{
		size_t sharedTextures = 0;
		uint64_t sharedBytes = 0;
		size_t slotTextures = 0;
		uint64_t slotBytes = 0;
		size_t retiredTextures = 0;
		uint64_t retiredBytes = 0;
		size_t executionSlots = 0;
	};
	//never blocks: returns the previous result when a lock is busy. Present thread only.
	MipChainMemoryStatistics GetMemoryStatistics();
} //namespace RenderPassMipChain

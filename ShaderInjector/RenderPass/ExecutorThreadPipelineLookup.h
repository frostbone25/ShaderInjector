#pragma once

#include <cstdint>

#include <d3d12.h>

#include "RenderPass/RenderPass.h"
#include "RenderPass/RenderTargetState.h"

namespace RenderPassExecutor
{
	//cache a pipeline lookup for one thread and its current render-target layout.
	struct ThreadPipelineLookup
	{
		const RenderPass::RenderPassDisk* renderPass = nullptr;
		//a later configuration can reuse a freed pass's address, so the shaders identify the entry too.
		uint64_t vertexShaderBlobHash = 0;
		uint64_t fragmentShaderBlobHash = 0;
		ID3D12RootSignature* rootSignature = nullptr;
		RenderTargetState renderTargets;
		ID3D12PipelineState* pipelineState = nullptr;
	};
} //namespace RenderPassExecutor

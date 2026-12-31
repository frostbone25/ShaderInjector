#pragma once

#include <string>

#include "RenderPass/RenderPass.h"

namespace RenderPassTexturePool
{
	//keep each runtime texture definition with the pass that owns it.
	struct DefinitionRecord
	{
		std::string ownerRenderPassId;
		RenderPass::RuntimeResourceDefinitionDisk definition;
		//set when a mip-chain pass generates its levels inside this texture (see RenderPassDisk::shareSourceBaseLevel).
		bool sharedWithMipChain = false;
		uint32_t mipChainLevelLimit = 0;
		//how the generator writes its levels: unordered access (compute) or render target (fullscreen).
		D3D12_RESOURCE_FLAGS mipChainWriteFlag = D3D12_RESOURCE_FLAG_NONE;
	};
} //namespace RenderPassTexturePool

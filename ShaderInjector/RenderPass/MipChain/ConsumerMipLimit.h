#pragma once

#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

#include "RenderPass/RenderPassDisk.h"
#include "ShaderResource/ShaderResource.h"

namespace RenderPass
{
	namespace MipChain
	{
		//return zero when a safe limit cannot be inferred from direct consumers.
		inline uint32_t ComputeConsumerMipLevelLimit(
			const std::string& mipChainResourceId,
			int32_t consumerMipPadding,
			const std::vector<RenderPassDisk>& renderPasses)
		{
			if (mipChainResourceId.empty() || consumerMipPadding < 0)
				return 0;

			bool foundConsumer = false;
			uint32_t maximumDownscaleExponent = 0;

			const auto includeResolution = [&](const ShaderResource::ResolutionPolicyDisk& resolution)
			{
				if (resolution.mode == ShaderResource::ResolutionMode::Inherit)
					return true;

				if (resolution.mode != ShaderResource::ResolutionMode::DownscalePowerOfTwo ||
					!ShaderResource::IsValidDownscaleFactor(resolution.downscaleFactor))
				{
					return false;
				}

				uint32_t downscaleExponent = 0;
				for (uint32_t factor = resolution.downscaleFactor; factor > 1; factor >>= 1)
					++downscaleExponent;

				maximumDownscaleExponent = (std::max)(maximumDownscaleExponent, downscaleExponent);
				return true;
			};

			for (const RenderPassDisk& consumer : renderPasses)
			{
				if (!consumer.enabled)
					continue;

				const bool consumesMipChain = std::any_of(
					consumer.inputs.begin(),
					consumer.inputs.end(),
					[&](const LogicalResourceBindingDisk& input)
					{
						return input.origin == ShaderResource::ResourceOrigin::Runtime &&
							   input.resourceId == mipChainResourceId;
					});

				if (!consumesMipChain)
					continue;

				foundConsumer = true;
				if (!includeResolution(consumer.resolution))
					return 0;

				for (const RuntimeResourceDefinitionDisk& runtimeResource : consumer.runtimeResources)
				{
					if (runtimeResource.texture.matchReferenceTexture ||
						!includeResolution(runtimeResource.texture.resolution))
					{
						return 0;
					}
				}
			}

			if (!foundConsumer)
				return 0;

			return maximumDownscaleExponent + 1 + static_cast<uint32_t>(consumerMipPadding);
		}
	}
}

#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include "RenderPass/RenderPassDisk.h"
#include "ShaderResource/ResolutionPolicyDisk.h"
#include "ShaderConfiguration/DocumentDisk.h"

namespace RenderPass
{
	//the downscale factor a resolution policy currently uses (1 when it inherits or is explicit).
	uint32_t CurrentDownscaleFactor(const ShaderResource::ResolutionPolicyDisk& resolution);

	//grouped downscale properties keep each target's ratio to the first (reference) target, so a chain of
	//progressively smaller passes such as the SSR pyramid scales as one. targets sharing one factor all get the value.
	bool ScaleGroupedDownscaleFactor(uint32_t requestedFactor, uint32_t referenceFactor, uint32_t targetFactor, uint32_t& outFactor);

	//a failure can leave candidatePasses half changed, so pass a copy that is thrown away then.
	bool ApplyConfigurationPropertiesInPlace(
		const ShaderConfiguration::DocumentDisk& document,
		std::vector<RenderPassDisk>& candidatePasses,
		std::string& error);

	//a failure leaves effectivePasses unchanged.
	bool ApplyConfigurationProperties(
		const ShaderConfiguration::DocumentDisk& document,
		std::vector<RenderPassDisk>& effectivePasses,
		std::string& error);

	bool ValidateConfigurationProperties(
		const ShaderConfiguration::DocumentDisk& document,
		const std::vector<RenderPassDisk>& passes,
		std::string& error);
} //namespace RenderPass

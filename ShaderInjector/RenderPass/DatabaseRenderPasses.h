#pragma once

#include <string>
#include <memory>
#include <vector>

#include "ModifiedShader/ModifiedShader.h"
#include "RenderPass/RenderPass.h"

namespace ShaderConfiguration
{
	class ConfigurationProgressTask;
}

namespace ShaderBlobCleanup
{
	class ActiveBlobs;
}

namespace DatabaseRenderPasses
{
	extern std::vector<RenderPass::RenderPassDisk> gRenderPasses;

	struct RenderPassShaderBatchCompileResult
	{
		size_t compiledRenderPassCount = 0;
		size_t failedRenderPassCount = 0;
		size_t skippedRenderPassCount = 0;
		std::vector<std::string> errors;
	};

	void RefreshRenderPasses();
	void PublishRuntimeConfiguration(bool invalidateHistory = false);
	//debug-bridge experiments: force passes off in the published graph without touching the pass list, its files,
	//or the configuration (which can itself drive a pass's enabled flag). Present thread only; never saved.
	void SetRuntimeRenderPassDisabled(const std::string& renderPassId, bool disabled);
	bool IsRuntimeRenderPassDisabled(const std::string& renderPassId);
	//true while an enabled runOnlyWhenRead pass is stopped because no enabled pass needs it.
	bool IsRenderPassUnread(const std::string& renderPassId);
	void RequestRuntimeShaderPublication(bool urgent, std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask> progressTask = {});
	void FlushPendingRuntimeShaderPublication();
	void EnsureRenderPassesLoaded();
	const std::vector<RenderPass::RenderPassDisk>& GetRenderPasses();
	//adds the compiled files every pass uses with the applied settings, enabled or not. Present thread only.
	void CollectActiveShaderBlobs(ShaderBlobCleanup::ActiveBlobs& activeBlobs);
	RenderPass::RenderPassDisk* FindRenderPassById(const std::string& renderPassId);
	const RenderPass::RenderPassDisk* FindRenderPassByIdReadOnly(const std::string& renderPassId);
	std::string ResolveModifiedShaderId(const RenderPass::RenderPassDisk& renderPass);
	std::string ResolveRootTiming(const RenderPass::RenderPassDisk& renderPass);
	const ModifiedShader::ModifiedShaderPackageDisk* ResolveModifiedShader(const RenderPass::RenderPassDisk& renderPass);
	bool IsEventChainActive(const RenderPass::RenderPassDisk& renderPass);
	bool CanReferenceRenderPass(const std::string& renderPassId, const std::string& eventRenderPassId);
	bool CreateRenderPass(std::string& outRenderPassId);
	bool SetRenderPassEnabled(const std::string& renderPassId, bool enabled);
	bool SaveRenderPass(const std::string& renderPassId);
	bool DeleteRenderPass(const std::string& renderPassId);
	bool CreateShaderTemplate(const std::string& renderPassId, std::string& outError);
	bool CompileRenderPassShaders(const std::string& renderPassId, std::string& outError);
	RenderPassShaderBatchCompileResult CompileAllRenderPassShaders();
} //namespace DatabaseRenderPasses

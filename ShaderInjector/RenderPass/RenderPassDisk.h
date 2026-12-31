#pragma once

#include <array>
#include <cstdint>
#include <string>
#include <vector>
#include <d3d12.h>
#include "JsonHelper.h"
#include "ModifiedShader/ModifiedShaderPackageDisk.h"
#include "ShaderResource/ShaderResource.h"
#include "Enum/RenderPassRenderPassType.h"
#include "Enum/RenderPassExecutionMode.h"
#include "Enum/RenderPassPassOperation.h"
#include "Enum/RenderPassDispatchMode.h"
#include "Enum/RenderPassViewportMode.h"
#include "Enum/RenderPassTextureLayout.h"
#include "Enum/RenderPassResourceAccess.h"
#include "Enum/RenderPassGameResourceViewType.h"
#include "Enum/RenderPassEventType.h"
#include "RenderPass/RenderPassSchema.h"
#include "RenderPass/DispatchPolicyDisk.h"
#include "RenderPass/ViewportPolicyDisk.h"
#include "RenderPass/LogicalResourceBindingDisk.h"
#include "RenderPass/RuntimeResourceDefinitionDisk.h"
#include "RenderPass/SamplerStateDisk.h"
#include "RenderPass/InheritedGameBindingsDisk.h"
#include "RenderPass/EventReferenceDisk.h"

namespace RenderPass
{
	//store the saved pass settings alongside the paths and blobs resolved when it loads.
	struct RenderPassDisk
	{
		std::string format = formatName;
		int schemaVersion = currentSchemaVersion;
		std::string id;
		std::string name;
		bool enabled = true;
		//a shared pass (such as the depth and velocity prepass) can stop by itself while no enabled pass needs it.
		bool runOnlyWhenRead = false;
		RenderPassType type = RenderPassType::Custom;
		ExecutionMode executionMode = ExecutionMode::Automatic;
		PassOperation operation = PassOperation::Automatic;
		EventReferenceDisk event;
		std::string timing = timingBefore;
		ShaderResource::ResolutionPolicyDisk resolution;
		DispatchPolicyDisk dispatch;
		ViewportPolicyDisk viewport;
		//scene-buffer layout follows dynamic resolution's active view; view-local textures are written whole.
		TextureLayout textureLayout = TextureLayout::SceneBuffer;
		std::vector<LogicalResourceBindingDisk> inputs;
		std::vector<LogicalResourceBindingDisk> outputs;
		std::vector<RuntimeResourceDefinitionDisk> runtimeResources;
		uint32_t chainDownsampleFactor = 8;
		int32_t consumerMipPadding = -1;
		//runtime-only cap derived from direct consumer resolution policies; zero means unlimited.
		uint32_t resolvedMipLevelLimit = 0;
		//a runtime mip chain may use its source texture as level 0 and only generate the levels below it, which saves a
		//full-resolution copy and texture. only for generators whose base level is an unchanged copy of the source.
		bool shareSourceBaseLevel = false;
		uint32_t sourceTextureShaderRegister = 0;
		uint32_t sourceTextureRegisterSpace = 0;
		bool trackResourceBindings = true;
		uint32_t maximumTrackedDescriptors = 64;
		InheritedGameBindingsDisk inheritedGameBindings;
		std::vector<SamplerStateDisk> samplers;
		std::string vertexShaderSourceFile;
		std::string fragmentShaderSourceFile;
		std::string vertexShaderCompiledBlobFile;
		std::string fragmentShaderCompiledBlobFile;
		std::string vertexShaderProfile = "vs_6_6";
		std::string fragmentShaderProfile = "ps_6_6";
		std::string vertexShaderEntryPoint = "main";
		std::string fragmentShaderEntryPoint = "main";
		std::string upsampleShaderSourceFile;
		std::string upsampleShaderCompiledBlobFile;
		std::string upsampleShaderProfile = "ps_6_6";
		std::string upsampleShaderEntryPoint = "main";

		//Runtime-only locations. The JSON file contains portable configuration only.
		std::string packageDirectory;
		std::string jsonPath;
		std::string vertexShaderSourcePath;
		std::string fragmentShaderSourcePath;
		std::string vertexShaderCompiledBlobPath;
		std::string fragmentShaderCompiledBlobPath;
		std::string upsampleShaderSourcePath;
		std::string upsampleShaderCompiledBlobPath;
		std::vector<uint8_t> vertexShaderBlob;
		std::vector<uint8_t> fragmentShaderBlob;
		std::vector<uint8_t> upsampleShaderBlob;
		uint64_t vertexShaderBlobHash = 0;
		uint64_t fragmentShaderBlobHash = 0;
		uint64_t upsampleShaderBlobHash = 0;
		std::vector<ModifiedShader::ModifiedShaderCompiledVariant> fragmentShaderVariants;
		std::vector<ModifiedShader::ModifiedShaderCompiledVariant> upsampleShaderVariants;

		NLOHMANN_ORDERED_DEFINE_TYPE_INTRUSIVE_WITH_DEFAULT(
			RenderPassDisk,
			format,
			schemaVersion,
			id,
			name,
			enabled,
			runOnlyWhenRead,
			type,
			executionMode,
			operation,
			event,
			timing,
			resolution,
			dispatch,
			viewport,
			textureLayout,
			inputs,
			outputs,
			runtimeResources,
			chainDownsampleFactor,
			consumerMipPadding,
			shareSourceBaseLevel,
			sourceTextureShaderRegister,
			sourceTextureRegisterSpace,
			trackResourceBindings,
			maximumTrackedDescriptors,
			inheritedGameBindings,
			samplers,
			vertexShaderSourceFile,
			fragmentShaderSourceFile,
			vertexShaderCompiledBlobFile,
			fragmentShaderCompiledBlobFile,
			vertexShaderProfile,
			fragmentShaderProfile,
			vertexShaderEntryPoint,
			fragmentShaderEntryPoint,
			upsampleShaderSourceFile,
			upsampleShaderCompiledBlobFile,
			upsampleShaderProfile,
			upsampleShaderEntryPoint)
	};
} //namespace RenderPass

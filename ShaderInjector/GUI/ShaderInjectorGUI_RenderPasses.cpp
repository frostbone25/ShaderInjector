//ShaderInjectorGUI.cpp
#include "ShaderInjectorGUI.h"
#include "GUI/GameTextureBindingOption.h"
#include "GUI/InheritedBindingSummary.h"
#include "GUI/MipSourceBindingOption.h"
#include "GUI/NamedUnsignedValue.h"

#include <algorithm>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <iterator>
#include <string>
#include <mutex>
#include <unordered_set>
#include <vector>

//3RD Party
#include "imgui.h"

//custom
#include "HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "Hash/Hash.h"
#include "Globals.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "RenderPass/RenderPassGraph.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "ModifiedShader/ModifiedShaderCreation.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "RenderPass/RenderPassRuntime.h"
#include "ShaderResource/DatabaseShaderResources.h"
#include "ShaderResource/Runtime/ShaderResourceRuntime.h"
#include "ShaderResource/ShaderResourceCatalog.h"
#include "ShaderDiscovery/ShaderAutomaticDiscovery.h"
#include "StringHelper.h"
#include "GUI/ShaderInjectorGUITooltips.h"
#include "Input/Keycodes.h"
#include "ShaderInjectorVersion.h"

namespace ShaderInjectorGUI
{
	static std::string gSelectedRenderPassId;
	static std::string gRenderPassPendingDeletionId;
	static std::string gRenderPassNameBufferId;
	static char gRenderPassNameBuffer[256]{};
	static std::string gSelectedRuntimeResourceOwnerId;
	static size_t gSelectedRuntimeResourceIndex = 0;
	static std::string gSelectedLogicalInputOwnerId;
	static size_t gSelectedLogicalInputIndex = 0;
	static std::string gSelectedLogicalOutputOwnerId;
	static size_t gSelectedLogicalOutputIndex = 0;
	static std::string gSelectedSamplerOwnerId;
	static size_t gSelectedSamplerIndex = 0;

	//show a useful name when a saved resource has no optional display label.
	std::string DisplayNameOrFallback(const std::string& name, const std::string& fallback)
	{
		if (!name.empty())
			return name;

		return fallback;
	}

	const char* TextOrNone(const std::string& value)
	{
		if (!value.empty())
			return value.c_str();

		return "(none)";
	}

	char GameRegisterPrefix(RenderPass::GameResourceViewType viewType)
	{
		if (viewType == RenderPass::GameResourceViewType::UnorderedAccess)
			return 'u';

		return 't';
	}

	template <size_t OptionCount>
	//find the current numeric setting, then let the user choose its readable name.
	bool DrawNamedUnsignedCombo(const char* visibleLabel, const char* comboID, uint32_t& selectedValue, const NamedUnsignedValue (&options)[OptionCount])
	{
		const auto selectedOptionIterator = std::find_if(std::begin(options), std::end(options), [&](const NamedUnsignedValue& option)
														 { return option.value == selectedValue; });

		const char* previewLabel = "Unknown";

		if (selectedOptionIterator != std::end(options))
			previewLabel = selectedOptionIterator->name;

		bool selectionChanged = false;

		if (PropertyWidgets::BeginCombo(visibleLabel, comboID, previewLabel))
		{
			for (const NamedUnsignedValue& option : options)
			{
				if (ImGui::Selectable(option.name, option.value == selectedValue))
				{
					selectedValue = option.value;
					selectionChanged = true;
				}
			}
			ImGui::EndCombo();
		}
		return selectionChanged;
	}

	InheritedBindingSummary SummarizeInheritedBindings(
		const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader)
	{
		InheritedBindingSummary summary{};

		if (!modifiedShader)
			return summary;

		std::unordered_set<std::string> shaderResources;
		std::unordered_set<std::string> constantBuffers;

		for (const ModifiedShader::ModifiedShaderTargetDisk& target : modifiedShader->targets)
		{
			if (!target.shaderAnalysis.succeeded)
				continue;

			for (const ShaderAnalysis::ResourceBindingDisk& resource : target.shaderAnalysis.resourceBindings)
			{
				const std::string key = std::to_string(resource.type) + ':' + std::to_string(resource.bindPoint) + ':' + std::to_string(resource.registerSpace);

				if (resource.type == D3D_SIT_CBUFFER)
					constantBuffers.insert(key);
				else
					shaderResources.insert(key);
			}
		}

		summary.shaderResourceCount = shaderResources.size();
		summary.constantBufferCount = constantBuffers.size();
		return summary;
	}

	const char* GameResourceViewTypeName(RenderPass::GameResourceViewType viewType)
	{
		if (viewType == RenderPass::GameResourceViewType::UnorderedAccess)
			return "Unordered Access (UAV)";

		return "Shader Resource (SRV)";
	}

	bool IsUnorderedAccessBinding(uint32_t inputType)
	{
		return inputType == D3D_SIT_UAV_RWTYPED ||
			   inputType == D3D_SIT_UAV_RWSTRUCTURED ||
			   inputType == D3D_SIT_UAV_RWBYTEADDRESS ||
			   inputType == D3D_SIT_UAV_APPEND_STRUCTURED ||
			   inputType == D3D_SIT_UAV_CONSUME_STRUCTURED ||
			   inputType == D3D_SIT_UAV_RWSTRUCTURED_WITH_COUNTER;
	}

	std::vector<GameTextureBindingOption> CollectGameTextureBindingOptions(const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader)
	{
		std::vector<GameTextureBindingOption> options;

		if (!modifiedShader)
			return options;

		for (const ModifiedShader::ModifiedShaderTargetDisk& target : modifiedShader->targets)
		{
			for (const ShaderAnalysis::ResourceBindingDisk& resource : target.shaderAnalysis.resourceBindings)
			{
				const bool unorderedAccess = IsUnorderedAccessBinding(resource.type);

				if ((!unorderedAccess && resource.type != D3D_SIT_TEXTURE) ||
					resource.dimension == D3D_SRV_DIMENSION_UNKNOWN ||
					resource.dimension == D3D_SRV_DIMENSION_BUFFER || resource.bindCount == 0)
				{
					continue;
				}

				uint32_t boundedCount = (std::min)(resource.bindCount, 64u);

				if (resource.bindCount == UINT_MAX)
					boundedCount = 1;

				for (uint32_t bindingIndex = 0; bindingIndex < boundedCount; ++bindingIndex)
				{
					GameTextureBindingOption option{};
					option.name = DisplayNameOrFallback(resource.name, "Texture");

					if (boundedCount > 1)
						option.name += "[" + std::to_string(bindingIndex) + "]";

					option.viewType = RenderPass::GameResourceViewType::ShaderResource;

					if (unorderedAccess)
						option.viewType = RenderPass::GameResourceViewType::UnorderedAccess;

					option.shaderRegister = resource.bindPoint + bindingIndex;
					option.registerSpace = resource.registerSpace;

					const bool duplicate = std::any_of(options.begin(), options.end(), [&](const auto& existing)
					{ 
						return existing.viewType == option.viewType &&
							existing.shaderRegister == option.shaderRegister && 
							existing.registerSpace == option.registerSpace; 
					});

					if (!duplicate)
						options.push_back(std::move(option));
				}
			}
		}
		return options;
	}

	const char* ResourceDimensionName(uint32_t dimension)
	{
		switch (static_cast<D3D12_RESOURCE_DIMENSION>(dimension))
		{
			case D3D12_RESOURCE_DIMENSION_BUFFER:
				return "Buffer";
			case D3D12_RESOURCE_DIMENSION_TEXTURE1D:
				return "Texture1D";
			case D3D12_RESOURCE_DIMENSION_TEXTURE2D:
				return "Texture2D";
			case D3D12_RESOURCE_DIMENSION_TEXTURE3D:
				return "Texture3D";
			default:
				return "Unknown";
		}
	}

	std::vector<MipSourceBindingOption> CollectMipSourceBindingOptions(const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader)
	{
		std::vector<MipSourceBindingOption> options;

		if (!modifiedShader)
			return options;

		for (const ModifiedShader::ModifiedShaderTargetDisk& target : modifiedShader->targets)
		{
			for (const ShaderAnalysis::ResourceBindingDisk& resource : target.shaderAnalysis.resourceBindings)
			{
				if (resource.type != D3D_SIT_TEXTURE || resource.dimension != D3D_SRV_DIMENSION_TEXTURE2D || resource.bindCount == 0)
				{
					continue;
				}

				uint32_t boundedCount = (std::min)(resource.bindCount, 64u);

				if (resource.bindCount == UINT_MAX)
					boundedCount = 1;

				for (uint32_t bindingIndex = 0; bindingIndex < boundedCount; ++bindingIndex)
				{
					MipSourceBindingOption option{};
					option.name = DisplayNameOrFallback(resource.name, "Texture2D");

					if (boundedCount > 1)
						option.name += "[" + std::to_string(bindingIndex) + "]";

					option.shaderRegister = resource.bindPoint + bindingIndex;
					option.registerSpace = resource.registerSpace;

					const bool duplicate = std::any_of(options.begin(), options.end(), [&](const auto& existing)
					{ 
						return existing.shaderRegister == option.shaderRegister && 
							existing.registerSpace == option.registerSpace; 
					});

					if (!duplicate)
						options.push_back(std::move(option));
				}
			}
		}

		return options;
	}

	void ApplyDefaultMipSourceBinding(RenderPass::RenderPassDisk& renderPass, const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader)
	{
		const std::vector<MipSourceBindingOption> options = CollectMipSourceBindingOptions(modifiedShader);

		if (options.empty())
			return;

		renderPass.sourceTextureShaderRegister = options.front().shaderRegister;
		renderPass.sourceTextureRegisterSpace = options.front().registerSpace;
	}

	const char* ResolutionModeName(ShaderResource::ResolutionMode mode)
	{
		switch (mode)
		{
			case ShaderResource::ResolutionMode::DownscalePowerOfTwo:
				return "Power-of-two downscale";
			case ShaderResource::ResolutionMode::Explicit:
				return "Explicit";
			case ShaderResource::ResolutionMode::Inherit:
			default:
				return "Inherit target";
		}
	}

	const char* ResourceAccessName(RenderPass::ResourceAccess access)
	{
		switch (access)
		{
			case RenderPass::ResourceAccess::UnorderedAccess:
				return "Unordered Access";
			case RenderPass::ResourceAccess::RenderTarget:
				return "Render Target";
			case RenderPass::ResourceAccess::DepthStencil:
				return "Depth Stencil";
			case RenderPass::ResourceAccess::CopySource:
				return "Copy Source";
			case RenderPass::ResourceAccess::CopyDestination:
				return "Copy Destination";
			case RenderPass::ResourceAccess::ShaderResource:
			default:
				return "Shader Resource";
		}
	}

	bool IsTextureCopyOperation(RenderPass::PassOperation operation)
	{
		return operation == RenderPass::PassOperation::Copy ||
			   operation == RenderPass::PassOperation::TemporalHistory;
	}

	const char* TextureLayoutName(RenderPass::TextureLayout layout)
	{
		switch (layout)
		{
			case RenderPass::TextureLayout::ViewLocal:
				return "View local (fixed resolution)";
			case RenderPass::TextureLayout::SceneBuffer:
			default:
				return "Scene buffer (follows dynamic resolution)";
		}
	}

	const char* DispatchModeName(RenderPass::DispatchMode mode)
	{
		switch (mode)
		{
			case RenderPass::DispatchMode::ScaleByResolution:
				return "Scale by resolution";
			case RenderPass::DispatchMode::ExplicitThreadGroups:
				return "Explicit thread groups";
			case RenderPass::DispatchMode::InheritOriginal:
			default:
				return "Inherit original dispatch";
		}
	}

	std::vector<const RenderPass::RenderPassDisk*> BuildExecutionOrderedRenderPasses(
		const std::vector<RenderPass::RenderPassDisk>& renderPasses,
		RenderPassGraph::Compilation& outGraph)
	{
		outGraph = RenderPassGraph::Compile(renderPasses);
		const RenderPassGraph::Compilation& graph = outGraph;
		std::vector<const RenderPass::RenderPassDisk*> ordered;
		ordered.reserve(renderPasses.size());
		std::unordered_set<size_t> appendedIndices;
		std::unordered_set<std::string> appendedModifiedShaders;

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			if (renderPassIndex >= graph.nodes.size() || !graph.nodes[renderPassIndex].valid)
				continue;

			const std::string& modifiedShaderId = graph.nodes[renderPassIndex].modifiedShaderId;

			if (!appendedModifiedShaders.insert(modifiedShaderId).second)
				continue;

			const auto planIt = graph.executionPlans.find(modifiedShaderId);

			if (planIt == graph.executionPlans.end())
				continue;

			for (size_t boundaryIndex = 0; boundaryIndex < 2; ++boundaryIndex)
			{
				for (size_t orderedIndex : planIt->second.executionOrders[boundaryIndex])
				{
					if (orderedIndex < renderPasses.size() && appendedIndices.insert(orderedIndex).second)
						ordered.push_back(&renderPasses[orderedIndex]);
				}
			}
		}

		//Keep disabled or temporarily invalid passes visible after the executable graph.
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			if (appendedIndices.insert(renderPassIndex).second)
				ordered.push_back(&renderPasses[renderPassIndex]);
		}

		return ordered;
	}

	const RenderPassGraph::CompiledNode* FindCompiledRenderPassNode(
		const RenderPassGraph::Compilation& graph,
		const std::string& renderPassId)
	{
		const auto indexIt = graph.renderPassIndices.find(renderPassId);

		if (indexIt == graph.renderPassIndices.end() || indexIt->second >= graph.nodes.size())
			return nullptr;

		return &graph.nodes[indexIt->second];
	}

	void ClearRenderPassUpsampleShader(RenderPass::RenderPassDisk& renderPass)
	{
		//changing the pass kind or pipeline mode needs a matching pair of shader templates.
		renderPass.upsampleShaderSourceFile.clear();
		renderPass.upsampleShaderCompiledBlobFile.clear();
		renderPass.upsampleShaderBlob.clear();
		renderPass.upsampleShaderBlobHash = 0;
		renderPass.upsampleShaderVariants.clear();
	}

	void SetRenderPassExecutionMode(
		RenderPass::RenderPassDisk& renderPass,
		RenderPass::ExecutionMode executionMode)
	{
		if (renderPass.executionMode == executionMode)
		{
			RenderPass::NormalizeExecutionResources(renderPass);
			return;
		}

		renderPass.executionMode = executionMode;
		renderPass.vertexShaderSourceFile.clear();
		renderPass.fragmentShaderSourceFile.clear();
		renderPass.vertexShaderCompiledBlobFile.clear();
		renderPass.fragmentShaderCompiledBlobFile.clear();
		renderPass.vertexShaderBlob.clear();
		renderPass.fragmentShaderBlob.clear();
		renderPass.vertexShaderBlobHash = 0;
		renderPass.fragmentShaderBlobHash = 0;
		ClearRenderPassUpsampleShader(renderPass);
		RenderPass::NormalizeExecutionResources(renderPass);
		RenderPass::ResolveShaderPaths(renderPass);
	}

	void ApplyAutomaticExecutionMode(
		RenderPass::RenderPassDisk& renderPass,
		const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader)
	{
		if (!modifiedShader || RenderPass::IsReplacementPass(renderPass.type))
		{
			return;
		}

		const RenderPass::PassOperation operation = RenderPass::ResolvePassOperation(renderPass);

		if (operation != RenderPass::PassOperation::Custom &&
			operation != RenderPass::PassOperation::Downsample &&
			operation != RenderPass::PassOperation::UpsampleChain &&
			operation != RenderPass::PassOperation::DownsampleUpsample &&
			operation != RenderPass::PassOperation::MipChain)
		{
			return;
		}

		RenderPass::ExecutionMode executionMode = RenderPass::ExecutionMode::FullscreenPixel;

		if (modifiedShader->shaderType == ShaderTarget::ComputeShader)
			executionMode = RenderPass::ExecutionMode::Compute;

		SetRenderPassExecutionMode(renderPass, executionMode);
	}

	bool DrawResolutionPolicy(const char* id, ShaderResource::ResolutionPolicyDisk& resolution, const char* actionLabel = nullptr)
	{
		bool actionRequested = false;
		ImGui::PushID(id);
		PropertyWidgets::PrepareRow("Resolution");

		//reserve room inside the control cell for the optional runtime-texture action.
		if (actionLabel)
		{
			const float actionWidth = ImGui::CalcTextSize(actionLabel).x + ImGui::GetStyle().FramePadding.x * 2.0f;
			ImGui::SetNextItemWidth((std::max)(1.0f, ImGui::CalcItemWidth() - actionWidth - ImGui::GetStyle().ItemSpacing.x));
		}

		if (ImGui::BeginCombo("##Mode", ResolutionModeName(resolution.mode)))
		{
			const ShaderResource::ResolutionMode modes[] = {
				ShaderResource::ResolutionMode::Inherit,
				ShaderResource::ResolutionMode::DownscalePowerOfTwo,
				ShaderResource::ResolutionMode::Explicit,
			};

			for (ShaderResource::ResolutionMode mode : modes)
			{
				if (ImGui::Selectable(ResolutionModeName(mode), resolution.mode == mode))
					resolution.mode = mode;
			}

			ImGui::EndCombo();
		}

		if (actionLabel)
		{
			ImGui::SameLine();
			actionRequested = ImGui::Button(actionLabel);
		}

		if (resolution.mode == ShaderResource::ResolutionMode::DownscalePowerOfTwo)
		{
			const uint32_t factors[] = {1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024};
			const std::string preview = std::to_string(resolution.downscaleFactor) + "x";

			if (PropertyWidgets::BeginCombo("Downscale", "##Factor", preview.c_str()))
			{
				for (uint32_t factor : factors)
				{
					const std::string label = std::to_string(factor) + "x";

					if (ImGui::Selectable(label.c_str(), resolution.downscaleFactor == factor))
						resolution.downscaleFactor = factor;
				}
				ImGui::EndCombo();
			}
		}
		else if (resolution.mode == ShaderResource::ResolutionMode::Explicit)
		{
			int width = static_cast<int>(resolution.width);
			int height = static_cast<int>(resolution.height);
			if (PropertyWidgets::DragInt("Width", "##Width", &width, 1.0f, 1, 16384))
				resolution.width = static_cast<uint32_t>((std::max)(1, width));

			if (PropertyWidgets::DragInt("Height", "##Height", &height, 1.0f, 1, 16384))
				resolution.height = static_cast<uint32_t>((std::max)(1, height));
		}
		ImGui::PopID();
		return actionRequested;
	}

	std::string NextRuntimeResourceId(const RenderPass::RenderPassDisk& renderPass)
	{
		for (uint32_t suffix = 1; suffix < UINT32_MAX; ++suffix)
		{
			const std::string candidate = renderPass.id + ":Texture" + std::to_string(suffix);

			if (std::none_of(renderPass.runtimeResources.begin(), renderPass.runtimeResources.end(), [&](const auto& resource)
							 { return resource.id == candidate; }))
			{
				return candidate;
			}
		}
		return {};
	}

	bool IsExposedRuntimeResource(const std::string& resourceId)
	{
		if (resourceId.empty())
			return false;

		for (const RenderPass::RenderPassDisk& pass : DatabaseRenderPasses::GetRenderPasses())
		{
			if (RenderPass::FindMipChainRuntimeSource(pass) &&
				RenderPass::MipChainOutputResourceId(pass) == resourceId)
				return true;

			if (std::any_of(pass.outputs.begin(), pass.outputs.end(), [&](const auto& output)
							{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
									 output.resourceId == resourceId; }))
			{
				return true;
			}
		}
		return false;
	}

	void DrawRuntimeResources(RenderPass::RenderPassDisk& renderPass)
	{
		const std::string sectionLabel = "Runtime Textures: " + std::to_string(renderPass.runtimeResources.size()) + "###RenderPassRuntimeTextures";

		if (!ImGui::TreeNodeEx(
				sectionLabel.c_str(),
				ImGuiTreeNodeFlags_DefaultOpen | ImGuiTreeNodeFlags_SpanAvailWidth | ImGuiTreeNodeFlags_Framed))
		{
			return;
		}

		if (gSelectedRuntimeResourceOwnerId != renderPass.id)
		{
			gSelectedRuntimeResourceOwnerId = renderPass.id;
			gSelectedRuntimeResourceIndex = 0;
		}

		if (ImGui::Button("Add##RuntimeTexture"))
		{
			const bool computePass = RenderPass::ResolveExecutionMode(renderPass) == RenderPass::ExecutionMode::Compute;
			const bool copyPass = IsTextureCopyOperation(RenderPass::ResolvePassOperation(renderPass));
			RenderPass::RuntimeResourceDefinitionDisk resource{};
			resource.id = NextRuntimeResourceId(renderPass);
			resource.name = "Runtime Texture " + std::to_string(renderPass.runtimeResources.size() + 1);
			resource.texture.dimension = ShaderResource::TextureDimension::Texture2D;
			resource.texture.format = static_cast<uint32_t>(DXGI_FORMAT_UNKNOWN);

			if (computePass && !copyPass)
				resource.texture.format = static_cast<uint32_t>(DXGI_FORMAT_R16G16B16A16_FLOAT);

			resource.texture.resolution = renderPass.resolution;
			resource.texture.matchReferenceTexture = copyPass;
			resource.texture.allowRenderTarget = !computePass && !copyPass;
			resource.texture.allowUnorderedAccess = computePass && !copyPass;
			renderPass.runtimeResources.push_back(resource);
			gSelectedRuntimeResourceIndex = renderPass.runtimeResources.size() - 1;

			if (renderPass.outputs.empty())
			{
				RenderPass::LogicalResourceBindingDisk output{};
				output.resourceId = resource.id;
				output.hlslName = "OutputColor";
				output.origin = ShaderResource::ResourceOrigin::Runtime;
				output.access = RenderPass::ResourceAccess::RenderTarget;

				if (copyPass)
					output.access = RenderPass::ResourceAccess::CopyDestination;
				else if (computePass)
					output.access = RenderPass::ResourceAccess::UnorderedAccess;

				renderPass.outputs.push_back(std::move(output));
			}
		}
		ImGui::SameLine();
		const bool canRemove = gSelectedRuntimeResourceIndex < renderPass.runtimeResources.size();
		ImGui::BeginDisabled(!canRemove);

		if (ImGui::Button("Remove##RuntimeTexture"))
		{
			const std::string removedId = renderPass.runtimeResources[gSelectedRuntimeResourceIndex].id;
			renderPass.runtimeResources.erase(renderPass.runtimeResources.begin() + gSelectedRuntimeResourceIndex);
			const auto removeReferences = [&](auto& bindings)
			{
				bindings.erase(std::remove_if(bindings.begin(), bindings.end(), [&](const auto& binding)
											  { return binding.origin == ShaderResource::ResourceOrigin::Runtime && binding.resourceId == removedId; }),
							   bindings.end());
			};

			removeReferences(renderPass.inputs);
			removeReferences(renderPass.outputs);

			if (gSelectedRuntimeResourceIndex && gSelectedRuntimeResourceIndex >= renderPass.runtimeResources.size())
				--gSelectedRuntimeResourceIndex;
		}
		ImGui::EndDisabled();

		if (ImGui::BeginChild("RuntimeTextureList", ImVec2(0, 120), ImGuiChildFlags_Borders))
		{
			for (size_t resourceIndex = 0; resourceIndex < renderPass.runtimeResources.size(); ++resourceIndex)
			{
				const auto& resource = renderPass.runtimeResources[resourceIndex];
				const std::string label = DisplayNameOrFallback(resource.name, resource.id) + "##RuntimeTexture_" + std::to_string(resourceIndex);

				if (ImGui::Selectable(label.c_str(), resourceIndex == gSelectedRuntimeResourceIndex))
					gSelectedRuntimeResourceIndex = resourceIndex;
			}
		}
		ImGui::EndChild();

		if (gSelectedRuntimeResourceIndex >= renderPass.runtimeResources.size())
		{
			ImGui::TreePop();
			return;
		}

		auto& resource = renderPass.runtimeResources[gSelectedRuntimeResourceIndex];
		char name[128]{};
		strncpy_s(name, resource.name.c_str(), _TRUNCATE);
		ImGui::PushID("RuntimeTextureProperties");
		PropertyWidgets::ReadOnlyText("ID", "##RuntimeTextureID", resource.id);

		if (PropertyWidgets::InputText("Name", "##Name", name, sizeof(name)))
			resource.name = name;

		const char* reusePreview = "New allocation";

		if (!resource.reuseFromResourceId.empty())
			reusePreview = resource.reuseFromResourceId.c_str();

		if (PropertyWidgets::BeginCombo("Reuse Texture", "##ReuseTexture", reusePreview))
		{
			if (ImGui::Selectable("New allocation", resource.reuseFromResourceId.empty()))
				resource.reuseFromResourceId.clear();

			for (const RenderPass::RenderPassDisk& candidatePass : DatabaseRenderPasses::GetRenderPasses())
			{
				if (candidatePass.id == renderPass.id)
					continue;

				for (const RenderPass::RuntimeResourceDefinitionDisk& candidate : candidatePass.runtimeResources)
				{
					if (candidate.id.empty() || candidate.texture.lifetime == ShaderResource::ResourceLifetime::History ||
						!IsExposedRuntimeResource(candidate.id))
						continue;

					const std::string label = candidatePass.name + " / " + candidate.name + "##" + candidate.id;

					if (ImGui::Selectable(label.c_str(), resource.reuseFromResourceId == candidate.id))
						resource.reuseFromResourceId = candidate.id;
				}
			}
			ImGui::EndCombo();
		}

		if (!resource.reuseFromResourceId.empty())
			ImGui::TextWrapped("Shares the earlier texture allocation. Read the previous output before this pass overwrites it.");

		ImGui::BeginDisabled(!resource.reuseFromResourceId.empty());

		if (PropertyWidgets::BeginCombo("Dimension", "##Dimension", ShaderResource::TextureDimensionName(resource.texture.dimension)))
		{
			const ShaderResource::TextureDimension dimensions[] = {
				ShaderResource::TextureDimension::Texture2D,
				ShaderResource::TextureDimension::Texture2DArray,
				ShaderResource::TextureDimension::Texture3D,
			};

			for (ShaderResource::TextureDimension dimension : dimensions)
			{
				if (ImGui::Selectable(ShaderResource::TextureDimensionName(dimension), resource.texture.dimension == dimension))
					resource.texture.dimension = dimension;
			}
			ImGui::EndCombo();
		}
		const std::string formatPreview = ShaderResource::TextureFormatDisplayName(resource.texture.format);
		if (PropertyWidgets::BeginCombo("DXGI Format", "##Format", formatPreview.c_str()))
		{
			for (const ShaderResource::TextureFormatOption& formatOption : ShaderResource::TextureFormatOptions())
			{
				const bool selected = resource.texture.format == formatOption.value;

				if (ImGui::Selectable(formatOption.displayName, selected))
					resource.texture.format = formatOption.value;

				if (selected)
					ImGui::SetItemDefaultFocus();
			}
			ImGui::EndCombo();
		}

		ImGui::TextDisabled("DXGI_FORMAT_UNKNOWN inherits the target or reference texture format.");
		DrawResolutionPolicy("TextureResolution", resource.texture.resolution);

		int mipLevels = static_cast<int>(resource.texture.mipLevels);
		if (PropertyWidgets::DragInt("Mip Levels (0 = full chain)", "##MipLevels", &mipLevels, 1.0f, 0, 16))
			resource.texture.mipLevels = static_cast<uint32_t>((std::max)(0, mipLevels));

		if (resource.texture.dimension == ShaderResource::TextureDimension::Texture2DArray)
		{
			int arraySize = static_cast<int>(resource.texture.arraySize);
			if (PropertyWidgets::DragInt("Array Size", "##ArraySize", &arraySize, 1.0f, 1, 2048))
				resource.texture.arraySize = static_cast<uint32_t>((std::max)(1, arraySize));
		}
		else if (resource.texture.dimension == ShaderResource::TextureDimension::Texture3D)
		{
			int depth = static_cast<int>(resource.texture.depth);
			if (PropertyWidgets::DragInt("Depth", "##Depth", &depth, 1.0f, 1, 2048))
				resource.texture.depth = static_cast<uint32_t>((std::max)(1, depth));
		}

		if (PropertyWidgets::BeginCombo("Lifetime", "##Lifetime", ShaderResource::ResourceLifetimeName(resource.texture.lifetime)))
		{
			const ShaderResource::ResourceLifetime lifetimes[] = {
				ShaderResource::ResourceLifetime::Transient,
				ShaderResource::ResourceLifetime::Persistent,
				ShaderResource::ResourceLifetime::History,
			};

			for (ShaderResource::ResourceLifetime lifetime : lifetimes)
			{
				if (ImGui::Selectable(ShaderResource::ResourceLifetimeName(lifetime), resource.texture.lifetime == lifetime))
					resource.texture.lifetime = lifetime;
			}
			ImGui::EndCombo();
		}

		const bool requiresRenderTarget = std::any_of(
			renderPass.outputs.begin(),
			renderPass.outputs.end(),
			[&](const RenderPass::LogicalResourceBindingDisk& output)
			{
				return output.origin == ShaderResource::ResourceOrigin::Runtime &&
					   output.resourceId == resource.id &&
					   output.access == RenderPass::ResourceAccess::RenderTarget;
			});

		const bool requiresUnorderedAccess = std::any_of(
			renderPass.outputs.begin(),
			renderPass.outputs.end(),
			[&](const RenderPass::LogicalResourceBindingDisk& output)
			{
				return output.origin == ShaderResource::ResourceOrigin::Runtime &&
					   output.resourceId == resource.id &&
					   output.access == RenderPass::ResourceAccess::UnorderedAccess;
			});

		const bool requiresCopySourceMatch = std::any_of(
			renderPass.outputs.begin(),
			renderPass.outputs.end(),
			[&](const RenderPass::LogicalResourceBindingDisk& output)
			{
				return output.origin == ShaderResource::ResourceOrigin::Runtime &&
					   output.resourceId == resource.id &&
					   output.access == RenderPass::ResourceAccess::CopyDestination;
			});

		resource.texture.allowRenderTarget = resource.texture.allowRenderTarget || requiresRenderTarget;
		resource.texture.allowUnorderedAccess = resource.texture.allowUnorderedAccess || requiresUnorderedAccess;
		resource.texture.matchReferenceTexture = resource.texture.matchReferenceTexture || requiresCopySourceMatch;

		if (requiresCopySourceMatch)
		{
			resource.texture.allowRenderTarget = false;
			resource.texture.allowUnorderedAccess = false;
		}

		ImGui::BeginDisabled(requiresCopySourceMatch);
		PropertyWidgets::Checkbox("Match Copy Source", "Match Copy Source", &resource.texture.matchReferenceTexture);
		ImGui::EndDisabled();
		ImGui::BeginDisabled(requiresRenderTarget);
		PropertyWidgets::Checkbox("Render Target", "Render Target", &resource.texture.allowRenderTarget);
		ImGui::EndDisabled();
		ImGui::BeginDisabled(requiresUnorderedAccess);
		PropertyWidgets::Checkbox("Unordered Access", "Unordered Access", &resource.texture.allowUnorderedAccess);
		ImGui::EndDisabled();

		if (requiresRenderTarget || requiresUnorderedAccess || requiresCopySourceMatch)
			ImGui::TextUnformatted("Output bindings lock the required resource access flags.");

		ImGui::EndDisabled();
		ImGui::PopID();
		ImGui::TreePop();
	}

	void DrawLogicalBindings(
		RenderPass::RenderPassDisk& renderPass,
		bool outputs,
		std::vector<RenderPass::LogicalResourceBindingDisk>& bindings,
		std::string& selectedOwnerId,
		size_t& selectedIndex)
	{
		const std::string sectionLabel = (outputs ? "Outputs: " : "Inputs: ") + std::to_string(bindings.size()) + (outputs ? "###RenderPassLogicalOutputs" : "###RenderPassLogicalInputs");

		if (!ImGui::TreeNodeEx(
				sectionLabel.c_str(),
				ImGuiTreeNodeFlags_DefaultOpen | ImGuiTreeNodeFlags_SpanAvailWidth | ImGuiTreeNodeFlags_Framed))
		{
			return;
		}

		if (selectedOwnerId != renderPass.id)
		{
			selectedOwnerId = renderPass.id;
			selectedIndex = 0;
		}

		const char* addButtonLabel = "Add##LogicalInput";

		if (outputs)
			addButtonLabel = "Add##LogicalOutput";

		if (ImGui::Button(addButtonLabel))
		{
			RenderPass::LogicalResourceBindingDisk binding{};
			const RenderPass::PassOperation passOperation = RenderPass::ResolvePassOperation(renderPass);
			const bool copyPass = IsTextureCopyOperation(passOperation);
			binding.origin = ShaderResource::ResourceOrigin::Runtime;
			binding.access = RenderPass::ResourceAccess::ShaderResource;
			binding.hlslName = "RuntimeInput" + std::to_string(bindings.size());

			if (outputs)
			{
				binding.hlslName = "OutputColor";
				binding.access = RenderPass::ResourceAccess::RenderTarget;

				if (copyPass)
					binding.access = RenderPass::ResourceAccess::CopyDestination;
				else if (RenderPass::ResolveExecutionMode(renderPass) == RenderPass::ExecutionMode::Compute)
					binding.access = RenderPass::ResourceAccess::UnorderedAccess;
			}
			else if (copyPass)
			{
				binding.origin = ShaderResource::ResourceOrigin::Game;
				binding.access = RenderPass::ResourceAccess::CopySource;
			}

			if (outputs && !renderPass.runtimeResources.empty())
				binding.resourceId = renderPass.runtimeResources.front().id;
			else if (!outputs && binding.origin == ShaderResource::ResourceOrigin::Runtime)
			{
				const std::vector<ShaderResource::CatalogEntry> catalog = ShaderResourceCatalog::GetSnapshot();
				const auto resourceIt = std::find_if(catalog.begin(), catalog.end(), [&](const auto& resource)
													 { return resource.origin == ShaderResource::ResourceOrigin::Runtime &&
															  resource.ownerRenderPassId != renderPass.id &&
															  IsExposedRuntimeResource(resource.id); });

				if (resourceIt != catalog.end())
					binding.resourceId = resourceIt->id;
			}

			uint32_t nextRegister = 0;

			for (const auto& existing : bindings)
				nextRegister = (std::max)(nextRegister, existing.shaderRegister + 1);

			binding.shaderRegister = nextRegister;
			bindings.push_back(std::move(binding));
			selectedIndex = bindings.size() - 1;
		}

		ImGui::SameLine();
		ImGui::BeginDisabled(selectedIndex >= bindings.size());
		const char* removeButtonLabel = "Remove##LogicalInput";

		if (outputs)
			removeButtonLabel = "Remove##LogicalOutput";

		if (ImGui::Button(removeButtonLabel))
		{
			bindings.erase(bindings.begin() + selectedIndex);

			if (selectedIndex && selectedIndex >= bindings.size())
				--selectedIndex;
		}

		ImGui::EndDisabled();

		const char* listId = "LogicalInputList";

		if (outputs)
			listId = "LogicalOutputList";

		if (ImGui::BeginChild(listId, ImVec2(0, 105), ImGuiChildFlags_Borders))
		{
			for (size_t bindingIndex = 0; bindingIndex < bindings.size(); ++bindingIndex)
			{
				const auto& binding = bindings[bindingIndex];
				const char registerPrefix = GameRegisterPrefix(binding.gameResourceViewType);
				std::string target = DisplayNameOrFallback(binding.resourceId, "(none)");

				if (binding.origin == ShaderResource::ResourceOrigin::Game)
					target = std::string(1, registerPrefix) + std::to_string(binding.shaderRegister) + ", space" + std::to_string(binding.registerSpace);

				const std::string label = std::string(ShaderResource::ResourceOriginName(binding.origin)) + " | " +
										  ResourceAccessName(binding.access) + ": " + target +
										  "##LogicalBinding_" + std::to_string(bindingIndex);

				if (ImGui::Selectable(label.c_str(), bindingIndex == selectedIndex))
					selectedIndex = bindingIndex;
			}
		}

		ImGui::EndChild();

		if (selectedIndex >= bindings.size())
		{
			ImGui::TreePop();
			return;
		}

		auto& binding = bindings[selectedIndex];
		const char* propertiesId = "LogicalInputProperties";

		if (outputs)
			propertiesId = "LogicalOutputProperties";

		ImGui::PushID(propertiesId);
		const std::vector<ShaderResource::CatalogEntry> catalog = ShaderResourceCatalog::GetSnapshot();

		if (!outputs)
		{
			if (PropertyWidgets::BeginCombo("Origin", "##Origin", ShaderResource::ResourceOriginName(binding.origin)))
			{
				const ShaderResource::ResourceOrigin origins[] = {
					ShaderResource::ResourceOrigin::Game,
					ShaderResource::ResourceOrigin::Runtime,
					ShaderResource::ResourceOrigin::Disk,
				};

				for (ShaderResource::ResourceOrigin origin : origins)
				{
					if (IsTextureCopyOperation(RenderPass::ResolvePassOperation(renderPass)) &&
						origin == ShaderResource::ResourceOrigin::Disk)
						continue;
					if (ImGui::Selectable(ShaderResource::ResourceOriginName(origin), binding.origin == origin))
					{
						binding.origin = origin;
						binding.resourceId.clear();
						binding.temporalView = ShaderResource::TemporalView::Current;
						binding.access = RenderPass::ResourceAccess::ShaderResource;
						if (IsTextureCopyOperation(RenderPass::ResolvePassOperation(renderPass)))
							binding.access = RenderPass::ResourceAccess::CopySource;
						if (origin == ShaderResource::ResourceOrigin::Game)
							renderPass.inheritedGameBindings.shaderResources = true;
						if (origin == ShaderResource::ResourceOrigin::Disk)
						{
							const auto& imported = DatabaseShaderResources::GetShaderResources();
							if (!imported.empty())
							{
								binding.resourceId = imported.front().id;
								binding.hlslName = imported.front().name;
							}
						}
						else if (origin == ShaderResource::ResourceOrigin::Runtime)
						{
							const auto available = std::find_if(catalog.begin(), catalog.end(), [&](const auto& resource)
							{
								return resource.origin == ShaderResource::ResourceOrigin::Runtime &&
									resource.ownerRenderPassId != renderPass.id && IsExposedRuntimeResource(resource.id);
							});
							if (available != catalog.end())
								binding.resourceId = available->id;
						}
					}
				}

				ImGui::EndCombo();
			}
		}

		if (binding.origin == ShaderResource::ResourceOrigin::Runtime)
		{
			const std::string preview = DisplayNameOrFallback(binding.resourceId, "(none)");

			if (PropertyWidgets::BeginCombo("Runtime Texture", "##Resource", preview.c_str()))
			{
				std::unordered_set<std::string> shownIds;

				for (const auto& resource : renderPass.runtimeResources)
				{
					shownIds.insert(resource.id);

					if (ImGui::Selectable(resource.id.c_str(), binding.resourceId == resource.id))
						binding.resourceId = resource.id;
				}

				if (!outputs)
				{
					for (const auto& resource : catalog)
					{
						if (resource.origin != ShaderResource::ResourceOrigin::Runtime ||
							!IsExposedRuntimeResource(resource.id) ||
							!shownIds.insert(resource.id).second)
						{
							continue;
						}

						const std::string label = resource.name + "##" + resource.id;

						if (ImGui::Selectable(label.c_str(), binding.resourceId == resource.id))
							binding.resourceId = resource.id;
					}
				}

				ImGui::EndCombo();
			}
		}
		else if (binding.origin == ShaderResource::ResourceOrigin::Disk && !outputs)
		{
			if (ImGui::Button("Refresh DDS Resources"))
				ShaderResourceRuntime::ReloadTextures();
			const auto& imported = DatabaseShaderResources::GetShaderResources();
			const ShaderResource::TextureDisk* selected = DatabaseShaderResources::FindShaderResourceById(binding.resourceId);
			std::string preview = DisplayNameOrFallback(binding.resourceId, "(none)");
			if (selected)
				preview = selected->id + " [" + ShaderResource::TextureDimensionName(selected->dimension) + "]";
			if (PropertyWidgets::BeginCombo("DDS Texture", "##DDSResource", preview.c_str()))
			{
				for (const ShaderResource::TextureDisk& resource : imported)
				{
					std::string label = resource.id + " [" + ShaderResource::TextureDimensionName(resource.dimension) + "]";
					if (!resource.validationError.empty())
						label += " (invalid)";
					if (ImGui::Selectable(label.c_str(), binding.resourceId == resource.id))
					{
						binding.resourceId = resource.id;
						if (binding.hlslName.empty())
							binding.hlslName = resource.name;
					}
				}
				ImGui::EndCombo();
			}
			if (selected && !selected->validationError.empty())
				ImGui::TextWrapped("DDS Error: %s", selected->validationError.c_str());
			if (imported.empty())
				ImGui::TextUnformatted("Drop .dds files into ShaderInjector/ShaderResources, then refresh.");
		}
		else if (binding.origin == ShaderResource::ResourceOrigin::Game)
		{
			const std::vector<GameTextureBindingOption> gameBindings = CollectGameTextureBindingOptions(DatabaseRenderPasses::ResolveModifiedShader(renderPass));
			const char registerPrefix = GameRegisterPrefix(binding.gameResourceViewType);
			const std::string preview = std::string(1, registerPrefix) + std::to_string(binding.shaderRegister) + ", space" + std::to_string(binding.registerSpace);
			if (PropertyWidgets::BeginCombo("Game Texture Binding", "##GameTextureBinding", preview.c_str()))
			{
				for (size_t optionIndex = 0; optionIndex < gameBindings.size(); ++optionIndex)
				{
					const GameTextureBindingOption& option = gameBindings[optionIndex];
					const char optionPrefix = GameRegisterPrefix(option.viewType);
					const std::string label = option.name + " (" + optionPrefix +
											  std::to_string(option.shaderRegister) + ", space" +
											  std::to_string(option.registerSpace) + ")##GameBinding_" +
											  std::to_string(optionIndex);

					const bool selected = binding.gameResourceViewType == option.viewType &&
										  binding.shaderRegister == option.shaderRegister &&
										  binding.registerSpace == option.registerSpace;

					if (ImGui::Selectable(label.c_str(), selected))
					{
						binding.hlslName = option.name;
						binding.gameResourceViewType = option.viewType;
						binding.shaderRegister = option.shaderRegister;
						binding.registerSpace = option.registerSpace;
					}
				}

				ImGui::EndCombo();
			}

			if (PropertyWidgets::BeginCombo("Game View Type", "##GameViewType", GameResourceViewTypeName(binding.gameResourceViewType)))
			{
				const RenderPass::GameResourceViewType viewTypes[] = {
					RenderPass::GameResourceViewType::UnorderedAccess,
					RenderPass::GameResourceViewType::ShaderResource,
				};

				for (RenderPass::GameResourceViewType viewType : viewTypes)
				{
					if (ImGui::Selectable(GameResourceViewTypeName(viewType), binding.gameResourceViewType == viewType))
						binding.gameResourceViewType = viewType;
				}

				ImGui::EndCombo();
			}

			int shaderRegister = static_cast<int>(binding.shaderRegister);
			int registerSpace = static_cast<int>(binding.registerSpace);
			const char* registerLabel = "Texture Register";

			if (binding.gameResourceViewType == RenderPass::GameResourceViewType::UnorderedAccess)
				registerLabel = "UAV Register";

			if (PropertyWidgets::DragInt(registerLabel, "##GameRegister", &shaderRegister, 1.0f, 0, 4095))
				binding.shaderRegister = static_cast<uint32_t>((std::max)(0, shaderRegister));

			if (PropertyWidgets::DragInt("Register Space", "##GameSpace", &registerSpace, 1.0f, 0, 4095))
				binding.registerSpace = static_cast<uint32_t>((std::max)(0, registerSpace));

			if (gameBindings.empty())
				ImGui::TextUnformatted("No reflected texture bindings are available; configure the register manually.");
		}

		if (PropertyWidgets::BeginCombo("Access", "##Access", ResourceAccessName(binding.access)))
		{
			const RenderPass::ResourceAccess inputAccesses[] = {
				RenderPass::ResourceAccess::ShaderResource,
				RenderPass::ResourceAccess::CopySource,
			};

			const RenderPass::ResourceAccess fullscreenOutputAccesses[] = {
				RenderPass::ResourceAccess::RenderTarget,
				RenderPass::ResourceAccess::CopyDestination,
			};

			const RenderPass::ResourceAccess computeOutputAccesses[] = {
				RenderPass::ResourceAccess::UnorderedAccess,
				RenderPass::ResourceAccess::CopyDestination,
			};

			const RenderPass::ResourceAccess copyOutputAccesses[] = {
				RenderPass::ResourceAccess::CopyDestination,
			};

			const RenderPass::ResourceAccess gameInputAccesses[] = { RenderPass::ResourceAccess::CopySource };
			const RenderPass::ResourceAccess gameShaderInputAccesses[] = { RenderPass::ResourceAccess::ShaderResource };
			const RenderPass::ResourceAccess diskInputAccesses[] = { RenderPass::ResourceAccess::ShaderResource };

			const RenderPass::ResourceAccess* choices = inputAccesses;
			size_t choiceCount = std::size(inputAccesses);

			if (binding.origin == ShaderResource::ResourceOrigin::Game)
			{
				if (IsTextureCopyOperation(RenderPass::ResolvePassOperation(renderPass)))
				{
					choices = gameInputAccesses;
					choiceCount = std::size(gameInputAccesses);
				}
				else
				{
					choices = gameShaderInputAccesses;
					choiceCount = std::size(gameShaderInputAccesses);
				}
			}
			else if (binding.origin == ShaderResource::ResourceOrigin::Disk)
			{
				choices = diskInputAccesses;
				choiceCount = std::size(diskInputAccesses);
			}

			if (outputs)
			{
				const RenderPass::PassOperation operation = RenderPass::ResolvePassOperation(renderPass);

				if (operation == RenderPass::PassOperation::Copy ||
					operation == RenderPass::PassOperation::TemporalHistory)
				{
					choices = copyOutputAccesses;
					choiceCount = std::size(copyOutputAccesses);
				}
				else if (RenderPass::ResolveExecutionMode(renderPass) == RenderPass::ExecutionMode::Compute)
				{
					choices = computeOutputAccesses;
					choiceCount = std::size(computeOutputAccesses);
				}
				else
				{
					choices = fullscreenOutputAccesses;
					choiceCount = std::size(fullscreenOutputAccesses);
				}
			}

			for (size_t choiceIndex = 0; choiceIndex < choiceCount; ++choiceIndex)
			{
				if (ImGui::Selectable(ResourceAccessName(choices[choiceIndex]), binding.access == choices[choiceIndex]))
				{
					binding.access = choices[choiceIndex];
					RenderPass::NormalizeExecutionResources(renderPass);
				}
			}

			ImGui::EndCombo();
		}

		const bool shaderBinding = (binding.origin == ShaderResource::ResourceOrigin::Runtime ||
								   binding.origin == ShaderResource::ResourceOrigin::Disk) &&
								   ((!outputs && binding.access == RenderPass::ResourceAccess::ShaderResource) ||
									(outputs && binding.access == RenderPass::ResourceAccess::UnorderedAccess));
		if (shaderBinding)
		{
			char hlslName[128]{};
			strncpy_s(hlslName, binding.hlslName.c_str(), _TRUNCATE);
			if (PropertyWidgets::InputText("HLSL Name", "##HlslName", hlslName, sizeof(hlslName)))
				binding.hlslName = hlslName;

			int shaderRegister = static_cast<int>(binding.shaderRegister);
			int registerSpace = static_cast<int>(binding.registerSpace);
			const char* registerLabel = "Texture Register";

			if (outputs)
				registerLabel = "UAV Register";

			if (PropertyWidgets::DragInt(registerLabel, "##Register", &shaderRegister, 1.0f, 0, 4095))
				binding.shaderRegister = static_cast<uint32_t>((std::max)(0, shaderRegister));

			if (PropertyWidgets::DragInt("Register Space", "##Space", &registerSpace, 1.0f, 0, 4095))
				binding.registerSpace = static_cast<uint32_t>((std::max)(0, registerSpace));

			if (!outputs && binding.origin == ShaderResource::ResourceOrigin::Runtime)
			{
				const char* temporalName = "Current";

				if (binding.temporalView == ShaderResource::TemporalView::Previous)
					temporalName = "Previous";

				if (PropertyWidgets::BeginCombo("Temporal View", "##Temporal", temporalName))
				{
					if (ImGui::Selectable("Current", binding.temporalView == ShaderResource::TemporalView::Current))
						binding.temporalView = ShaderResource::TemporalView::Current;

					if (ImGui::Selectable("Previous", binding.temporalView == ShaderResource::TemporalView::Previous))
						binding.temporalView = ShaderResource::TemporalView::Previous;

					ImGui::EndCombo();
				}
			}

			PropertyWidgets::Checkbox("Optional", "Optional", &binding.optional);
		}

		ImGui::PopID();
		ImGui::TreePop();
	}

	void DrawRenderPassSamplers(RenderPass::RenderPassDisk& renderPass)
	{
		const std::string sectionLabel = "Sampler States: " + std::to_string(renderPass.samplers.size()) + "###RenderPassSamplerStates";

		if (!ImGui::TreeNodeEx(
				sectionLabel.c_str(),
				ImGuiTreeNodeFlags_DefaultOpen | ImGuiTreeNodeFlags_SpanAvailWidth | ImGuiTreeNodeFlags_Framed))
		{
			return;
		}

		if (gSelectedSamplerOwnerId != renderPass.id)
		{
			gSelectedSamplerOwnerId = renderPass.id;
			gSelectedSamplerIndex = 0;
		}

		if (ImGui::Button("Add##RenderPassSampler"))
		{
			RenderPass::SamplerStateDisk sampler{};

			for (const RenderPass::SamplerStateDisk& existing : renderPass.samplers)
				sampler.shaderRegister = (std::max)(sampler.shaderRegister, existing.shaderRegister + 1);

			sampler.hlslName = "SI_Sampler" + std::to_string(sampler.shaderRegister);
			renderPass.samplers.push_back(std::move(sampler));
			gSelectedSamplerIndex = renderPass.samplers.size() - 1;
		}

		ImGui::SameLine();
		const bool hasSelectedSampler = gSelectedSamplerIndex < renderPass.samplers.size();
		ImGui::BeginDisabled(!hasSelectedSampler);

		if (ImGui::Button("Remove##RenderPassSampler"))
		{
			renderPass.samplers.erase(renderPass.samplers.begin() + gSelectedSamplerIndex);

			if (gSelectedSamplerIndex >= renderPass.samplers.size() && gSelectedSamplerIndex > 0)
				--gSelectedSamplerIndex;
		}
		ImGui::EndDisabled();

		if (ImGui::BeginChild("RenderPassSamplerList", ImVec2(0.0f, 120.0f), ImGuiChildFlags_Borders))
		{
			for (size_t samplerIndex = 0; samplerIndex < renderPass.samplers.size(); ++samplerIndex)
			{
				const RenderPass::SamplerStateDisk& sampler = renderPass.samplers[samplerIndex];
				const std::string label = "s" + std::to_string(sampler.shaderRegister) +
										  ", space" + std::to_string(sampler.registerSpace) + ": " +
										  DisplayNameOrFallback(sampler.hlslName, "Sampler") +
										  "##RenderPassSampler" + std::to_string(samplerIndex);

				if (ImGui::Selectable(label.c_str(), gSelectedSamplerIndex == samplerIndex))
					gSelectedSamplerIndex = samplerIndex;
			}
		}

		ImGui::EndChild();

		if (gSelectedSamplerIndex < renderPass.samplers.size())
		{
			RenderPass::SamplerStateDisk& sampler = renderPass.samplers[gSelectedSamplerIndex];
			ImGui::PushID("SelectedRenderPassSampler");

			char hlslName[128]{};
			strncpy_s(hlslName, sampler.hlslName.c_str(), _TRUNCATE);
			if (PropertyWidgets::InputText("HLSL Sampler Name", "##HlslSamplerName", hlslName, sizeof(hlslName)))
				sampler.hlslName = hlslName;

			int shaderRegister = static_cast<int>(sampler.shaderRegister);
			int registerSpace = static_cast<int>(sampler.registerSpace);

			if (PropertyWidgets::DragInt("Sampler Register", "##SamplerRegister", &shaderRegister, 1.0f, 0, 2047))
				sampler.shaderRegister = static_cast<uint32_t>((std::max)(0, shaderRegister));

			if (PropertyWidgets::DragInt("Register Space", "##SamplerRegisterSpace", &registerSpace, 1.0f, 0, 4095))
				sampler.registerSpace = static_cast<uint32_t>((std::max)(0, registerSpace));

			constexpr NamedUnsignedValue filterOptions[] = {
				{D3D12_FILTER_MIN_MAG_MIP_POINT, "Min/Mag/Mip Point"},
				{D3D12_FILTER_MIN_MAG_POINT_MIP_LINEAR, "Min/Mag Point, Mip Linear"},
				{D3D12_FILTER_MIN_POINT_MAG_LINEAR_MIP_POINT, "Min Point, Mag Linear, Mip Point"},
				{D3D12_FILTER_MIN_POINT_MAG_MIP_LINEAR, "Min Point, Mag/Mip Linear"},
				{D3D12_FILTER_MIN_LINEAR_MAG_MIP_POINT, "Min Linear, Mag/Mip Point"},
				{D3D12_FILTER_MIN_LINEAR_MAG_POINT_MIP_LINEAR, "Min Linear, Mag Point, Mip Linear"},
				{D3D12_FILTER_MIN_MAG_LINEAR_MIP_POINT, "Min/Mag Linear, Mip Point"},
				{D3D12_FILTER_MIN_MAG_MIP_LINEAR, "Min/Mag/Mip Linear"},
				{D3D12_FILTER_ANISOTROPIC, "Anisotropic"},
				{D3D12_FILTER_COMPARISON_MIN_MAG_MIP_POINT, "Comparison Point"},
				{D3D12_FILTER_COMPARISON_MIN_MAG_MIP_LINEAR, "Comparison Linear"},
				{D3D12_FILTER_COMPARISON_ANISOTROPIC, "Comparison Anisotropic"},
				{D3D12_FILTER_MINIMUM_MIN_MAG_MIP_LINEAR, "Minimum Linear"},
				{D3D12_FILTER_MAXIMUM_MIN_MAG_MIP_LINEAR, "Maximum Linear"},
			};


			DrawNamedUnsignedCombo("Filter", "##SamplerFilter", sampler.filter, filterOptions);

			constexpr NamedUnsignedValue addressOptions[] = {
				{D3D12_TEXTURE_ADDRESS_MODE_WRAP, "Wrap"},
				{D3D12_TEXTURE_ADDRESS_MODE_MIRROR, "Mirror"},
				{D3D12_TEXTURE_ADDRESS_MODE_CLAMP, "Clamp"},
				{D3D12_TEXTURE_ADDRESS_MODE_BORDER, "Border"},
				{D3D12_TEXTURE_ADDRESS_MODE_MIRROR_ONCE, "Mirror Once"},
			};


			DrawNamedUnsignedCombo("Address U", "##SamplerAddressU", sampler.addressU, addressOptions);


			DrawNamedUnsignedCombo("Address V", "##SamplerAddressV", sampler.addressV, addressOptions);


			DrawNamedUnsignedCombo("Address W", "##SamplerAddressW", sampler.addressW, addressOptions);

			PropertyWidgets::DragFloat("Mip LOD Bias", "##SamplerMipLodBias", &sampler.mipLodBias, 0.05f, -16.0f, 16.0f);
			int maximumAnisotropy = static_cast<int>(sampler.maximumAnisotropy);
			if (PropertyWidgets::DragInt("Maximum Anisotropy", "##SamplerMaximumAnisotropy", &maximumAnisotropy, 1.0f, 1, 16))
				sampler.maximumAnisotropy = static_cast<uint32_t>((std::clamp)(maximumAnisotropy, 1, 16));

			if (PropertyWidgets::Checkbox("Comparison Sampler", "Comparison Sampler", &sampler.comparisonSampler))
			{
				sampler.filter = D3D12_FILTER_MIN_MAG_MIP_LINEAR;

				if (sampler.comparisonSampler)
					sampler.filter = D3D12_FILTER_COMPARISON_MIN_MAG_MIP_LINEAR;
			}

			if (sampler.comparisonSampler)
			{
				constexpr NamedUnsignedValue comparisonOptions[] = {
					{D3D12_COMPARISON_FUNC_NEVER, "Never"},
					{D3D12_COMPARISON_FUNC_LESS, "Less"},
					{D3D12_COMPARISON_FUNC_EQUAL, "Equal"},
					{D3D12_COMPARISON_FUNC_LESS_EQUAL, "Less Equal"},
					{D3D12_COMPARISON_FUNC_GREATER, "Greater"},
					{D3D12_COMPARISON_FUNC_NOT_EQUAL, "Not Equal"},
					{D3D12_COMPARISON_FUNC_GREATER_EQUAL, "Greater Equal"},
					{D3D12_COMPARISON_FUNC_ALWAYS, "Always"},
				};

				DrawNamedUnsignedCombo("Comparison Function", "##SamplerComparisonFunction", sampler.comparisonFunction, comparisonOptions);
			}

			PropertyWidgets::ColorEdit4("Border Color", "##SamplerBorderColor", sampler.borderColor.data());
			PropertyWidgets::DragFloat("Minimum LOD", "##SamplerMinimumLod", &sampler.minimumLod, 0.1f, 0.0f, 32.0f);

			bool unboundedMaximumLod = sampler.maximumLod >= D3D12_FLOAT32_MAX * 0.5f;

			if (PropertyWidgets::Checkbox("Unbounded Maximum LOD", "Unbounded Maximum LOD", &unboundedMaximumLod))
			{
				sampler.maximumLod = (std::max)(sampler.minimumLod, 16.0f);

				if (unboundedMaximumLod)
					sampler.maximumLod = D3D12_FLOAT32_MAX;
			}

			if (!unboundedMaximumLod)
			{
				if (PropertyWidgets::DragFloat("Maximum LOD", "##SamplerMaximumLod", &sampler.maximumLod, 0.1f, 0.0f, 32.0f))
					sampler.maximumLod = (std::max)(sampler.minimumLod, sampler.maximumLod);
			}

			ImGui::TextWrapped("The selected s-register must exist in a dynamic sampler table in the linked game root signature. D3D12 static samplers cannot be replaced.");
			ImGui::PopID();
		}

		ImGui::TreePop();
	}

	static void DrawRenderPassCompileProgress()
	{
		const DatabaseRenderPasses::RenderPassCompileProgress progress = DatabaseRenderPasses::GetRenderPassCompileProgress();

		if (progress.total == 0 || progress.completed >= progress.total)
			return;

		std::string overlay = "Compiling Render Pass shaders " + std::to_string(progress.completed) + "/" + std::to_string(progress.total);

		if (progress.failed > 0)
			overlay += " (" + std::to_string(progress.failed) + " failed)";

		ImGui::ProgressBar(static_cast<float>(progress.completed) / static_cast<float>(progress.total), ImVec2(-FLT_MIN, 0), overlay.c_str());

		if (ImGui::IsItemHovered())
			ImGui::SetTooltip("Current Render Pass shaders stay active until a successful compile is applied.\nIncludes per-target shader variants. Base compiles running=%d queued/pending jobs=%d", progress.running, progress.queued);
	}

	void DrawRenderPasses()
	{
		DatabaseRenderPasses::EnsureRenderPassesLoaded();
		DatabaseModifiedShaders::EnsureModifiedShadersLoaded();
		DatabaseShaderResources::EnsureShaderResourcesLoaded();

		if (!HookD3D12::gLoadedShaderTargetsOnce)
			HookD3D12::RefreshLoadedShaderTargets();

		const std::vector<RenderPass::RenderPassDisk>& renderPasses = DatabaseRenderPasses::GetRenderPasses();
		const std::string renderPassesHeader = "Render Passes: " + std::to_string(renderPasses.size()) + "###RenderPasses";

		if (!ImGui::CollapsingHeader(renderPassesHeader.c_str()))
			return;

		ImGui::Indent(indentSpace);
		ImGui::Spacing();

		DrawRenderPassCompileProgress();

		if (ImGui::Button("Refresh##RenderPasses"))
		{
			DatabaseModifiedShaders::RefreshModifiedShaders();
			HookD3D12::RefreshLoadedShaderTargets();
			DatabaseRenderPasses::RefreshRenderPasses();

			if (!gSelectedRenderPassId.empty() && !DatabaseRenderPasses::FindRenderPassById(gSelectedRenderPassId))
				gSelectedRenderPassId.clear();
		}

		ImGui::SameLine();

		if (ImGui::Button("Open Folder##RenderPasses") && !ShaderInjectorIO::OpenDirectory(ShaderInjectorIO::GetRenderPassesDirectory()))
		{
			WriteToRuntimeLogError("Could not open the Render Passes folder.");
		}

		ImGui::SameLine();

		const bool hasRenderPassShaderTemplates = std::any_of(
			renderPasses.begin(),
			renderPasses.end(),
			[](const RenderPass::RenderPassDisk& renderPass)
			{
				return RenderPass::HasShaderTemplate(renderPass);
			});

		const DatabaseRenderPasses::RenderPassCompileProgress compileProgress = DatabaseRenderPasses::GetRenderPassCompileProgress();
		const bool renderPassCompileActive = compileProgress.total > compileProgress.completed;

		ImGui::BeginDisabled(!hasRenderPassShaderTemplates || renderPassCompileActive);

		if (ImGui::Button("Recompile All##RenderPasses"))
		{
			const DatabaseRenderPasses::RenderPassShaderBatchCompileResult result = DatabaseRenderPasses::QueueAllRenderPassShaderCompiles();

			const std::string summary =
				"Recompile All Render Pass Shaders: queued=" +
				std::to_string(result.compiledRenderPassCount) +
				" failed=" + std::to_string(result.failedRenderPassCount) +
				" skipped=" + std::to_string(result.skippedRenderPassCount);

			for (const std::string& error : result.errors)
				WriteToRuntimeLogError("Could not compile Render Pass shaders: " + error);

			if (result.failedRenderPassCount == 0)
				WriteToRuntimeLogSuccess(summary);
			else
				WriteToRuntimeLogError(summary);
		}

		ImGui::EndDisabled();

		ImGui::SameLine();

		if (ImGui::Button("Create Render Pass"))
		{
			std::string newRenderPassId;

			if (DatabaseRenderPasses::CreateRenderPass(newRenderPassId))
			{
				gSelectedRenderPassId = newRenderPassId;
				gRenderPassNameBufferId.clear();
				WriteToRuntimeLogSuccess("Created Render Pass: " + newRenderPassId);
			}
			else
			{
				WriteToRuntimeLogError("Failed to create Render Pass.");
			}
		}

		const std::vector<RenderPass::RenderPassDisk>& refreshedRenderPasses = DatabaseRenderPasses::GetRenderPasses();
		RenderPassGraph::Compilation renderPassGraph;
		const std::vector<const RenderPass::RenderPassDisk*> executionOrderedRenderPasses = BuildExecutionOrderedRenderPasses(refreshedRenderPasses, renderPassGraph);

		if (refreshedRenderPasses.empty())
		{
			ImGui::TextUnformatted("No Render Passes found.");
			ImGui::Spacing();
			ImGui::Unindent(indentSpace);
			return;
		}

		if (gSelectedRenderPassId.empty() || !DatabaseRenderPasses::FindRenderPassById(gSelectedRenderPassId))
			gSelectedRenderPassId = executionOrderedRenderPasses.front()->id;

		//sorting changes the display only; graph execution order remains unchanged.
		const ImGuiTableFlags tableFlags = ImGuiTableFlags_SizingStretchProp | ImGuiTableFlags_Sortable | ImGuiTableFlags_SortMulti | ImGuiTableFlags_Resizable | ImGuiTableFlags_RowBg | ImGuiTableFlags_BordersOuter | ImGuiTableFlags_ScrollY;

		if (ImGui::BeginTable("RenderPassList##RenderPasses", 4, tableFlags, ImVec2(0, 15 * ImGui::GetFontSize())))
		{
			ImGui::TableSetupColumn("Order", ImGuiTableColumnFlags_DefaultSort, 0.7f);
			ImGui::TableSetupColumn("Name", ImGuiTableColumnFlags_None, 2.5f);
			ImGui::TableSetupColumn("Operation", ImGuiTableColumnFlags_None, 1.5f);
			ImGui::TableSetupColumn("Status", ImGuiTableColumnFlags_NoSort, 1.5f);
			ImGui::TableSetupScrollFreeze(0, 1);
			ImGui::TableHeadersRow();

			std::vector<size_t> displayedIndices;

			for (size_t executionIndex = 0; executionIndex < executionOrderedRenderPasses.size(); ++executionIndex)
				displayedIndices.push_back(executionIndex);

			const ImGuiTableSortSpecs* sortSpecifications = ImGui::TableGetSortSpecs();

			std::stable_sort(displayedIndices.begin(), displayedIndices.end(), [&](size_t leftIndex, size_t rightIndex)
			{
				if (sortSpecifications)
				{
					for (int sortIndex = 0; sortIndex < sortSpecifications->SpecsCount; ++sortIndex)
					{
						const ImGuiTableColumnSortSpecs& specification = sortSpecifications->Specs[sortIndex];
						int order = 0;

						if (specification.ColumnIndex == 0)
						{
							if (leftIndex < rightIndex)
								order = -1;
							else if (leftIndex > rightIndex)
								order = 1;
						}
						else if (specification.ColumnIndex == 1)
							order = DisplayNameOrFallback(executionOrderedRenderPasses[leftIndex]->name, executionOrderedRenderPasses[leftIndex]->id).compare(DisplayNameOrFallback(executionOrderedRenderPasses[rightIndex]->name, executionOrderedRenderPasses[rightIndex]->id));
						else if (specification.ColumnIndex == 2)
							order = std::string(RenderPass::PassOperationName(RenderPass::ResolvePassOperation(*executionOrderedRenderPasses[leftIndex]))).compare(RenderPass::PassOperationName(RenderPass::ResolvePassOperation(*executionOrderedRenderPasses[rightIndex])));

						if (order == 0)
							continue;

						if (specification.SortDirection == ImGuiSortDirection_Descending)
							return order > 0;

						return order < 0;
					}
				}

				return leftIndex < rightIndex;
			});

			for (size_t executionIndex : displayedIndices)
			{
				const RenderPass::RenderPassDisk& renderPass = *executionOrderedRenderPasses[executionIndex];
				std::string label = DisplayNameOrFallback(renderPass.name, renderPass.id);
				std::string status = "Active";
				const RenderPassGraph::CompiledNode* graphNode = FindCompiledRenderPassNode(renderPassGraph, renderPass.id);
				const bool graphValid = graphNode && graphNode->valid;

				const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader = DatabaseRenderPasses::ResolveModifiedShader(renderPass);
				const bool eventChainActive = DatabaseRenderPasses::IsEventChainActive(renderPass);
				const bool stoppedUnread = DatabaseRenderPasses::IsRenderPassUnread(renderPass.id);
				bool hasResolvedShaderTarget = false;

				if (modifiedShader)
				{
					for (const ShaderTarget::ShaderTargetDisk& shaderTarget : HookD3D12::gLoadedShaderTargets)
					{
						if (shaderTarget.modifiedShaderId == modifiedShader->id && HookD3D12::IsShaderTargetEffectivelyEnabled(shaderTarget))
						{
							hasResolvedShaderTarget = true;
							break;
						}
					}
				}

				if (!renderPass.enabled)
					status = "Disabled";
				else if (stoppedUnread)
					status = "Not needed";
				else if (renderPass.event.id.empty())
					status = "Event not set";
				else if (!graphValid)
					status = "Invalid graph";
				else if (!eventChainActive)
					status = "Event unavailable";
				else if (!modifiedShader)
					status = "Shader missing";
				else if (!modifiedShader->enabled)
					status = "Shader disabled";
				else if (!hasResolvedShaderTarget)
					status = "Waiting for target";

				ImGui::TableNextRow();
				ImGui::TableSetColumnIndex(0);
				ImGui::Text("%zu", executionIndex + 1);
				ImGui::TableSetColumnIndex(1);
				label += "##RenderPass_" + renderPass.id;

				const bool selected = renderPass.id == gSelectedRenderPassId;
				const bool active = renderPass.enabled && !stoppedUnread && graphValid && eventChainActive && modifiedShader &&
									modifiedShader->enabled && hasResolvedShaderTarget;
				const bool invalidGraph = status == "Invalid graph";

				//invalid graph rows remain visible in yellow even when they are not selected.
				if (invalidGraph)
				{
					ImGui::PushStyleColor(ImGuiCol_Header, ImVec4(0.42f, 0.34f, 0.08f, 1.0f));
					ImGui::PushStyleColor(ImGuiCol_HeaderHovered, ImVec4(0.55f, 0.45f, 0.12f, 1.0f));
					ImGui::PushStyleColor(ImGuiCol_HeaderActive, ImVec4(0.65f, 0.54f, 0.16f, 1.0f));
				}

				else if (active)
				{
					ImGui::PushStyleColor(ImGuiCol_Header, ImVec4(0.12f, 0.38f, 0.16f, 1.0f));
					ImGui::PushStyleColor(ImGuiCol_HeaderHovered, ImVec4(0.16f, 0.50f, 0.22f, 1.0f));
					ImGui::PushStyleColor(ImGuiCol_HeaderActive, ImVec4(0.20f, 0.62f, 0.28f, 1.0f));
				}

				if (ImGui::Selectable(label.c_str(), selected || active || invalidGraph, ImGuiSelectableFlags_SpanAllColumns))
				{
					gSelectedRenderPassId = renderPass.id;
					gRenderPassNameBufferId.clear();
				}

				if (active || invalidGraph)
					ImGui::PopStyleColor(3);

				ImGui::TableSetColumnIndex(2);
				ImGui::TextUnformatted(RenderPass::PassOperationName(RenderPass::ResolvePassOperation(renderPass)));
				ImGui::TableSetColumnIndex(3);
				ImGui::TextUnformatted(status.c_str());
			}

			ImGui::EndTable();
		}

		RenderPass::RenderPassDisk* renderPass = DatabaseRenderPasses::FindRenderPassById(gSelectedRenderPassId);

		if (!renderPass)
		{
			ImGui::Unindent(indentSpace);
			return;
		}

		if (gRenderPassNameBufferId != renderPass->id)
		{
			strncpy_s(gRenderPassNameBuffer, renderPass->name.c_str(), _TRUNCATE);
			gRenderPassNameBufferId = renderPass->id;
		}

		ImGui::SeparatorText(DisplayNameOrFallback(renderPass->name, renderPass->id).c_str());
		ImGui::Indent(indentSpace);
		const RenderPassGraph::CompiledNode* selectedGraphNode = FindCompiledRenderPassNode(renderPassGraph, renderPass->id);

		if (renderPass->enabled && selectedGraphNode && !selectedGraphNode->valid && !selectedGraphNode->error.empty())
		{
			ImGui::PushStyleColor(ImGuiCol_Text, ImVec4(1.0f, 0.35f, 0.35f, 1.0f));
			ImGui::TextWrapped("Graph Error: %s", selectedGraphNode->error.c_str());
			ImGui::PopStyleColor();
		}

		bool renderPassEnabled = renderPass->enabled;

		if (PropertyWidgets::Checkbox("Enabled", "##RenderPassEnabled", &renderPassEnabled) && !DatabaseRenderPasses::SetRenderPassEnabled(renderPass->id, renderPassEnabled))
			WriteToRuntimeLogError("Could not update Render Pass enabled state: " + renderPass->name);

		PropertyWidgets::InputText("Name", "##RenderPassName", gRenderPassNameBuffer, sizeof(gRenderPassNameBuffer));

		if (PropertyWidgets::BeginCombo("Type", "##RenderPassType", RenderPass::TypeName(renderPass->type)))
		{
			const RenderPass::RenderPassType typeOptions[] = {
				RenderPass::RenderPassType::Custom,
				RenderPass::RenderPassType::MipChain,
				RenderPass::RenderPassType::DownsampleUpsample,
				RenderPass::RenderPassType::TemporalHistory,
				RenderPass::RenderPassType::ReplacementPixelShader,
				RenderPass::RenderPassType::ReplacementComputeShader,
			};

			for (RenderPass::RenderPassType typeOption : typeOptions)
			{
				const bool selected = renderPass->type == typeOption;

				if (ImGui::Selectable(RenderPass::TypeName(typeOption), selected) && !selected)
				{
					renderPass->type = typeOption;
					renderPass->operation = RenderPass::PassOperation::Automatic;
					renderPass->executionMode = RenderPass::ExecutionMode::Automatic;
					renderPass->timing = RenderPass::timingBefore;
					renderPass->vertexShaderSourceFile.clear();
					renderPass->fragmentShaderSourceFile.clear();
					renderPass->vertexShaderCompiledBlobFile.clear();
					renderPass->fragmentShaderCompiledBlobFile.clear();
					renderPass->vertexShaderBlob.clear();
					renderPass->fragmentShaderBlob.clear();
					renderPass->vertexShaderBlobHash = 0;
					renderPass->fragmentShaderBlobHash = 0;
					ClearRenderPassUpsampleShader(*renderPass);
					RenderPass::ResolveShaderPaths(*renderPass);

					if (typeOption == RenderPass::RenderPassType::MipChain)
					{
						const ModifiedShader::ModifiedShaderPackageDisk* modifiedShader = DatabaseRenderPasses::ResolveModifiedShader(*renderPass);
						ApplyDefaultMipSourceBinding(*renderPass, modifiedShader);
						ApplyAutomaticExecutionMode(*renderPass, modifiedShader);
					}
					else if (typeOption == RenderPass::RenderPassType::TemporalHistory)
					{
						RenderPass::ConfigureTemporalHistoryPass(*renderPass);
					}
					else if (typeOption == RenderPass::RenderPassType::DownsampleUpsample)
					{
						ApplyAutomaticExecutionMode(*renderPass, DatabaseRenderPasses::ResolveModifiedShader(*renderPass));
					}
				}
			}

			ImGui::EndCombo();
		}

		const bool customPassType = renderPass->type == RenderPass::RenderPassType::Custom;

		if (!customPassType)
			renderPass->operation = RenderPass::PassOperation::Automatic;

		ImGui::BeginDisabled(!customPassType);

		if (PropertyWidgets::BeginCombo("Operation", "##RenderPassOperation", RenderPass::PassOperationName(renderPass->operation)))
		{
			const RenderPass::PassOperation operations[] = {
				RenderPass::PassOperation::Automatic,
				RenderPass::PassOperation::Custom,
				RenderPass::PassOperation::Downsample,
				RenderPass::PassOperation::UpsampleChain,
				RenderPass::PassOperation::Copy,
			};

			for (RenderPass::PassOperation operation : operations)
			{
				if (ImGui::Selectable(RenderPass::PassOperationName(operation), renderPass->operation == operation) &&
					renderPass->operation != operation)
				{
					renderPass->operation = operation;
					renderPass->vertexShaderSourceFile.clear();
					renderPass->fragmentShaderSourceFile.clear();
					renderPass->vertexShaderCompiledBlobFile.clear();
					renderPass->fragmentShaderCompiledBlobFile.clear();
					renderPass->vertexShaderBlob.clear();
					renderPass->fragmentShaderBlob.clear();
					renderPass->vertexShaderBlobHash = 0;
					renderPass->fragmentShaderBlobHash = 0;
					RenderPass::ResolveShaderPaths(*renderPass);
				}
			}

			ImGui::EndCombo();
		}

		ImGui::EndDisabled();

		const RenderPass::PassOperation configuredOperation = RenderPass::ResolvePassOperation(*renderPass);

		const bool configurableExecutionMode =
			(renderPass->type == RenderPass::RenderPassType::MipChain) ||
			(renderPass->type == RenderPass::RenderPassType::DownsampleUpsample) ||
			(customPassType &&
			 (configuredOperation == RenderPass::PassOperation::Custom ||
			  configuredOperation == RenderPass::PassOperation::Downsample ||
			  configuredOperation == RenderPass::PassOperation::UpsampleChain));

		ImGui::BeginDisabled(!configurableExecutionMode);

		if (PropertyWidgets::BeginCombo("Execution Mode", "##RenderPassExecutionMode", RenderPass::ExecutionModeName(RenderPass::ResolveExecutionMode(*renderPass))))
		{
			const RenderPass::ExecutionMode modes[] = {
				RenderPass::ExecutionMode::FullscreenPixel,
				RenderPass::ExecutionMode::Compute,
			};

			for (RenderPass::ExecutionMode mode : modes)
			{
				if (ImGui::Selectable(RenderPass::ExecutionModeName(mode), renderPass->executionMode == mode) &&
					renderPass->executionMode != mode)
				{
					SetRenderPassExecutionMode(*renderPass, mode);
				}
			}

			ImGui::EndCombo();
		}

		ImGui::EndDisabled();
		RenderPass::NormalizeExecutionResources(*renderPass);

		const bool downsampleUpsamplePass = renderPass->type == RenderPass::RenderPassType::DownsampleUpsample;

		if (downsampleUpsamplePass)
		{
			const std::string factorLabel = std::to_string(renderPass->chainDownsampleFactor) + "x";

			if (PropertyWidgets::BeginCombo("Chain Downsample Factor", "##RenderPassChainDownsampleFactor", factorLabel.c_str()))
			{
				for (uint32_t factor = 2; factor <= 1024; factor *= 2)
				{
					const std::string optionLabel = std::to_string(factor) + "x";

					if (ImGui::Selectable(optionLabel.c_str(), renderPass->chainDownsampleFactor == factor))
						renderPass->chainDownsampleFactor = factor;
				}

				ImGui::EndCombo();
			}

			ImGui::TextWrapped("Each stage halves the source dimensions, then the upsample shader returns through those sizes to the full source resolution. Bind a separate output texture matching the source dimensions.");
		}

		if (RenderPass::ResolveExecutionMode(*renderPass) == RenderPass::ExecutionMode::Compute)
		{
			if (PropertyWidgets::BeginCombo("Dispatch Mode", "##RenderPassDispatchMode", DispatchModeName(renderPass->dispatch.mode)))
			{
				const RenderPass::DispatchMode modes[] = {
					RenderPass::DispatchMode::InheritOriginal,
					RenderPass::DispatchMode::ScaleByResolution,
					RenderPass::DispatchMode::ExplicitThreadGroups,
				};

				for (RenderPass::DispatchMode mode : modes)
				{
					if (ImGui::Selectable(DispatchModeName(mode), renderPass->dispatch.mode == mode))
						renderPass->dispatch.mode = mode;
				}

				ImGui::EndCombo();
			}

			int groupSize[3] = {
				static_cast<int>(renderPass->dispatch.threadGroupSizeX),
				static_cast<int>(renderPass->dispatch.threadGroupSizeY),
				static_cast<int>(renderPass->dispatch.threadGroupSizeZ)};

			if (PropertyWidgets::DragInt3("Thread Group Size", "##RenderPassThreadGroupSize", groupSize, 1.0f, 1, 1024))
			{
				renderPass->dispatch.threadGroupSizeX = static_cast<uint32_t>((std::max)(1, groupSize[0]));
				renderPass->dispatch.threadGroupSizeY = static_cast<uint32_t>((std::max)(1, groupSize[1]));
				renderPass->dispatch.threadGroupSizeZ = static_cast<uint32_t>((std::max)(1, groupSize[2]));
			}

			if (renderPass->dispatch.mode == RenderPass::DispatchMode::ExplicitThreadGroups)
			{
				int groupCount[3] = {
					static_cast<int>(renderPass->dispatch.explicitGroupCountX),
					static_cast<int>(renderPass->dispatch.explicitGroupCountY),
					static_cast<int>(renderPass->dispatch.explicitGroupCountZ)};

				if (PropertyWidgets::DragInt3("Thread Group Count", "##RenderPassThreadGroupCount", groupCount, 1.0f, 1, 65535))
				{
					renderPass->dispatch.explicitGroupCountX = static_cast<uint32_t>((std::max)(1, groupCount[0]));
					renderPass->dispatch.explicitGroupCountY = static_cast<uint32_t>((std::max)(1, groupCount[1]));
					renderPass->dispatch.explicitGroupCountZ = static_cast<uint32_t>((std::max)(1, groupCount[2]));
				}
			}
		}

		if (PropertyWidgets::BeginCombo("Texture Layout", "##RenderPassTextureLayout", TextureLayoutName(renderPass->textureLayout)))
		{
			const RenderPass::TextureLayout layouts[] = {
				RenderPass::TextureLayout::SceneBuffer,
				RenderPass::TextureLayout::ViewLocal,
			};

			for (RenderPass::TextureLayout layout : layouts)
			{
				if (ImGui::Selectable(TextureLayoutName(layout), renderPass->textureLayout == layout))
					renderPass->textureLayout = layout;
			}

			ImGui::EndCombo();
		}

		if (ImGui::IsItemHovered())
			ImGui::SetTooltip("Scene buffer: textures span Unreal's full-size scene buffer and dynamic resolution renders only the view\n"
							  "rectangle inside them; the pass shades only that part (shaders map texels through ViewRectangle).\n"
							  "View local: the whole texture maps to the view (texel / size is a view UV) and is written every frame;\n"
							  "cost stays fixed while dynamic resolution moves.");

		if (DrawResolutionPolicy("PassResolution", renderPass->resolution, "Apply to Runtime Textures"))
		{
			for (auto& resource : renderPass->runtimeResources)
				resource.texture.resolution = renderPass->resolution;
		}

		PropertyWidgets::Checkbox("Run Only When Read", "##RenderPassRunOnlyWhenRead", &renderPass->runOnlyWhenRead);

		if (ImGui::IsItemHovered())
			ImGui::SetTooltip("Stops this pass while no enabled pass reads its textures or is anchored to it. Meant for shared passes such as\n"
							  "the depth and velocity prepass. Turn it off to preview the pass in Debug Views while nothing uses it.");

		PropertyWidgets::Checkbox("Track Resource Bindings", "##RenderPassTrackResourceBindings", &renderPass->trackResourceBindings);

		if (renderPass->trackResourceBindings)
		{
			int maximumTrackedDescriptors = static_cast<int>(renderPass->maximumTrackedDescriptors);

			if (PropertyWidgets::DragInt("Maximum Table Descriptors", "##RenderPassMaximumTableDescriptors", &maximumTrackedDescriptors, 1.0f, 1, 1024))
			{
				renderPass->maximumTrackedDescriptors = static_cast<uint32_t>((std::max)(1, maximumTrackedDescriptors));
			}
		}

		if (PropertyWidgets::BeginCombo("Event Type", "##RenderPassEventType", RenderPass::EventTypeName(renderPass->event.type)))
		{
			const RenderPass::EventType eventTypes[] = {
				RenderPass::EventType::ModifiedShader,
				RenderPass::EventType::RenderPass,
			};

			for (RenderPass::EventType eventType : eventTypes)
			{
				const bool selected = renderPass->event.type == eventType;

				if (ImGui::Selectable(RenderPass::EventTypeName(eventType), selected) && !selected)
				{
					renderPass->event.type = eventType;
					renderPass->event.id.clear();
				}
			}

			ImGui::EndCombo();
		}

		std::string eventPreview = "(none)";

		if (!renderPass->event.id.empty())
		{
			if (renderPass->event.type == RenderPass::EventType::ModifiedShader)
			{
				const ModifiedShader::ModifiedShaderPackageDisk* eventModifiedShader = DatabaseModifiedShaders::FindModifiedShaderById(renderPass->event.id);

				eventPreview = renderPass->event.id + " (missing)";

				if (eventModifiedShader)
					eventPreview = DatabaseModifiedShaders::DisplayName(*eventModifiedShader);
			}
			else
			{
				const RenderPass::RenderPassDisk* eventRenderPass = DatabaseRenderPasses::FindRenderPassByIdReadOnly(renderPass->event.id);

				eventPreview = renderPass->event.id + " (missing)";

				if (eventRenderPass)
					eventPreview = eventRenderPass->name;
			}
		}

		if (PropertyWidgets::BeginCombo("Event", "##RenderPassEvent", eventPreview.c_str()))
		{
			if (ImGui::Selectable("(none)", renderPass->event.id.empty()))
				renderPass->event.id.clear();

			if (renderPass->event.type == RenderPass::EventType::ModifiedShader)
			{
				const std::vector<ModifiedShader::ModifiedShaderPackageDisk>& modifiedShaders = DatabaseModifiedShaders::GetModifiedShaders();

				for (size_t modifiedShaderIndex = 0; modifiedShaderIndex < modifiedShaders.size(); ++modifiedShaderIndex)
				{
					const ModifiedShader::ModifiedShaderPackageDisk& modifiedShader = modifiedShaders[modifiedShaderIndex];
					const bool selected = modifiedShader.id == renderPass->event.id;

					std::string label = DatabaseModifiedShaders::DisplayName(modifiedShader);

					if (!modifiedShader.enabled)
						label += " (disabled)";

					label += "##RenderPassEventModifiedShader_" + std::to_string(modifiedShaderIndex);

					if (ImGui::Selectable(label.c_str(), selected))
					{
						renderPass->event.id = modifiedShader.id;
						ApplyAutomaticExecutionMode(*renderPass, &modifiedShader);

						if (renderPass->type == RenderPass::RenderPassType::MipChain)
							ApplyDefaultMipSourceBinding(*renderPass, &modifiedShader);
					}
				}
			}
			else
			{
				for (size_t eventRenderPassIndex = 0; eventRenderPassIndex < refreshedRenderPasses.size(); ++eventRenderPassIndex)
				{
					const RenderPass::RenderPassDisk& eventRenderPass = refreshedRenderPasses[eventRenderPassIndex];

					if (!DatabaseRenderPasses::CanReferenceRenderPass(renderPass->id, eventRenderPass.id))
						continue;

					const bool selected = eventRenderPass.id == renderPass->event.id;

					std::string label = eventRenderPass.name + " [" + RenderPass::TypeName(eventRenderPass.type) + "]";

					if (!eventRenderPass.enabled)
						label += " (disabled)";

					label += "##RenderPassEventRenderPass_" + std::to_string(eventRenderPassIndex);

					if (ImGui::Selectable(label.c_str(), selected))
					{
						renderPass->event.id = eventRenderPass.id;

						ApplyAutomaticExecutionMode(
							*renderPass,
							DatabaseRenderPasses::ResolveModifiedShader(eventRenderPass));

						if (renderPass->type == RenderPass::RenderPassType::MipChain)
						{
							ApplyDefaultMipSourceBinding(*renderPass, DatabaseRenderPasses::ResolveModifiedShader(eventRenderPass));
						}
					}
				}
			}

			ImGui::EndCombo();
		}

		const ModifiedShader::ModifiedShaderPackageDisk* selectedModifiedShader = DatabaseRenderPasses::ResolveModifiedShader(*renderPass);

		if (renderPass->executionMode == RenderPass::ExecutionMode::Automatic)
			ApplyAutomaticExecutionMode(*renderPass, selectedModifiedShader);

		const bool mipChainPass = renderPass->type == RenderPass::RenderPassType::MipChain;
		const bool temporalHistoryPass = renderPass->type == RenderPass::RenderPassType::TemporalHistory;
		const RenderPass::LogicalResourceBindingDisk* mipRuntimeSource = RenderPass::FindMipChainRuntimeSource(*renderPass);
		const bool replacementPass = RenderPass::IsReplacementPass(renderPass->type);
		const bool directMipChainEvent = mipChainPass && !mipRuntimeSource &&
										 renderPass->event.type == RenderPass::EventType::ModifiedShader;

		if (directMipChainEvent || replacementPass)
			renderPass->timing = RenderPass::timingBefore;

		ImGui::BeginDisabled(directMipChainEvent || replacementPass);

		if (PropertyWidgets::BeginCombo("Timing", "##RenderPassTiming", renderPass->timing.c_str()))
		{
			const char* timingOptions[] = {RenderPass::timingBefore, RenderPass::timingAfter};

			for (const char* timingOption : timingOptions)
			{
				const bool selected = renderPass->timing == timingOption;

				if (ImGui::Selectable(timingOption, selected))
					renderPass->timing = timingOption;
			}

			ImGui::EndCombo();
		}

		ImGui::EndDisabled();

		const std::string resolvedRootTiming = DatabaseRenderPasses::ResolveRootTiming(*renderPass);

		if (mipChainPass && !mipRuntimeSource && resolvedRootTiming == RenderPass::timingAfter)
		{
			ImGui::TextWrapped("A MipChain event must resolve to a graph that executes before the Modified Shader draw.");
		}
		else if (!renderPass->event.id.empty() && !selectedModifiedShader)
		{
			ImGui::TextWrapped("The selected event chain does not currently resolve to an available Modified Shader.");
		}
		if (temporalHistoryPass)
		{
			ImGui::TextWrapped(
				"History Output: %s. Bind this Runtime resource from earlier passes with Temporal View set to Previous.",
				RenderPass::TemporalHistoryResourceId(*renderPass).c_str());
		}

		if (mipRuntimeSource)
		{
			ImGui::TextWrapped("Mip Source: %s", mipRuntimeSource->resourceId.c_str());
			ImGui::TextWrapped("Mip Output: %s", RenderPass::MipChainOutputResourceId(*renderPass).c_str());
		}
		else if (mipChainPass)
		{
			const std::vector<MipSourceBindingOption> sourceOptions = CollectMipSourceBindingOptions(selectedModifiedShader);
			const auto selectedSourceIt = std::find_if(sourceOptions.begin(), sourceOptions.end(), [&](const auto& option)
													   { return option.shaderRegister == renderPass->sourceTextureShaderRegister && option.registerSpace == renderPass->sourceTextureRegisterSpace; });

			std::string sourcePreview = "Manual binding (t" + std::to_string(renderPass->sourceTextureShaderRegister) + ", space" + std::to_string(renderPass->sourceTextureRegisterSpace) + ")";

			if (selectedSourceIt != sourceOptions.end())
				sourcePreview = selectedSourceIt->name + " (t" + std::to_string(selectedSourceIt->shaderRegister) + ", space" + std::to_string(selectedSourceIt->registerSpace) + ")";

			if (PropertyWidgets::BeginCombo("Source Texture", "##RenderPassMipSourceTexture", sourcePreview.c_str()))
			{
				for (size_t optionIndex = 0; optionIndex < sourceOptions.size(); ++optionIndex)
				{
					const MipSourceBindingOption& option = sourceOptions[optionIndex];
					const bool selected = option.shaderRegister == renderPass->sourceTextureShaderRegister && option.registerSpace == renderPass->sourceTextureRegisterSpace;
					const std::string optionLabel = option.name + " (t" +
													std::to_string(option.shaderRegister) + ", space" +
													std::to_string(option.registerSpace) + ")##MipSource_" +
													std::to_string(optionIndex);

					if (ImGui::Selectable(optionLabel.c_str(), selected))
					{
						renderPass->sourceTextureShaderRegister = option.shaderRegister;
						renderPass->sourceTextureRegisterSpace = option.registerSpace;
					}
				}

				ImGui::EndCombo();
			}

			if (sourceOptions.empty())
				ImGui::TextWrapped("No reflected Texture2D bindings are available for the selected Modified Shader.");

			else if (selectedSourceIt == sourceOptions.end())
			{
				const auto sameRegisterIt = std::find_if(sourceOptions.begin(), sourceOptions.end(), [&](const auto& option)
														 { return option.shaderRegister == renderPass->sourceTextureShaderRegister; });

				if (sameRegisterIt != sourceOptions.end())
				{
					ImGui::TextWrapped(
						"The configured register space does not match the reflected %s binding (t%u, space%u). Select it above and save the Render Pass.",
						sameRegisterIt->name.c_str(),
						sameRegisterIt->shaderRegister,
						sameRegisterIt->registerSpace);
				}
				else
				{
					ImGui::TextWrapped("The manual binding is not present in the selected Modified Shader's reflected Texture2D resources.");
				}
			}

			int shaderRegister = static_cast<int>(renderPass->sourceTextureShaderRegister);
			int registerSpace = static_cast<int>(renderPass->sourceTextureRegisterSpace);

			if (PropertyWidgets::DragInt("Source Texture Register (t)", "##RenderPassSourceTextureRegister", &shaderRegister, 1.0f, 0, 4095))
				renderPass->sourceTextureShaderRegister = static_cast<uint32_t>((std::max)(0, shaderRegister));

			if (PropertyWidgets::DragInt("Register Space", "##RenderPassSourceTextureRegisterSpace", &registerSpace, 1.0f, 0, 4095))
				renderPass->sourceTextureRegisterSpace = static_cast<uint32_t>((std::max)(0, registerSpace));
		}

		//keep resource editors below the execution, event, and timing properties.
		DrawRuntimeResources(*renderPass);
		DrawLogicalBindings(
			*renderPass,
			false,
			renderPass->inputs,
			gSelectedLogicalInputOwnerId,
			gSelectedLogicalInputIndex);
		DrawLogicalBindings(
			*renderPass,
			true,
			renderPass->outputs,
			gSelectedLogicalOutputOwnerId,
			gSelectedLogicalOutputIndex);

		const RenderPass::PassOperation resourceOperation = RenderPass::ResolvePassOperation(*renderPass);

		if (resourceOperation != RenderPass::PassOperation::Copy &&
			resourceOperation != RenderPass::PassOperation::TemporalHistory)
		{
			DrawRenderPassSamplers(*renderPass);
		}

		if (ImGui::TreeNodeEx(
				"Inherited Game Bindings##RenderPassInheritedGameBindings",
				ImGuiTreeNodeFlags_DefaultOpen | ImGuiTreeNodeFlags_SpanAvailWidth | ImGuiTreeNodeFlags_Framed))
		{
			if (selectedModifiedShader)
			{
				ImGui::TextWrapped("Source: %s", DatabaseModifiedShaders::DisplayName(*selectedModifiedShader).c_str());

				const InheritedBindingSummary inheritedSummary = SummarizeInheritedBindings(selectedModifiedShader);

				ImGui::Text(
					"Reflected: %llu shader resources, %llu constant buffers",
					static_cast<unsigned long long>(inheritedSummary.shaderResourceCount),
					static_cast<unsigned long long>(inheritedSummary.constantBufferCount));
			}
			else
			{
				ImGui::TextWrapped("Select an event that resolves to a Modified Shader to inherit its game bindings.");
			}

			PropertyWidgets::Checkbox("Shader Textures / Resources", "##RenderPassInheritShaderResources", &renderPass->inheritedGameBindings.shaderResources);

			PropertyWidgets::Checkbox("Constant Buffers / Root Constants", "##RenderPassInheritConstantBuffers", &renderPass->inheritedGameBindings.constantBuffers);
			ImGui::TextWrapped("Inherited bindings use the values active on the linked game draw or dispatch. Save the Render Pass after changing these options.");
			ImGui::TreePop();
		}

		const bool replacementPixelPass = renderPass->type == RenderPass::RenderPassType::ReplacementPixelShader;
		const bool replacementComputePass = renderPass->type == RenderPass::RenderPassType::ReplacementComputeShader;
		const bool computeShaderPass = RenderPass::ResolveExecutionMode(*renderPass) == RenderPass::ExecutionMode::Compute;
		const bool customComputePass = computeShaderPass && !replacementComputePass;
		const RenderPass::PassOperation resolvedOperation = RenderPass::ResolvePassOperation(*renderPass);
		const bool copyPass = resolvedOperation == RenderPass::PassOperation::Copy ||
							  resolvedOperation == RenderPass::PassOperation::TemporalHistory;

		if (!copyPass)
		{
			const char* shaderSectionLabel = "Fullscreen Fragment Shader";

			if (downsampleUpsamplePass)
				shaderSectionLabel = "Downsample / Upsample Shaders";
			else if (replacementComputePass)
				shaderSectionLabel = "Replacement Compute Shader";
			else if (computeShaderPass && mipChainPass)
				shaderSectionLabel = "Mip Chain Compute Shader";
			else if (computeShaderPass && resolvedOperation == RenderPass::PassOperation::Downsample)
				shaderSectionLabel = "Downsample Compute Shader";
			else if (computeShaderPass && resolvedOperation == RenderPass::PassOperation::UpsampleChain)
				shaderSectionLabel = "Upsample Chain Compute Shader";
			else if (computeShaderPass)
				shaderSectionLabel = "Compute Shader";
			else if (replacementPixelPass)
				shaderSectionLabel = "Replacement Pixel Shader";
			else if (mipChainPass)
				shaderSectionLabel = "Mip Chain Shader";
			else if (resolvedOperation == RenderPass::PassOperation::Downsample)
				shaderSectionLabel = "Downsample Shader";
			else if (resolvedOperation == RenderPass::PassOperation::UpsampleChain)
				shaderSectionLabel = "Upsample Chain Shader";

			ImGui::SeparatorText(shaderSectionLabel);

			const bool hasShaderTemplate = RenderPass::HasShaderTemplate(*renderPass);
			const bool hasCompiledShaders = RenderPass::HasCompiledShaders(*renderPass);
			const char* sourceStatus = "Not created";
			const char* compiledStatus = "Not loaded";

			if (hasShaderTemplate)
				sourceStatus = "Ready";

			if (hasCompiledShaders)
				compiledStatus = "Ready";

			ImGui::Text("Source: %s", sourceStatus);
			ImGui::Text("Compiled: %s", compiledStatus);

			bool canCreateShaderTemplate = false;

			if (selectedModifiedShader)
			{
				if (computeShaderPass)
					canCreateShaderTemplate = selectedModifiedShader->shaderType == ShaderTarget::ComputeShader;
				else
					canCreateShaderTemplate = selectedModifiedShader->shaderType == ShaderTarget::PixelShader;
			}

			if (!hasShaderTemplate)
			{
				ImGui::BeginDisabled(!canCreateShaderTemplate || renderPassCompileActive);

				//the pass type determines which shader the template will create.
				const char* createTemplateLabel = "Create Render Pass Fragment Shader Template";

				if (downsampleUpsamplePass)
					createTemplateLabel = "Create Downsample / Upsample Shader Templates";
				else if (replacementComputePass)
					createTemplateLabel = "Create Replacement Compute Shader Template";
				else if (computeShaderPass && mipChainPass)
					createTemplateLabel = "Create Mip Chain Compute Shader Template";
				else if (computeShaderPass && resolvedOperation == RenderPass::PassOperation::Downsample)
					createTemplateLabel = "Create Downsample Compute Shader Template";
				else if (computeShaderPass && resolvedOperation == RenderPass::PassOperation::UpsampleChain)
					createTemplateLabel = "Create Upsample Chain Compute Shader Template";
				else if (computeShaderPass)
					createTemplateLabel = "Create Render Pass Compute Shader Template";
				else if (replacementPixelPass)
					createTemplateLabel = "Create Replacement Pixel Shader Template";
				else if (mipChainPass)
					createTemplateLabel = "Create Mip Chain Shader Template";
				else if (resolvedOperation == RenderPass::PassOperation::Downsample)
					createTemplateLabel = "Create Downsample Shader Template";
				else if (resolvedOperation == RenderPass::PassOperation::UpsampleChain)
					createTemplateLabel = "Create Upsample Chain Shader Template";

				if (ImGui::Button(createTemplateLabel))
				{
					std::string error;

					if (DatabaseRenderPasses::CreateShaderTemplate(renderPass->id, error))
						WriteToRuntimeLogSuccess("Created Render Pass shader template and queued compilation: " + renderPass->name);
					else
						WriteToRuntimeLogError("Could not create Render Pass shader template: " + error);
				}

				ImGui::EndDisabled();
			}
			else
			{
				ImGui::BeginDisabled(renderPassCompileActive);

				if (ImGui::Button("Recompile Render Pass Shaders"))
				{
					std::string error;

					if (DatabaseRenderPasses::QueueRenderPassShaderCompile(renderPass->id, error))
						WriteToRuntimeLogSuccess("Queued Render Pass shader compilation: " + renderPass->name);
					else
						WriteToRuntimeLogError("Could not compile Render Pass shaders: " + error);
				}

				ImGui::EndDisabled();

				const char* openShaderLabel = "Open Render Pass Fragment Shader";

				if (computeShaderPass)
					openShaderLabel = "Open Render Pass Compute Shader";

				if (downsampleUpsamplePass)
					openShaderLabel = "Open Downsample Shader";

				if (ImGui::Button(openShaderLabel) &&
					!ShaderInjectorIO::OpenFile(renderPass->fragmentShaderSourcePath))
				{
					WriteToRuntimeLogError("Could not open Render Pass shader: " + renderPass->fragmentShaderSourcePath);
				}

				if (downsampleUpsamplePass && ImGui::Button("Open Upsample Shader") && !ShaderInjectorIO::OpenFile(renderPass->upsampleShaderSourcePath))
					WriteToRuntimeLogError("Could not open upsample shader: " + renderPass->upsampleShaderSourcePath);
			}

			//expose the vertex source independently, including when the other stage has not been created yet.
			if (!renderPass->vertexShaderSourcePath.empty() && ShaderInjectorIO::FileExists(renderPass->vertexShaderSourcePath))
			{
				if (ImGui::Button("Open Render Pass Vertex Shader") && !ShaderInjectorIO::OpenFile(renderPass->vertexShaderSourcePath))
					WriteToRuntimeLogError("Could not open Render Pass vertex shader: " + renderPass->vertexShaderSourcePath);
			}

			if (!canCreateShaderTemplate && !hasShaderTemplate)
			{
				const char* requirement = "Select an event that resolves to a pixel Modified Shader to create this template.";

				if (computeShaderPass)
					requirement = "Select an event that resolves to a compute Modified Shader to create this template.";

				ImGui::TextUnformatted(requirement);
			}
		}

		if (ImGui::Button("Save Render Pass##RenderPass"))
		{
			renderPass->name = StringHelper::TrimWhitespace(gRenderPassNameBuffer);

			if (renderPass->name.empty())
			{
				WriteToRuntimeLogError("Render Pass name cannot be empty.");
			}
			else if (DatabaseRenderPasses::SaveRenderPass(renderPass->id))
			{
				WriteToRuntimeLogSuccess("Saved Render Pass: " + renderPass->name);
			}
			else
			{
				WriteToRuntimeLogError("Failed to save Render Pass: " + renderPass->id);
			}
		}

		ImGui::SameLine();

		if (ImGui::Button("Delete Render Pass##RenderPass"))
		{
			gRenderPassPendingDeletionId = renderPass->id;
			ImGui::OpenPopup("Delete Render Pass?");
		}

		ImGui::SameLine();

		if (ImGui::Button("Open Render Pass Folder##SelectedRenderPass") && !ShaderInjectorIO::OpenDirectory(renderPass->packageDirectory))
		{
			WriteToRuntimeLogError("Could not open Render Pass package folder: " + renderPass->packageDirectory);
		}

		bool deletedRenderPass = false;

		if (ImGui::IsPopupOpen("Delete Render Pass?"))
		{
			const ImGuiViewport* viewport = ImGui::GetMainViewport();
			ImGui::SetNextWindowPos(viewport->WorkPos);
			ImGui::SetNextWindowSize(viewport->WorkSize);
		}

		if (ImGui::BeginPopupModal(
				"Delete Render Pass?",
				nullptr,
				ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoResize | ImGuiWindowFlags_NoCollapse))
		{
			RenderPass::RenderPassDisk* pendingRenderPass = DatabaseRenderPasses::FindRenderPassById(gRenderPassPendingDeletionId);
			std::string pendingName = gRenderPassPendingDeletionId;

			if (pendingRenderPass)
				pendingName = DisplayNameOrFallback(pendingRenderPass->name, pendingRenderPass->id);

			const ImVec2 available = ImGui::GetContentRegionAvail();
			const float promptWidth = (std::min)(520.0f, available.x);
			const float promptHeight = 150.0f;
			ImGui::SetCursorPosX(ImGui::GetCursorPosX() + (std::max)(0.0f, (available.x - promptWidth) * 0.5f));
			ImGui::SetCursorPosY(ImGui::GetCursorPosY() + (std::max)(0.0f, (available.y - promptHeight) * 0.5f));
			ImGui::BeginGroup();
			ImGui::PushTextWrapPos(ImGui::GetCursorPosX() + promptWidth);
			ImGui::Text("Delete '%s'?", pendingName.c_str());
			ImGui::Spacing();
			ImGui::TextWrapped("This permanently removes the Render Pass package folder and every file inside it. This action cannot be undone.");
			ImGui::PopTextWrapPos();
			ImGui::Spacing();

			ImGui::BeginDisabled(!pendingRenderPass);

			if (ImGui::Button("Delete Render Pass", ImVec2(170.0f, 0.0f)))
			{
				if (DatabaseRenderPasses::DeleteRenderPass(gRenderPassPendingDeletionId))
				{
					gSelectedRenderPassId.clear();
					gRenderPassNameBufferId.clear();
					gRenderPassPendingDeletionId.clear();
					WriteToRuntimeLogSuccess("Deleted Render Pass: " + pendingName);
					deletedRenderPass = true;
					ImGui::CloseCurrentPopup();
				}
				else
				{
					WriteToRuntimeLogError("Failed to delete Render Pass: " + pendingName);
				}
			}

			ImGui::EndDisabled();
			ImGui::SameLine();

			if (ImGui::Button("Cancel", ImVec2(120.0f, 0.0f)))
			{
				gRenderPassPendingDeletionId.clear();
				ImGui::CloseCurrentPopup();
			}

			ImGui::EndGroup();
			ImGui::EndPopup();
		}

		if (deletedRenderPass)
		{
			ImGui::Unindent(indentSpace);
			ImGui::Unindent(indentSpace);
			return;
		}

		if (ImGui::TreeNodeEx("Info##RenderPassInfo"))
		{
			const std::string resolvedModifiedShaderId = DatabaseRenderPasses::ResolveModifiedShaderId(*renderPass);

			PropertyWidgets::ReadOnlyText("ID", "##InfoID", renderPass->id);
			PropertyWidgets::ReadOnlyText("Type", "##InfoType", RenderPass::TypeName(renderPass->type));
			PropertyWidgets::ReadOnlyText("Package", "##InfoPackage", renderPass->packageDirectory);
			PropertyWidgets::ReadOnlyText("JSON", "##InfoJSON", renderPass->jsonPath);
			PropertyWidgets::ReadOnlyText("Event Type", "##InfoEventType", RenderPass::EventTypeName(renderPass->event.type));
			PropertyWidgets::ReadOnlyText("Event ID", "##InfoEventID", TextOrNone(renderPass->event.id));
			PropertyWidgets::ReadOnlyText("Resolved Modified Shader ID", "##InfoResolvedModifiedShaderID", TextOrNone(resolvedModifiedShaderId));
			PropertyWidgets::ReadOnlyText("Resolved Root Boundary", "##InfoResolvedRootBoundary", TextOrNone(resolvedRootTiming));
			PropertyWidgets::ReadOnlyText("Maximum Table Descriptors", "##InfoMaximumTableDescriptors", std::to_string(renderPass->maximumTrackedDescriptors));

			if (mipChainPass)
			{
				PropertyWidgets::ReadOnlyText("Mip Source", "##InfoMipSource", StringHelper::Format("t%u, space%u", renderPass->sourceTextureShaderRegister, renderPass->sourceTextureRegisterSpace));
			}

			PropertyWidgets::ReadOnlyText("Vertex Source", "##InfoVertexSource", TextOrNone(renderPass->vertexShaderSourcePath));
			PropertyWidgets::ReadOnlyText("Fragment Source", "##InfoFragmentSource", TextOrNone(renderPass->fragmentShaderSourcePath));
			PropertyWidgets::ReadOnlyText("Vertex Blob", "##InfoVertexBlob", TextOrNone(renderPass->vertexShaderCompiledBlobPath));
			PropertyWidgets::ReadOnlyText("Fragment Blob", "##InfoFragmentBlob", TextOrNone(renderPass->fragmentShaderCompiledBlobPath));

			if (selectedModifiedShader)
				PropertyWidgets::ReadOnlyText("Shader Type", "##InfoShaderType", StringHelper::ShaderTypeToString(selectedModifiedShader->shaderType));

			int linkedShaderTargetCount = 0;

			if (!resolvedModifiedShaderId.empty())
			{
				for (const ShaderTarget::ShaderTargetDisk& shaderTarget : HookD3D12::gLoadedShaderTargets)
				{
					if (shaderTarget.modifiedShaderId == resolvedModifiedShaderId)
						++linkedShaderTargetCount;
				}
			}

			PropertyWidgets::ReadOnlyText("Resolved Shader Targets", "##InfoResolvedShaderTargets", std::to_string(linkedShaderTargetCount));

			if (!resolvedModifiedShaderId.empty())
			{
				for (const ShaderTarget::ShaderTargetDisk& shaderTarget : HookD3D12::gLoadedShaderTargets)
				{
					if (shaderTarget.modifiedShaderId != resolvedModifiedShaderId)
						continue;

					ImGui::PushID(shaderTarget.jsonPath.c_str());
					PropertyWidgets::ReadOnlyText("Shader Target", "##InfoLinkedTarget", StringHelper::Format("%s [%s]", shaderTarget.name.c_str(), shaderTarget.originalShaderBytecodeHash.c_str()));
					ImGui::PopID();
				}
			}

			ImGui::TreePop();
		}

		if (ImGui::TreeNodeEx("Runtime Diagnostics##RenderPassDiagnostics"))
		{
			const RenderPass::RuntimeDiagnostics diagnostics = RenderPassRuntime::GetDiagnostics(renderPass->id);
			PropertyWidgets::ReadOnlyText("Triggers", "##DiagnosticsTriggers", std::to_string(diagnostics.triggerCount));
			PropertyWidgets::ReadOnlyText("Executions", "##DiagnosticsExecutions", std::to_string(diagnostics.executionCount));
			PropertyWidgets::ReadOnlyText("Execution Failures", "##DiagnosticsExecutionFailures", std::to_string(diagnostics.executionFailureCount));
			PropertyWidgets::ReadOnlyText("Blocked Inputs", "##DiagnosticsBlockedInputs", std::to_string(diagnostics.blockedInputCount));
			PropertyWidgets::ReadOnlyText("Last Event", "##DiagnosticsLastEvent", StringHelper::Format("%s:%s", TextOrNone(diagnostics.lastEventType), TextOrNone(diagnostics.lastEventId)));
			PropertyWidgets::ReadOnlyText("Last Event Timing", "##DiagnosticsLastEventTiming", TextOrNone(diagnostics.lastTiming));
			PropertyWidgets::ReadOnlyText("Last Command", "##DiagnosticsLastCommand", TextOrNone(diagnostics.lastOperation));
			PropertyWidgets::ReadOnlyText("Modified Shader", "##DiagnosticsModifiedShader", TextOrNone(diagnostics.lastModifiedShaderId));
			PropertyWidgets::ReadOnlyText("Last Target", "##DiagnosticsLastTarget", TextOrNone(diagnostics.lastShaderTargetName));
			PropertyWidgets::ReadOnlyText("Last Hash", "##DiagnosticsLastHash", TextOrNone(diagnostics.lastShaderTargetHash));

			if (!diagnostics.lastExecutionError.empty())
				PropertyWidgets::ReadOnlyText("Execution Error", "##DiagnosticsExecutionError", diagnostics.lastExecutionError);

			if (ImGui::Button("Clear##RenderPassDiagnostics"))
				RenderPassRuntime::ClearDiagnostics(renderPass->id);

			if (ImGui::BeginChild("ResourceBindings##RenderPassDiagnostics", ImVec2(0, 220), ImGuiChildFlags_Borders))
			{
				//no pass can read these, so the hooks skip them unless someone is debugging.
				if (!Globals::gDebugViewsEnabled.load(std::memory_order_relaxed))
					ImGui::TextWrapped("Buffers, constant buffers and samplers are recorded only while Debug Views is on.");

				if (diagnostics.resourceBindings.empty())
				{
					ImGui::TextUnformatted("No resource bindings captured.");
				}
				else
				{
					for (size_t bindingIndex = 0; bindingIndex < diagnostics.resourceBindings.size(); ++bindingIndex)
					{
						const RenderPass::ResourceBindingDiagnostic& binding = diagnostics.resourceBindings[bindingIndex];
						ImGui::PushID(static_cast<int>(bindingIndex));

						if (ImGui::TreeNodeEx("Binding", ImGuiTreeNodeFlags_SpanAvailWidth, "%s: %s", binding.pipeline.c_str(), binding.bindingType.c_str()))
						{
							if (binding.rootParameterIndex != UINT32_MAX)
								PropertyWidgets::ReadOnlyText("Root Parameter", "##BindingRootParameter", std::to_string(binding.rootParameterIndex));

							if (binding.gpuAddress)
								PropertyWidgets::ReadOnlyText("GPU Address", "##BindingGPUAddress", StringHelper::Format("0x%016llX", static_cast<unsigned long long>(binding.gpuAddress)));

							if (binding.gpuDescriptorHandle)
								PropertyWidgets::ReadOnlyText("GPU Descriptor", "##BindingGPUDescriptor", StringHelper::Format("0x%016llX", static_cast<unsigned long long>(binding.gpuDescriptorHandle)));

							if (binding.cpuDescriptorHandle)
								PropertyWidgets::ReadOnlyText("CPU Descriptor", "##BindingCPUDescriptor", StringHelper::Format("0x%016llX", static_cast<unsigned long long>(binding.cpuDescriptorHandle)));

							if (binding.descriptorHeapType != UINT32_MAX)
								PropertyWidgets::ReadOnlyText("Heap Type", "##BindingHeapType", std::to_string(binding.descriptorHeapType));

							if (binding.descriptorIndex != UINT32_MAX)
								PropertyWidgets::ReadOnlyText("Descriptor Index", "##BindingDescriptorIndex", std::to_string(binding.descriptorIndex));

							if (binding.descriptorCount)
								PropertyWidgets::ReadOnlyText("Descriptor Count", "##BindingDescriptorCount", std::to_string(binding.descriptorCount));

							if (binding.shaderRegister != UINT32_MAX)
							{
								uint32_t registerSpace = binding.registerSpace;

								if (registerSpace == UINT32_MAX)
									registerSpace = 0;

								PropertyWidgets::ReadOnlyText("Shader Register", "##BindingShaderRegister", StringHelper::Format("%u, Space: %u", binding.shaderRegister, registerSpace));
							}

							if (binding.resourcePointer)
								PropertyWidgets::ReadOnlyText("Resource", "##BindingResource", StringHelper::Format("0x%016llX", static_cast<unsigned long long>(binding.resourcePointer)));

							if (!binding.resourceName.empty())
								PropertyWidgets::ReadOnlyText("Resource Name", "##BindingResourceName", binding.resourceName);

							if (binding.resourceDimension != UINT32_MAX)
							{
								PropertyWidgets::ReadOnlyText("Dimension", "##BindingDimension", ResourceDimensionName(binding.resourceDimension));

								if (binding.resourceDimension == D3D12_RESOURCE_DIMENSION_BUFFER)
								{
									PropertyWidgets::ReadOnlyText("Buffer Offset", "##BindingBufferOffset", std::to_string(binding.bufferOffset));
									PropertyWidgets::ReadOnlyText("Buffer Size", "##BindingBufferSize", std::to_string(binding.bufferSize));
								}
								else
								{
									PropertyWidgets::ReadOnlyText("Extent", "##BindingExtent", StringHelper::Format("%llux%ux%u", static_cast<unsigned long long>(binding.resourceWidth), binding.resourceHeight, binding.resourceDepthOrArraySize));
									PropertyWidgets::ReadOnlyText("Mip Levels", "##BindingMipLevels", std::to_string(binding.resourceMipLevels));
									PropertyWidgets::ReadOnlyText("Sample Count", "##BindingSampleCount", std::to_string(binding.resourceSampleCount));
								}
								PropertyWidgets::ReadOnlyText("DXGI Format", "##BindingDXGIFormat", std::to_string(binding.resourceFormat));
							}

							if (binding.elementCount)
							{
								PropertyWidgets::ReadOnlyText("First Element", "##BindingFirstElement", std::to_string(binding.firstElement));
								PropertyWidgets::ReadOnlyText("Element Count", "##BindingElementCount", std::to_string(binding.elementCount));
								PropertyWidgets::ReadOnlyText("Structure Stride", "##BindingStructureStride", std::to_string(binding.structureByteStride));
							}

							if (!binding.rootConstants.empty())
							{
								std::string constantText;

								for (uint32_t value : binding.rootConstants)
								{
									if (!constantText.empty())
										constantText += " ";

									constantText += StringHelper::Format("0x%08X", value);
								}

								PropertyWidgets::ReadOnlyText("Values", "##BindingRootConstants", constantText);
								PropertyWidgets::ReadOnlyText("Destination Offset", "##BindingDestinationOffset", std::to_string(binding.destinationOffset));
							}

							ImGui::TreePop();
						}

						ImGui::PopID();
					}
				}
			}

			ImGui::EndChild();
			ImGui::TreePop();
		}

		ImGui::Unindent(indentSpace);
		ImGui::Spacing();
		ImGui::Unindent(indentSpace);
	}
} //namespace ShaderInjectorGUI

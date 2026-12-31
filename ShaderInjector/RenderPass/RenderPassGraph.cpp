#include "RenderPass/RenderPassGraph.h"
#include "Enum/RenderPassGraphVisitState.h"

#include <algorithm>
#include <functional>
#include <unordered_set>

namespace RenderPassGraph
{
	void AddDependency(CompiledNode& node, size_t dependencyIndex)
	{
		if (dependencyIndex == invalidNodeIndex || dependencyIndex == node.renderPassIndex)
			return;
		if (std::find(node.dependencies.begin(), node.dependencies.end(), dependencyIndex) == node.dependencies.end())
			node.dependencies.push_back(dependencyIndex);
	}

	bool HasImplementedBackend(
		const RenderPass::RenderPassDisk& renderPass,
		const CompiledNode& node)
	{
		switch (node.operation)
		{
		case RenderPass::PassOperation::Custom:
			return renderPass.type == RenderPass::RenderPassType::Custom &&
				   (node.executionMode == RenderPass::ExecutionMode::FullscreenPixel ||
					node.executionMode == RenderPass::ExecutionMode::Compute);
		case RenderPass::PassOperation::Downsample:
		case RenderPass::PassOperation::UpsampleChain:
			return renderPass.type == RenderPass::RenderPassType::Custom &&
				   (node.executionMode == RenderPass::ExecutionMode::FullscreenPixel ||
					node.executionMode == RenderPass::ExecutionMode::Compute);
		case RenderPass::PassOperation::DownsampleUpsample:
			return renderPass.type == RenderPass::RenderPassType::DownsampleUpsample &&
				   (node.executionMode == RenderPass::ExecutionMode::FullscreenPixel ||
					node.executionMode == RenderPass::ExecutionMode::Compute);
		case RenderPass::PassOperation::MipChain:
			return renderPass.type == RenderPass::RenderPassType::MipChain &&
				   (node.executionMode == RenderPass::ExecutionMode::FullscreenPixel ||
					node.executionMode == RenderPass::ExecutionMode::Compute);
		case RenderPass::PassOperation::ReplaceOriginal:
			return (renderPass.type == RenderPass::RenderPassType::ReplacementPixelShader &&
					node.executionMode == RenderPass::ExecutionMode::FullscreenPixel) ||
				   (renderPass.type == RenderPass::RenderPassType::ReplacementComputeShader &&
					node.executionMode == RenderPass::ExecutionMode::Compute);
		case RenderPass::PassOperation::Copy:
			return renderPass.type == RenderPass::RenderPassType::Custom;
		case RenderPass::PassOperation::TemporalHistory:
			return renderPass.type == RenderPass::RenderPassType::TemporalHistory;
		case RenderPass::PassOperation::Resolve:
		case RenderPass::PassOperation::Automatic:
		default:
			return false;
		}
	}

	std::vector<std::string> DisableUnreadPasses(std::vector<RenderPass::RenderPassDisk>& renderPasses)
	{
		auto canStop = [](const RenderPass::RenderPassDisk& renderPass)
		{
			//replacing a game shader or writing a game texture is a result in itself, so nothing has to read it.
			return renderPass.runOnlyWhenRead && !RenderPass::IsReplacementPass(renderPass.type) &&
				   std::none_of(renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
					   { return output.origin == ShaderResource::ResourceOrigin::Game; });
		};

		std::vector<std::string> unreadPassIds;
		if (std::none_of(renderPasses.begin(), renderPasses.end(), [&](const auto& renderPass)
				{ return renderPass.enabled && canStop(renderPass); }))
			return unreadPassIds;

		std::unordered_map<std::string, size_t> passIndices;
		std::unordered_map<std::string, std::vector<size_t>> producers;
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			const RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			passIndices.emplace(renderPass.id, renderPassIndex);
			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
				producers[definition.id].push_back(renderPassIndex);
			if (RenderPass::FindMipChainRuntimeSource(renderPass))
				producers[RenderPass::MipChainOutputResourceId(renderPass)].push_back(renderPassIndex);
		}

		std::vector<bool> needed(renderPasses.size(), false);
		std::vector<size_t> pending;
		auto require = [&](size_t renderPassIndex)
		{
			if (!renderPasses[renderPassIndex].enabled || needed[renderPassIndex])
				return;

			needed[renderPassIndex] = true;
			pending.push_back(renderPassIndex);
		};
		auto requireProducers = [&](const std::string& resourceId)
		{
			const auto producerIt = producers.find(resourceId);
			if (producerIt == producers.end())
				return;

			for (size_t producerIndex : producerIt->second)
				require(producerIndex);
		};

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			if (!canStop(renderPasses[renderPassIndex]))
				require(renderPassIndex);
		}

		while (!pending.empty())
		{
			const RenderPass::RenderPassDisk& renderPass = renderPasses[pending.back()];
			pending.pop_back();

			for (const RenderPass::LogicalResourceBindingDisk& input : renderPass.inputs)
			{
				if (input.origin == ShaderResource::ResourceOrigin::Runtime)
					requireProducers(input.resourceId);
			}

			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
			{
				if (!definition.reuseFromResourceId.empty())
					requireProducers(definition.reuseFromResourceId);
			}

			//a pass hangs in the frame from its event, so the pass it is anchored to has to stay even when nobody reads it.
			if (renderPass.event.type == RenderPass::EventType::RenderPass)
			{
				const auto parentIt = passIndices.find(renderPass.event.id);
				if (parentIt != passIndices.end())
					require(parentIt->second);
			}
		}

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			if (!renderPass.enabled || needed[renderPassIndex])
				continue;

			renderPass.enabled = false;
			unreadPassIds.push_back(renderPass.id);
		}

		return unreadPassIds;
	}

	std::vector<size_t> StableTopologicalSort(
		const std::vector<RenderPass::RenderPassDisk>& renderPasses,
		const std::vector<CompiledNode>& nodes,
		const std::vector<size_t>& candidates,
		std::vector<std::string>& diagnostics)
	{
		std::unordered_set<size_t> candidateSet(candidates.begin(), candidates.end());
		std::unordered_map<size_t, size_t> indegrees;
		std::unordered_map<size_t, std::vector<size_t>> dependents;
		for (size_t candidateIndex : candidates)
		{
			indegrees[candidateIndex] = 0;
			for (size_t dependencyIndex : nodes[candidateIndex].dependencies)
			{
				if (candidateSet.find(dependencyIndex) == candidateSet.end())
					continue;
				++indegrees[candidateIndex];
				dependents[dependencyIndex].push_back(candidateIndex);
			}
		}

		std::vector<size_t> order;
		order.reserve(candidates.size());
		std::unordered_set<size_t> appended;
		while (order.size() < candidates.size())
		{
			size_t selectedIndex = invalidNodeIndex;
			for (size_t candidateIndex : candidates)
			{
				if (appended.find(candidateIndex) == appended.end() && !indegrees[candidateIndex])
				{
					selectedIndex = candidateIndex;
					break;
				}
			}
			if (selectedIndex == invalidNodeIndex)
				break;

			appended.insert(selectedIndex);
			order.push_back(selectedIndex);
			for (size_t dependentIndex : dependents[selectedIndex])
			{
				if (indegrees[dependentIndex])
					--indegrees[dependentIndex];
			}
		}

		if (order.size() != candidates.size())
		{
			for (size_t candidateIndex : candidates)
			{
				if (appended.find(candidateIndex) == appended.end())
				{
					diagnostics.push_back(
						"Dependency cycle excludes render pass " + renderPasses[candidateIndex].name + ".");
				}
			}
		}
		return order;
	}

	Compilation Compile(const std::vector<RenderPass::RenderPassDisk>& renderPasses)
	{
		Compilation compilation{};
		compilation.nodes.resize(renderPasses.size());
		std::unordered_set<std::string> duplicateRenderPassIds;
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			CompiledNode& node = compilation.nodes[renderPassIndex];
			node.renderPassIndex = renderPassIndex;
			node.executionMode = RenderPass::ResolveExecutionMode(renderPasses[renderPassIndex]);
			node.operation = RenderPass::ResolvePassOperation(renderPasses[renderPassIndex]);
			const auto inserted = compilation.renderPassIndices.emplace(renderPasses[renderPassIndex].id, renderPassIndex);
			if (!inserted.second)
			{
				duplicateRenderPassIds.insert(renderPasses[renderPassIndex].id);
				compilation.diagnostics.push_back("Duplicate render-pass id: " + renderPasses[renderPassIndex].id + ".");
			}
		}

		std::vector<VisitState> visitStates(renderPasses.size(), VisitState::Unvisited);
		std::function<bool(size_t)> resolveNode = [&](size_t renderPassIndex)
		{
			CompiledNode& node = compilation.nodes[renderPassIndex];
			const RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			if (visitStates[renderPassIndex] == VisitState::Complete)
				return node.valid;
			if (visitStates[renderPassIndex] == VisitState::Visiting)
			{
				node.error = "Render-pass event dependency cycle.";
				compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
				return false;
			}

			visitStates[renderPassIndex] = VisitState::Visiting;
			if (!renderPass.enabled)
				node.error = "Render pass is disabled.";
			else if (renderPass.id.empty() || duplicateRenderPassIds.find(renderPass.id) != duplicateRenderPassIds.end())
				node.error = "Render pass has an empty or duplicate id.";
			else if (!HasImplementedBackend(renderPass, node))
				node.error = "The selected operation and execution mode do not have a compatible runtime backend.";
			else if (renderPass.event.id.empty())
				node.error = "Render pass has no event anchor.";
			else if (renderPass.event.type == RenderPass::EventType::ModifiedShader)
			{
				node.valid = true;
				node.modifiedShaderId = renderPass.event.id;
				node.rootBoundary = Boundary::After;
				if ((node.operation == RenderPass::PassOperation::MipChain && !RenderPass::FindMipChainRuntimeSource(renderPass)) || renderPass.timing != RenderPass::timingAfter)
					node.rootBoundary = Boundary::Before;
			}
			else
			{
				const auto parentIt = compilation.renderPassIndices.find(renderPass.event.id);
				if (parentIt == compilation.renderPassIndices.end() || parentIt->second == renderPassIndex)
					node.error = "Referenced render pass was not found or references itself.";
				else if (resolveNode(parentIt->second))
				{
					const CompiledNode& parent = compilation.nodes[parentIt->second];
					node.valid = true;
					node.parentRenderPassIndex = parentIt->second;
					node.modifiedShaderId = parent.modifiedShaderId;
					node.rootBoundary = parent.rootBoundary;
					if (renderPass.timing == RenderPass::timingBefore)
						AddDependency(compilation.nodes[parentIt->second], renderPassIndex);
					else
						AddDependency(node, parentIt->second);
				}
				else
					node.error = "Referenced render-pass event chain is invalid.";
			}

			if (node.valid && node.operation == RenderPass::PassOperation::MipChain &&
				!RenderPass::FindMipChainRuntimeSource(renderPass) &&
				node.rootBoundary == Boundary::After)
			{
				node.valid = false;
				node.error = "Mip-chain passes cannot execute after the anchor draw.";
			}
			visitStates[renderPassIndex] = VisitState::Complete;
			if (!node.valid && renderPass.enabled && !node.error.empty())
				compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
			return node.valid;
		};

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
			resolveNode(renderPassIndex);

		std::unordered_map<std::string, size_t> runtimeResourceOwners;
		std::unordered_map<std::string, const RenderPass::RuntimeResourceDefinitionDisk*> runtimeDefinitions;
		std::unordered_map<std::string, size_t> reuseSourceCounts;
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPasses[renderPassIndex].runtimeResources)
			{
				if (definition.id.empty())
					continue;
				const auto inserted = runtimeResourceOwners.emplace(definition.id, renderPassIndex);
				if (!inserted.second && inserted.first->second != renderPassIndex)
					compilation.diagnostics.push_back("Duplicate runtime-resource id: " + definition.id + ".");
				if (inserted.second)
					runtimeDefinitions.emplace(definition.id, &definition);
				if (!definition.reuseFromResourceId.empty())
					++reuseSourceCounts[definition.reuseFromResourceId];
			}
		}

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			CompiledNode& node = compilation.nodes[renderPassIndex];
			if (!node.valid)
				continue;
			const RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			if (const auto* mipSource = RenderPass::FindMipChainRuntimeSource(renderPass))
			{
				const size_t sourceCount = static_cast<size_t>(std::count_if(
					renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
					{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
							 input.access == RenderPass::ResourceAccess::ShaderResource; }));
				if (sourceCount != 1 || mipSource->resourceId.empty())
				{
					node.valid = false;
					node.error = "A runtime mip chain requires exactly one selected runtime texture input.";
					compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
					continue;
				}
			}
			const bool hasShaderInput = std::any_of(renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
													{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
															 input.access == RenderPass::ResourceAccess::ShaderResource &&
															 !input.resourceId.empty(); });
			const bool hasCopyInput = hasShaderInput || std::any_of(
															renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
															{ return input.access == RenderPass::ResourceAccess::CopySource &&
																	 ((input.origin == ShaderResource::ResourceOrigin::Runtime && !input.resourceId.empty()) ||
																	  input.origin == ShaderResource::ResourceOrigin::Game); });
			const bool hasRenderTargetOutput = std::any_of(renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
														   { return output.origin == ShaderResource::ResourceOrigin::Runtime &&
																	output.access == RenderPass::ResourceAccess::RenderTarget &&
																	!output.resourceId.empty(); });
			const bool hasUnorderedAccessOutput = std::any_of(
				renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
				{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
						 output.access == RenderPass::ResourceAccess::UnorderedAccess &&
						 !output.resourceId.empty(); });
			const bool hasCopyOutput = hasRenderTargetOutput || std::any_of(
																	renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
																	{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
																			 output.access == RenderPass::ResourceAccess::CopyDestination &&
																			 !output.resourceId.empty(); });
			const bool requiresShaderInput = node.operation == RenderPass::PassOperation::Downsample ||
											 node.operation == RenderPass::PassOperation::UpsampleChain ||
											 node.operation == RenderPass::PassOperation::DownsampleUpsample;
			const bool requiresCopyInput = node.operation == RenderPass::PassOperation::Copy ||
										   node.operation == RenderPass::PassOperation::TemporalHistory;
			bool hasShaderOutput = hasRenderTargetOutput;
			if (node.executionMode == RenderPass::ExecutionMode::Compute)
				hasShaderOutput = hasUnorderedAccessOutput;
			if (((requiresShaderInput && !hasShaderInput) ||
				 (requiresCopyInput && !hasCopyInput) ||
				 (requiresShaderInput && !hasShaderOutput) ||
				 (requiresCopyInput && !hasCopyOutput)))
			{
				node.valid = false;
				node.error = "The operation requires a texture input and runtime texture output.";
				compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
				continue;
			}
			if (node.operation == RenderPass::PassOperation::DownsampleUpsample)
			{
				const size_t shaderInputCount = static_cast<size_t>(std::count_if(
					renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
					{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
							input.access == RenderPass::ResourceAccess::ShaderResource && !input.resourceId.empty(); }));
				RenderPass::ResourceAccess outputAccess = RenderPass::ResourceAccess::RenderTarget;
				if (node.executionMode == RenderPass::ExecutionMode::Compute)
					outputAccess = RenderPass::ResourceAccess::UnorderedAccess;
				const size_t shaderOutputCount = static_cast<size_t>(std::count_if(
					renderPass.outputs.begin(), renderPass.outputs.end(), [&](const auto& output)
					{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
							output.access == outputAccess && !output.resourceId.empty(); }));
				const auto sourceBinding = std::find_if(renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
					{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
							input.access == RenderPass::ResourceAccess::ShaderResource && !input.resourceId.empty(); });
				const auto outputBinding = std::find_if(renderPass.outputs.begin(), renderPass.outputs.end(), [&](const auto& output)
					{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
							output.access == outputAccess && !output.resourceId.empty(); });
				const auto outputDefinition = std::find_if(renderPass.runtimeResources.begin(), renderPass.runtimeResources.end(), [&](const auto& definition)
					{ return outputBinding != renderPass.outputs.end() && definition.id == outputBinding->resourceId; });
				auto sourceDefinition = runtimeDefinitions.end();
				if (sourceBinding != renderPass.inputs.end())
					sourceDefinition = runtimeDefinitions.find(sourceBinding->resourceId);
				if (!RenderPass::IsValidDownsampleUpsampleFactor(renderPass.chainDownsampleFactor) ||
					shaderInputCount != 1 || shaderOutputCount != 1 ||
					sourceBinding == renderPass.inputs.end() || outputBinding == renderPass.outputs.end() ||
					sourceBinding->resourceId == outputBinding->resourceId ||
					sourceDefinition == runtimeDefinitions.end() ||
					sourceDefinition->second->texture.dimension != ShaderResource::TextureDimension::Texture2D ||
					sourceDefinition->second->texture.depth != 1 || sourceDefinition->second->texture.arraySize != 1 ||
					sourceDefinition->second->texture.sampleCount != 1 ||
					outputDefinition == renderPass.runtimeResources.end() ||
					outputDefinition->texture.dimension != ShaderResource::TextureDimension::Texture2D ||
					outputDefinition->texture.depth != 1 || outputDefinition->texture.arraySize != 1 ||
					outputDefinition->texture.sampleCount != 1)
				{
					node.valid = false;
					node.error = "Downsample/upsample chains require a valid factor, one distinct runtime input/output, and a non-array single-sample Texture2D output.";
					compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
					continue;
				}
			}
			const size_t runtimeRenderTargetCount = static_cast<size_t>(std::count_if(
				renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
				{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
						 output.access == RenderPass::ResourceAccess::RenderTarget; }));
			if (runtimeRenderTargetCount > 1)
			{
				node.valid = false;
				node.error = "The current fullscreen backend supports one runtime render target per pass.";
				compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
				continue;
			}
			for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
			{
				if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId.empty())
					continue;
				const auto ownerIt = runtimeResourceOwners.find(output.resourceId);
				if (ownerIt == runtimeResourceOwners.end() || ownerIt->second != renderPassIndex)
				{
					node.valid = false;
					node.error = "A runtime output must reference a texture owned by the producing pass.";
					compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
					break;
				}
			}
		}

		std::unordered_map<std::string, size_t> runtimeResourceProducers;
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			if (!compilation.nodes[renderPassIndex].valid)
				continue;
			if (RenderPass::FindMipChainRuntimeSource(renderPasses[renderPassIndex]))
			{
				const std::string outputId = RenderPass::MipChainOutputResourceId(renderPasses[renderPassIndex]);
				const auto inserted = runtimeResourceProducers.emplace(outputId, renderPassIndex);
				if (!inserted.second && inserted.first->second != renderPassIndex)
					compilation.diagnostics.push_back("Runtime resource has multiple producers: " + outputId + ".");
			}
			for (const RenderPass::LogicalResourceBindingDisk& output : renderPasses[renderPassIndex].outputs)
			{
				if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId.empty())
					continue;
				const auto inserted = runtimeResourceProducers.emplace(output.resourceId, renderPassIndex);
				if (!inserted.second && inserted.first->second != renderPassIndex)
					compilation.diagnostics.push_back("Runtime resource has multiple producers: " + output.resourceId + ".");
			}
		}

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			CompiledNode& node = compilation.nodes[renderPassIndex];
			if (!node.valid)
				continue;
			const RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
			{
				const std::string& sourceId = definition.reuseFromResourceId;
				if (sourceId.empty())
					continue;
				const auto sourceDefinition = runtimeDefinitions.find(sourceId);
				const auto sourceProducer = runtimeResourceProducers.find(sourceId);
				if (sourceId == definition.id || sourceDefinition == runtimeDefinitions.end() ||
					sourceProducer == runtimeResourceProducers.end() ||
					sourceProducer->second == renderPassIndex || reuseSourceCounts[sourceId] != 1 ||
					definition.texture.lifetime == ShaderResource::ResourceLifetime::History ||
					sourceDefinition->second->texture.lifetime == ShaderResource::ResourceLifetime::History)
				{
					node.valid = false;
					node.error = "Texture reuse requires one earlier, non-history runtime output: " + sourceId + ".";
					break;
				}
				const CompiledNode& producer = compilation.nodes[sourceProducer->second];
				if (!producer.valid || producer.modifiedShaderId != node.modifiedShaderId ||
					producer.rootBoundary != node.rootBoundary)
				{
					node.valid = false;
					node.error = "Reused texture crosses incompatible execution anchors: " + sourceId + ".";
					break;
				}
				//A pass must not read the physical allocation it is about to overwrite.
				std::string ancestorId = sourceId;
				std::unordered_set<std::string> ancestors;
				while (!ancestorId.empty() && ancestors.insert(ancestorId).second)
				{
					if (std::any_of(renderPass.inputs.begin(), renderPass.inputs.end(), [&](const auto& input)
									{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
											 input.temporalView == ShaderResource::TemporalView::Current && input.resourceId == ancestorId; }))
					{
						node.valid = false;
						node.error = "A pass cannot read and overwrite the same runtime texture: " + ancestorId + ".";
						break;
					}
					const auto ancestor = runtimeDefinitions.find(ancestorId);
					if (ancestor == runtimeDefinitions.end())
						ancestorId.clear();
					else
						ancestorId = ancestor->second->reuseFromResourceId;
				}
				if (!node.valid)
					break;
				AddDependency(node, sourceProducer->second);
				//All readers of the old logical value must finish before this allocation is reused.
				for (size_t consumerIndex = 0; consumerIndex < renderPasses.size(); ++consumerIndex)
				{
					if (consumerIndex == renderPassIndex || !compilation.nodes[consumerIndex].valid)
						continue;
					const bool readsSource = std::any_of(renderPasses[consumerIndex].inputs.begin(),
														 renderPasses[consumerIndex].inputs.end(), [&](const auto& input)
														 { return input.origin == ShaderResource::ResourceOrigin::Runtime &&
																  input.temporalView == ShaderResource::TemporalView::Current && input.resourceId == sourceId; });
					if (readsSource)
						AddDependency(node, consumerIndex);
				}
			}
			if (!node.valid)
				compilation.diagnostics.push_back(node.error + " Pass=" + renderPass.name + ".");
		}

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			CompiledNode& node = compilation.nodes[renderPassIndex];
			if (!node.valid)
				continue;
			for (const RenderPass::LogicalResourceBindingDisk& input : renderPasses[renderPassIndex].inputs)
			{
				if (input.origin != ShaderResource::ResourceOrigin::Runtime || input.resourceId.empty())
					continue;
				const auto producerIt = runtimeResourceProducers.find(input.resourceId);
				if (producerIt == runtimeResourceProducers.end())
				{
					if (!input.optional)
					{
						node.valid = false;
						node.error = "Runtime resource has no producer: " + input.resourceId + ".";
						compilation.diagnostics.push_back(node.error +
														  " Consumer=" + renderPasses[renderPassIndex].name + ".");
					}
					continue;
				}

				const CompiledNode& producer = compilation.nodes[producerIt->second];
				const RenderPass::RenderPassDisk& producerPass = renderPasses[producerIt->second];
				if (RenderPass::FindMipChainRuntimeSource(producerPass) &&
					input.resourceId == RenderPass::MipChainOutputResourceId(producerPass) &&
					input.temporalView != ShaderResource::TemporalView::Current)
				{
					node.valid = false;
					node.error = "Generated mip outputs are only available in the current execution: " + input.resourceId + ".";
					compilation.diagnostics.push_back(node.error);
					continue;
				}
				if (input.temporalView == ShaderResource::TemporalView::Previous)
				{
					const auto historyDefinition = std::find_if(
						producerPass.runtimeResources.begin(),
						producerPass.runtimeResources.end(),
						[&](const RenderPass::RuntimeResourceDefinitionDisk& definition)
						{
							return definition.id == input.resourceId;
						});
					if (historyDefinition == producerPass.runtimeResources.end() ||
						historyDefinition->texture.lifetime != ShaderResource::ResourceLifetime::History)
					{
						node.valid = false;
						node.error = "Previous-frame input requires a History runtime texture: " +
									 input.resourceId + ".";
						compilation.diagnostics.push_back(node.error);
					}
					//Previous-frame data has no dependency on this frame's producer. This
					//deliberately permits consumers to execute before the history update.
					continue;
				}
				if (producerIt->second == renderPassIndex)
				{
					node.valid = false;
					node.error = "A pass cannot sample its current runtime output: " + input.resourceId + ".";
					compilation.diagnostics.push_back(node.error);
					continue;
				}
				if (producer.modifiedShaderId != node.modifiedShaderId || producer.rootBoundary != node.rootBoundary)
				{
					//cross-anchor consumers opt in to a frame-valid handoff; the caller places the producer at an earlier game event.
					//declared runtime outputs and generated mips are checked for a successful write in this frame before binding.
					const bool generatedMip = RenderPass::FindMipChainRuntimeSource(producerPass) &&
						input.resourceId == RenderPass::MipChainOutputResourceId(producerPass);
					const bool declaredOutput = std::any_of(producerPass.runtimeResources.begin(), producerPass.runtimeResources.end(), [&](const auto& definition)
					{
						return definition.id == input.resourceId;
					}) && std::any_of(producerPass.outputs.begin(), producerPass.outputs.end(), [&](const auto& output)
					{
						return output.origin == ShaderResource::ResourceOrigin::Runtime && output.temporalView == ShaderResource::TemporalView::Current && output.resourceId == input.resourceId;
					});

					if (!input.allowCrossAnchor || (!generatedMip && !declaredOutput))
					{
						node.valid = false;
						node.error = "Runtime resource crosses incompatible execution anchors: " + input.resourceId + ".";
						compilation.diagnostics.push_back(node.error);
					}
					continue;
				}
				AddDependency(node, producerIt->second);
			}
		}

		//Resource validation happens after event resolution. Propagate failures
		//through both kinds of dependency before building an executable order.
		bool invalidatedDependency = false;
		do
		{
			invalidatedDependency = false;
			for (CompiledNode& node : compilation.nodes)
			{
				if (!node.valid)
					continue;
				const bool invalidParent = node.parentRenderPassIndex != invalidNodeIndex &&
										   !compilation.nodes[node.parentRenderPassIndex].valid;
				const bool invalidInput = std::any_of(node.dependencies.begin(), node.dependencies.end(),
													  [&](size_t dependencyIndex)
													  { return !compilation.nodes[dependencyIndex].valid; });
				if (invalidParent || invalidInput)
				{
					node.valid = false;
					node.error = "A required render-pass dependency is invalid.";
					compilation.diagnostics.push_back(node.error + " Pass=" +
													  renderPasses[node.renderPassIndex].name + ".");
					invalidatedDependency = true;
				}
			}
		} while (invalidatedDependency);

		//Seed each plan with the legacy recursive order. The topological pass below
		//then preserves that stable order unless an explicit resource edge requires
		//a producer to move before its consumer.
		std::vector<uint8_t> appendedRenderPasses(renderPasses.size(), 0);
		std::function<void(size_t, std::vector<size_t>&)> appendRenderPassSubtree =
			[&](size_t renderPassIndex, std::vector<size_t>& executionOrder)
		{
			if (renderPassIndex >= renderPasses.size() || appendedRenderPasses[renderPassIndex] ||
				!compilation.nodes[renderPassIndex].valid)
			{
				return;
			}
			appendedRenderPasses[renderPassIndex] = 1;

			const auto appendChildren = [&](const char* timing)
			{
				for (size_t childIndex = 0; childIndex < renderPasses.size(); ++childIndex)
				{
					const RenderPass::RenderPassDisk& child = renderPasses[childIndex];
					if (compilation.nodes[childIndex].valid &&
						child.event.type == RenderPass::EventType::RenderPass &&
						child.event.id == renderPasses[renderPassIndex].id && child.timing == timing)
					{
						appendRenderPassSubtree(childIndex, executionOrder);
					}
				}
			};

			appendChildren(RenderPass::timingBefore);
			executionOrder.push_back(renderPassIndex);
			appendChildren(RenderPass::timingAfter);
		};

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			const CompiledNode& node = compilation.nodes[renderPassIndex];
			if (!node.valid || renderPasses[renderPassIndex].event.type != RenderPass::EventType::ModifiedShader)
				continue;
			ExecutionPlan& plan = compilation.executionPlans[node.modifiedShaderId];
			size_t boundaryIndex = 0;
			if (node.rootBoundary == Boundary::After)
				boundaryIndex = 1;
			appendRenderPassSubtree(renderPassIndex, plan.executionOrders[boundaryIndex]);
		}

		for (auto& planEntry : compilation.executionPlans)
		{
			for (size_t boundaryIndex = 0; boundaryIndex < 2; ++boundaryIndex)
			{
				std::vector<size_t>& candidates = planEntry.second.executionOrders[boundaryIndex];
				for (size_t replacementIndex : candidates)
				{
					if (compilation.nodes[replacementIndex].operation != RenderPass::PassOperation::ReplaceOriginal)
						continue;
					for (size_t candidateIndex : candidates)
					{
						if (compilation.nodes[candidateIndex].operation != RenderPass::PassOperation::ReplaceOriginal)
							AddDependency(compilation.nodes[replacementIndex], candidateIndex);
					}
				}

				candidates = StableTopologicalSort(renderPasses, compilation.nodes, candidates, compilation.diagnostics);
				for (size_t candidateIndex : candidates)
				{
					if (compilation.nodes[candidateIndex].operation == RenderPass::PassOperation::MipChain &&
						!RenderPass::FindMipChainRuntimeSource(renderPasses[candidateIndex]))
						planEntry.second.mipChainOrders[boundaryIndex].push_back(candidateIndex);
				}
				if (!candidates.empty())
				{
					uint32_t boundaryMask = 1;
					if (boundaryIndex)
						boundaryMask = 2;
					if (std::any_of(candidates.begin(), candidates.end(), [&](size_t candidateIndex)
									{ return compilation.nodes[candidateIndex].operation == RenderPass::PassOperation::Copy ||
											 renderPasses[candidateIndex].type == RenderPass::RenderPassType::Custom ||
											 compilation.nodes[candidateIndex].executionMode == RenderPass::ExecutionMode::FullscreenPixel; }))
					{
						planEntry.second.graphicsBoundaryMask |= boundaryMask;
					}
					if (std::any_of(candidates.begin(), candidates.end(), [&](size_t candidateIndex)
									{ return compilation.nodes[candidateIndex].operation == RenderPass::PassOperation::Copy ||
											 compilation.nodes[candidateIndex].executionMode == RenderPass::ExecutionMode::Compute; }))
					{
						planEntry.second.computeBoundaryMask |= boundaryMask;
					}
				}
			}
		}

		return compilation;
	}
} //namespace RenderPassGraph

#include "RenderPass/RenderPassRuntime.h"
#include "Enum/EnumStrings.h"
#include "Enum/RenderPassRuntimeRootBindingType.h"
#include "Enum/RenderPassRuntimeTrackingModeFlag.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <limits>
#include <memory>
#include <shared_mutex>
#include <mutex>
#include <unordered_map>
#include <unordered_set>
#include <utility>

#include <wrl/client.h>

#include "HookD3D12.h"
#include "DebugView/DebugTextureCapture.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "HookD3D12/HookD3D12RetiredPSOTracker.h"
#include "GUI/ShaderInjectorGUI.h"
#include "Globals.h"
#include "Performance/PerformanceMetrics.h"
#include "Performance/RenderPassGPUProfiler.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderPass/ActiveViewRegion.h"
#include "RenderPass/RenderPassExecutor.h"
#include "RenderPass/RenderPassGraph.h"
#include "RenderPass/DownsampleUpsampleStagePlan.h"
#include "RenderPass/RenderPassMipChain.h"
#include "RenderPass/MipChain/ConsumerMipLimit.h"
#include "RenderPass/RenderPassReplacement.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "RenderPass/Runtime/CommandListRenderState.h"
#include "RenderPass/Runtime/DescriptorHeapState.h"
#include "RenderPass/Runtime/ModifiedShaderExecutionPlan.h"
#include "RenderPass/Runtime/RenderPassConfigurationSnapshot.h"
#include "RenderPass/Runtime/RequiredGameInput.h"
#include "RenderPass/Runtime/ResolvedEventBinding.h"
#include "RenderPass/Runtime/RootBindingState.h"
#include "RenderPass/Runtime/RuntimeCounters.h"
#include "RenderPass/Runtime/ShaderTargetBinding.h"
#include "RenderPass/Runtime/ThreadGameTextureBindingLookup.h"
#include "ShaderResource/ShaderResourceCatalog.h"
#include "ShaderResource/Runtime/DescriptorHeapReserve.h"
#include "ShaderResource/Runtime/ShaderResourceRuntime.h"
#include "ShaderResource/Runtime/ScopedResourceBindingBatch.h"
#include "IO/ShaderInjectorIO.h"
#include "StringHelper.h"

namespace RenderPassRuntime
{
	std::mutex gPerformanceSnapshotMutex;
	PerformanceSnapshot gPerformanceSnapshot;
	using ShaderTargetBindingMap = std::unordered_map<ID3D12PipelineState*, ShaderTargetBinding>;
	const RenderPassConfigurationSnapshot gEmptyConfigurationSnapshot;
	const ShaderTargetBindingMap gEmptyShaderTargetBindingMap;
	std::atomic<const RenderPassConfigurationSnapshot*> gPublishedConfiguration = &gEmptyConfigurationSnapshot;
	std::atomic<const ShaderTargetBindingMap*> gPublishedShaderTargetBindings = &gEmptyShaderTargetBindingMap;
	std::atomic<bool> gHasEnabledRenderPasses = false;
	std::atomic<bool> gHasEnabledMipChainPasses = false;
	std::atomic<bool> gHasExecutableRenderPassBinding = false;
	std::atomic<bool> gHasExecutableMipChainBinding = false;
	std::atomic<bool> gHasShaderResourcePasses = false;
	std::atomic<bool> gHasInheritedGameBindings = false;
	std::atomic<bool> gHasCustomFullscreenPasses = false;
	std::atomic<bool> gHasGameTextureInputs = false;
	std::atomic<bool> gResourceTrackingRequired = false;
	std::atomic<uint32_t> gTrackingModeFlags = 0;
	std::atomic<uint32_t> gGraphicsExecutionBoundaryMask = 0;
	std::atomic<uint32_t> gComputeExecutionBoundaryMask = 0;
	//per-anchor full-resolution extents; created on publish, kept for the session because plans hold raw pointers.
	std::mutex gAnchorExtentMutex;
	std::unordered_map<std::string, std::unique_ptr<AnchorExtentRecord>> gAnchorExtents;
	std::atomic<uint64_t> gExecutionTrackingGeneration = 1;
	//Debug section texture preview: forces command-list tracking on and, for shader targets, an After
	//boundary on the selected target's draws. Zero whenever no preview is live.
	std::atomic<bool> gDebugCaptureTrackingRequired = false;
	std::atomic<uint32_t> gDebugCaptureGraphicsBoundaryMask = 0;
	//GPU telemetry: a Before boundary on shader targets with no render-pass graph so the profiler can time their
	//draws ("TargetDraw:<target>"). Present-thread AdvanceFrame publishes it for the profiler's timing frames only; it
	//is zero in every other frame and while telemetry is off, so those draws keep skipping the boundary entirely.
	std::atomic<uint32_t> gStandaloneTargetTimingBoundaryMask = 0;
	const std::vector<RenderPass::ResourceBindingDiagnostic> gNoTrackedOutputBindings;

	using ShaderPatchBindingMap = std::unordered_map<ID3D12PipelineState*, std::shared_ptr<const ShaderPatchBinding>>;
	const ShaderPatchBindingMap gEmptyShaderPatchBindingMap;
	std::atomic<const ShaderPatchBindingMap*> gPublishedShaderPatchBindings = &gEmptyShaderPatchBindingMap;
	std::atomic<bool> gHasShaderPatchBindings = false;
	std::atomic<bool> gShaderPatchTrackingRequired = false;
	std::atomic<uint32_t> gShaderPatchGraphicsBoundaryMask = 0;
	std::atomic<uint32_t> gShaderPatchComputeBoundaryMask = 0;
	//texture patches replay every root argument, so they bind only on recordings tracked from their Reset.
	//the epoch advances when the tracking hooks install and whenever tracking turns back on.
	std::atomic<bool> gCommandListTrackingHooksInstalled = false;
	std::atomic<uint64_t> gTrackingEpoch = 1;

	std::mutex gConfigurationPublishMutex;

	//every publish used to keep its snapshot for the whole session, and a configuration snapshot is a deep copy of
	//every pass including all compiled shader blobs and variants, so each Apply/recompile added megabytes. Hooks
	//only read the published pointers for the duration of one call (nothing stores a snapshot pointer), so a
	//snapshot retired this long ago is unreachable.
	constexpr ULONGLONG retiredSnapshotGraceMilliseconds = 10000;

	template <typename Snapshot>
	struct OwnedSnapshot
	{
		std::unique_ptr<Snapshot> snapshot;
		//0 while it is the published snapshot.
		ULONGLONG retiredTick = 0;
		bool trimmed = false;
	};

	template <typename Snapshot>
	void PushOwnedSnapshotLocked(std::vector<OwnedSnapshot<Snapshot>>& owned, std::unique_ptr<Snapshot> snapshot)
	{
		if (!owned.empty() && !owned.back().retiredTick)
			owned.back().retiredTick = GetTickCount64();

		owned.push_back({std::move(snapshot), 0, false});
	}

	std::vector<OwnedSnapshot<RenderPassConfigurationSnapshot>> gOwnedConfigurationSnapshots;
	std::vector<OwnedSnapshot<const ShaderTargetBindingMap>> gOwnedShaderTargetBindingSnapshots;
	std::vector<OwnedSnapshot<const ShaderPatchBindingMap>> gOwnedShaderPatchBindingSnapshots;
	ULONGLONG gLastRetiredSnapshotSweepTick = 0;
	//Present-hook only: note frame generation in the log once per session.
	bool gLoggedPacingThreadPresent = false;
	ShaderTargetBindingMap gPendingShaderTargetBindings;
	ShaderPatchBindingMap gPendingShaderPatchBindings;

	std::mutex gCommandListRegistryMutex;
	std::unordered_map<ID3D12GraphicsCommandList*, std::unique_ptr<CommandListRenderState>> gCommandListStates;
	thread_local ID3D12GraphicsCommandList* gCachedCommandList = nullptr;
	thread_local CommandListRenderState* gCachedCommandListState = nullptr;
	thread_local RenderPassMipChain::GraphicsStateSnapshot gMipChainGraphicsState;
	thread_local RenderPassMipChain::GraphicsStateSnapshot gFullscreenGraphicsState;
	thread_local RenderPassMipChain::GraphicsStateSnapshot gShaderResourceState;
	thread_local RenderPassMipChain::GraphicsStateSnapshot gOppositeShaderResourceState;
	thread_local ID3D12GraphicsCommandList* gPendingMipRestoreCommandList = nullptr;
	thread_local bool gPendingMipRestore = false;
	thread_local std::array<ThreadGameTextureBindingLookup, 16> gGameTextureBindingLookups;
	thread_local size_t gNextGameTextureBindingLookup = 0;

	std::mutex gDiagnosticsMutex;
	std::unordered_map<std::string, RenderPass::RuntimeDiagnostics> gDiagnosticsByRenderPassId;
	std::unordered_set<std::string> gPendingResourceSnapshotIds;

	//turn on only the hook tracking needed by the currently published pass graph.
	void RefreshTrackingModeFlags()
	{
		//texture shader patches rebind every game root argument on an expanded root.
		const bool shaderPatchTrackingEnabled = gHasShaderPatchBindings.load(std::memory_order_relaxed);
		const bool debugCaptureTrackingEnabled = gDebugCaptureTrackingRequired.load(std::memory_order_relaxed);
		const bool trackingEnabled =
			(gHasEnabledRenderPasses.load(std::memory_order_relaxed) &&
			 gHasExecutableRenderPassBinding.load(std::memory_order_relaxed)) ||
			shaderPatchTrackingEnabled || debugCaptureTrackingEnabled;
		const bool resourceTrackingEnabled = trackingEnabled &&
											 gResourceTrackingRequired.load(std::memory_order_relaxed);
		const bool rootBindingTrackingEnabled = trackingEnabled &&
												(gHasInheritedGameBindings.load(std::memory_order_relaxed) ||
												 gHasExecutableMipChainBinding.load(std::memory_order_relaxed) ||
												 shaderPatchTrackingEnabled);
		const bool descriptorTableTrackingEnabled = trackingEnabled &&
													(gHasShaderResourcePasses.load(std::memory_order_relaxed) ||
													 gHasExecutableMipChainBinding.load(std::memory_order_relaxed) ||
													 rootBindingTrackingEnabled ||
													 resourceTrackingEnabled);
		//SRVs and their CPU staging copies may exist before pass discovery.
		//keep their metadata from load time, while command-list tracking waits for an executable target.
		const bool descriptorRegistryTrackingEnabled = resourceTrackingEnabled ||
													   gHasGameTextureInputs.load(std::memory_order_relaxed) ||
													   gHasEnabledMipChainPasses.load(std::memory_order_relaxed) ||
													   gHasShaderResourcePasses.load(std::memory_order_relaxed);
		const bool graphicsStateTrackingEnabled = trackingEnabled &&
												  (resourceTrackingEnabled ||
												   gHasExecutableMipChainBinding.load(std::memory_order_relaxed) ||
												   gHasCustomFullscreenPasses.load(std::memory_order_relaxed) ||
												   debugCaptureTrackingEnabled);

		uint32_t trackingModeFlags = 0;
		if (trackingEnabled)
			trackingModeFlags = TrackingEnabled;
		if (resourceTrackingEnabled)
			trackingModeFlags |= ResourceTrackingEnabled;
		if (descriptorTableTrackingEnabled)
			trackingModeFlags |= DescriptorTableTrackingEnabled;
		if (rootBindingTrackingEnabled)
			trackingModeFlags |= RootBindingTrackingEnabled;
		if (descriptorRegistryTrackingEnabled)
			trackingModeFlags |= DescriptorRegistryTrackingEnabled;
		if (graphicsStateTrackingEnabled)
			trackingModeFlags |= GraphicsStateTrackingEnabled;
		if ((trackingModeFlags & TrackingEnabled) && !(gTrackingModeFlags.load(std::memory_order_relaxed) & TrackingEnabled))
			gTrackingEpoch.fetch_add(1, std::memory_order_acq_rel);
		gTrackingModeFlags.store(trackingModeFlags, std::memory_order_release);
	}

	//resolve each pass event once so draw and dispatch hooks can use a compact binding.
	void BuildResolvedEventBindings(RenderPassConfigurationSnapshot& configuration)
	{
		configuration.compiledGraph = RenderPassGraph::Compile(configuration.renderPasses);
		configuration.renderPassIndices = configuration.compiledGraph.renderPassIndices;
		configuration.resolvedEvents.assign(configuration.renderPasses.size(), {});
		for (RenderPass::RenderPassDisk& renderPass : configuration.renderPasses)
		{
			renderPass.resolvedMipLevelLimit = 0;
			if (renderPass.consumerMipPadding < 0 ||
				!RenderPass::FindMipChainRuntimeSource(renderPass))
			{
				continue;
			}

			renderPass.resolvedMipLevelLimit = RenderPass::MipChain::ComputeConsumerMipLevelLimit(
				RenderPass::MipChainOutputResourceId(renderPass),
				renderPass.consumerMipPadding,
				configuration.renderPasses);
		}

		for (const RenderPassGraph::CompiledNode& node : configuration.compiledGraph.nodes)
		{
			if (!node.valid || node.renderPassIndex >= configuration.resolvedEvents.size())
				continue;
			ResolvedEventBinding& resolved = configuration.resolvedEvents[node.renderPassIndex];
			resolved.valid = true;
			resolved.modifiedShaderId = node.modifiedShaderId;
			resolved.rootBoundary = ExecutionBoundary::Before;
			if (node.rootBoundary == RenderPassGraph::Boundary::After)
				resolved.rootBoundary = ExecutionBoundary::After;
		}
	}

	const ResolvedEventBinding* FindResolvedEventBinding(
		const RenderPassConfigurationSnapshot& configuration,
		const RenderPass::RenderPassDisk& renderPass)
	{
		const auto renderPassIt = configuration.renderPassIndices.find(renderPass.id);
		if (renderPassIt == configuration.renderPassIndices.end() ||
			renderPassIt->second >= configuration.resolvedEvents.size())
		{
			return nullptr;
		}

		const ResolvedEventBinding& resolved = configuration.resolvedEvents[renderPassIt->second];
		if (resolved.valid)
			return &resolved;
		return nullptr;
	}

	bool HasLinkedShaderTargetBinding(
		const RenderPassConfigurationSnapshot& configuration,
		const ShaderTargetBindingMap& shaderTargetBindings)
	{
		for (const RenderPass::RenderPassDisk& renderPass : configuration.renderPasses)
		{
			const ResolvedEventBinding* resolvedEvent =
				FindResolvedEventBinding(configuration, renderPass);
			if (!resolvedEvent)
				continue;

			for (const auto& shaderTargetBinding : shaderTargetBindings)
			{
				if (shaderTargetBinding.second.modifiedShaderId == resolvedEvent->modifiedShaderId)
					return true;
			}
		}

		return false;
	}

	bool HasLinkedMipChainBinding(
		const RenderPassConfigurationSnapshot& configuration,
		const ShaderTargetBindingMap& shaderTargetBindings)
	{
		for (const RenderPass::RenderPassDisk& renderPass : configuration.renderPasses)
		{
			const ResolvedEventBinding* resolvedEvent =
				FindResolvedEventBinding(configuration, renderPass);
			if (!resolvedEvent || renderPass.type != RenderPass::RenderPassType::MipChain)
			{
				continue;
			}

			for (const auto& shaderTargetBinding : shaderTargetBindings)
			{
				if (shaderTargetBinding.second.type != ShaderTarget::ComputeShader &&
					shaderTargetBinding.second.modifiedShaderId == resolvedEvent->modifiedShaderId)
				{
					return true;
				}
			}
		}
		return false;
	}

	CommandListRenderState& GetCommandListState(ID3D12GraphicsCommandList* commandList)
	{
		if (commandList == gCachedCommandList && gCachedCommandListState)
			return *gCachedCommandListState;

		std::lock_guard<std::mutex> lock(gCommandListRegistryMutex);
		auto& state = gCommandListStates[commandList];
		if (!state)
			state = std::make_unique<CommandListRenderState>();

		gCachedCommandList = commandList;
		gCachedCommandListState = state.get();
		return *gCachedCommandListState;
	}

	std::vector<RootBindingState>& RootBindings(
		CommandListRenderState& state,
		bool computePipeline)
	{
		if (computePipeline)
			return state.computeRootBindings;
		return state.graphicsRootBindings;
	}

	const std::vector<RootBindingState>& RootBindings(
		const CommandListRenderState& state,
		bool computePipeline)
	{
		if (computePipeline)
			return state.computeRootBindings;
		return state.graphicsRootBindings;
	}

	RootBindingState& RootBindingAt(
		CommandListRenderState& state,
		bool computePipeline,
		UINT rootParameterIndex)
	{
		std::vector<RootBindingState>& bindings = RootBindings(state, computePipeline);
		if (bindings.size() <= rootParameterIndex)
			bindings.resize(static_cast<size_t>(rootParameterIndex) + 1);
		return bindings[rootParameterIndex];
	}

	void ResetRootBindings(std::vector<RootBindingState>& bindings, bool descriptorTablesOnly = false)
	{
		for (RootBindingState& binding : bindings)
		{
			if (descriptorTablesOnly && binding.type != RootBindingType::DescriptorTable)
				continue;
			binding.type = RootBindingType::None;
			binding.value = 0;
			binding.constants.clear();
		}
	}

	RenderPass::ResourceBindingDiagnostic BuildRootBindingDiagnostic(
		const RootBindingState& rootBinding,
		UINT rootParameterIndex,
		bool computePipeline)
	{
		RenderPass::ResourceBindingDiagnostic binding{};
		binding.pipeline = "Graphics";
		if (computePipeline)
			binding.pipeline = "Compute";
		binding.bindingType = RootBindingTypeName(rootBinding.type);
		binding.rootParameterIndex = rootParameterIndex;
		if (rootBinding.type == RootBindingType::DescriptorTable)
			binding.gpuDescriptorHandle = rootBinding.value;
		else if (rootBinding.type == RootBindingType::Constants)
			binding.rootConstants = rootBinding.constants;
		else
			binding.gpuAddress = rootBinding.value;
		return binding;
	}

	RenderPassMipChain::RootArgumentSnapshot BuildRootArgumentSnapshot(
		const RootBindingState& rootBinding,
		UINT rootParameterIndex)
	{
		RenderPassMipChain::RootArgumentSnapshot binding{};
		binding.rootParameterIndex = rootParameterIndex;
		binding.value = rootBinding.value;
		switch (rootBinding.type)
		{
		case RootBindingType::DescriptorTable:
			binding.type = RenderPassMipChain::RootArgumentType::DescriptorTable;
			break;
		case RootBindingType::ConstantBufferView:
			binding.type = RenderPassMipChain::RootArgumentType::ConstantBufferView;
			break;
		case RootBindingType::ShaderResourceView:
			binding.type = RenderPassMipChain::RootArgumentType::ShaderResourceView;
			break;
		case RootBindingType::UnorderedAccessView:
			binding.type = RenderPassMipChain::RootArgumentType::UnorderedAccessView;
			break;
		case RootBindingType::Constants:
			binding.type = RenderPassMipChain::RootArgumentType::Constants;
			binding.constants = rootBinding.constants;
			break;
		default:
			break;
		}
		return binding;
	}

	const char* PipelineName(bool computePipeline)
	{
		if (computePipeline)
			return "Compute";
		return "Graphics";
	}

	void EnsureDescriptorIncrementSizes(
		ID3D12GraphicsCommandList* commandList,
		CommandListRenderState& state)
	{
		if (state.descriptorIncrementSizesInitialized)
			return;

		ID3D12Device* device = nullptr;
		if (SUCCEEDED(commandList->GetDevice(IID_PPV_ARGS(&device))) && device)
		{
			for (UINT heapType = 0; heapType < D3D12_DESCRIPTOR_HEAP_TYPE_NUM_TYPES; ++heapType)
			{
				state.descriptorIncrementSizes[heapType] = device->GetDescriptorHandleIncrementSize(
					static_cast<D3D12_DESCRIPTOR_HEAP_TYPE>(heapType));
			}
			device->Release();
			state.descriptorIncrementSizesInitialized = true;
		}
	}

	bool ResolvedModifiedShaderMatches(
		const RenderPassConfigurationSnapshot& configuration,
		const RenderPass::RenderPassDisk& renderPass,
		const ShaderTargetBinding& shaderTarget)
	{
		const ResolvedEventBinding* resolvedEvent =
			FindResolvedEventBinding(configuration, renderPass);
		return resolvedEvent && resolvedEvent->modifiedShaderId == shaderTarget.modifiedShaderId;
	}

	bool HasLinkedShaderTargetBinding(
		const RenderPassConfigurationSnapshot& configuration,
		const RenderPass::RenderPassDisk& renderPass,
		const ShaderTargetBindingMap& shaderTargetBindings)
	{
		for (const auto& shaderTargetBinding : shaderTargetBindings)
		{
			if (ResolvedModifiedShaderMatches(configuration, renderPass, shaderTargetBinding.second))
				return true;
		}
		return false;
	}

	//collect resource metadata before publishing the graph so hooks see one consistent snapshot.
	void RefreshPendingResourceSnapshots(
		const RenderPassConfigurationSnapshot& configuration,
		const ShaderTargetBindingMap& shaderTargetBindings)
	{
		std::lock_guard<std::mutex> diagnosticsLock(gDiagnosticsMutex);
		gPendingResourceSnapshotIds.clear();
		for (const RenderPass::RenderPassDisk& renderPass : configuration.renderPasses)
		{
			const ResolvedEventBinding* resolvedEvent =
				FindResolvedEventBinding(configuration, renderPass);
			if (!renderPass.enabled || !renderPass.trackResourceBindings ||
				!resolvedEvent ||
				!HasLinkedShaderTargetBinding(configuration, renderPass, shaderTargetBindings))
			{
				continue;
			}

			const auto diagnosticsIt = gDiagnosticsByRenderPassId.find(renderPass.id);
			const bool currentSnapshotAvailable = diagnosticsIt != gDiagnosticsByRenderPassId.end() &&
												  diagnosticsIt->second.resourceSnapshotCaptured &&
												  diagnosticsIt->second.lastModifiedShaderId == resolvedEvent->modifiedShaderId;
			if (!currentSnapshotAvailable)
				gPendingResourceSnapshotIds.insert(renderPass.id);
		}

		gResourceTrackingRequired.store(!gPendingResourceSnapshotIds.empty(), std::memory_order_release);
		RefreshTrackingModeFlags();
	}

	//derive the tracking masks from the graph's executable boundaries and resource needs.
	void RefreshExecutionTrackingFlags(
		const RenderPassConfigurationSnapshot& configuration,
		const ShaderTargetBindingMap& shaderTargetBindings)
	{
		uint32_t graphicsBoundaryMask = 0;
		uint32_t computeBoundaryMask = 0;
		for (const auto& shaderTargetBinding : shaderTargetBindings)
		{
			const auto executionPlanIt =
				configuration.executionPlans.find(shaderTargetBinding.second.modifiedShaderId);
			if (executionPlanIt == configuration.executionPlans.end())
				continue;

			if (shaderTargetBinding.second.type == ShaderTarget::ComputeShader)
				computeBoundaryMask |= executionPlanIt->second.computeBoundaryMask;
			else
				graphicsBoundaryMask |= executionPlanIt->second.graphicsBoundaryMask;
		}

		gGraphicsExecutionBoundaryMask.store(graphicsBoundaryMask, std::memory_order_release);
		gComputeExecutionBoundaryMask.store(computeBoundaryMask, std::memory_order_release);
		gExecutionTrackingGeneration.fetch_add(1, std::memory_order_acq_rel);
	}

	void RefreshCommandListExecutionBoundaries(CommandListRenderState& state)
	{
		state.graphicsExecutionBoundaryMask = 0;
		state.computeExecutionBoundaryMask = 0;
		state.executionTrackingGeneration =
			gExecutionTrackingGeneration.load(std::memory_order_relaxed);
		if (!state.pipelineState)
			return;

		const ShaderTargetBindingMap* shaderTargetBindings =
			gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		const auto shaderTargetIt = shaderTargetBindings->find(state.pipelineState);
		if (shaderTargetIt == shaderTargetBindings->end())
		{
			const ShaderPatchBindingMap* shaderPatchBindings =
				gPublishedShaderPatchBindings.load(std::memory_order_acquire);
			const auto shaderPatchIt = shaderPatchBindings->find(state.pipelineState);
			if (shaderPatchIt == shaderPatchBindings->end())
				return;

			//texture patches bind before the draw or dispatch only (bit 0, the Before boundary).
			if (shaderPatchIt->second->computePipeline)
				state.computeExecutionBoundaryMask = 1u;
			else
				state.graphicsExecutionBoundaryMask = 1u;
			return;
		}

		//the Debug section copies the selected target's render targets after each of its draws.
		if (gDebugCaptureGraphicsBoundaryMask.load(std::memory_order_relaxed) &&
			DebugTextureCapture::WantsShaderTarget(shaderTargetIt->second))
		{
			state.graphicsExecutionBoundaryMask = gDebugCaptureGraphicsBoundaryMask.load(std::memory_order_relaxed);
		}

		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		const auto executionPlanIt =
			configuration->executionPlans.find(shaderTargetIt->second.modifiedShaderId);
		if (executionPlanIt == configuration->executionPlans.end())
		{
			const uint32_t timingMask = gStandaloneTargetTimingBoundaryMask.load(std::memory_order_relaxed);
			if (shaderTargetIt->second.type == ShaderTarget::ComputeShader)
				state.computeExecutionBoundaryMask |= timingMask;
			else
				state.graphicsExecutionBoundaryMask |= timingMask;
			return;
		}

		if (shaderTargetIt->second.type == ShaderTarget::ComputeShader)
			state.computeExecutionBoundaryMask = executionPlanIt->second.computeBoundaryMask;
		else
			state.graphicsExecutionBoundaryMask |= executionPlanIt->second.graphicsBoundaryMask;
	}

	const DescriptorHeapState* ResolveDescriptorTableLocation(
		const CommandListRenderState& state,
		RenderPass::ResourceBindingDiagnostic& binding)
	{
		for (const DescriptorHeapState& heap : state.descriptorHeaps)
		{
			if (!heap.gpuStart.ptr || !heap.descriptorIncrementSize || !heap.descriptorCount)
				continue;

			const uint64_t heapStart = heap.gpuStart.ptr;
			const uint64_t heapSize = static_cast<uint64_t>(heap.descriptorIncrementSize) * heap.descriptorCount;
			if (binding.gpuDescriptorHandle < heapStart || binding.gpuDescriptorHandle >= heapStart + heapSize)
				continue;

			const uint64_t byteOffset = binding.gpuDescriptorHandle - heapStart;
			binding.descriptorHeapType = static_cast<uint32_t>(heap.type);
			binding.descriptorIndex = static_cast<uint32_t>(byteOffset / heap.descriptorIncrementSize);
			binding.cpuDescriptorHandle = heap.cpuStart.ptr + byteOffset;
			return &heap;
		}

		return nullptr;
	}

	const std::vector<RenderPassResourceRegistry::DescriptorBindingLocation>*
	FindGameTextureBindingLocations(
		const RenderPass::RenderPassDisk& renderPass,
		const RenderPass::LogicalResourceBindingDisk& binding,
		ID3D12RootSignature* rootSignature,
		bool computePipeline)
	{
		for (const ThreadGameTextureBindingLookup& lookup : gGameTextureBindingLookups)
		{
			if (lookup.renderPass == &renderPass && lookup.rootSignature == rootSignature &&
				lookup.viewType == binding.gameResourceViewType &&
				lookup.shaderRegister == binding.shaderRegister &&
				lookup.registerSpace == binding.registerSpace)
			{
				if (lookup.locations.empty())
					return nullptr;
				return &lookup.locations;
			}
		}

		ThreadGameTextureBindingLookup lookup{};
		lookup.renderPass = &renderPass;
		lookup.rootSignature = rootSignature;
		lookup.viewType = binding.gameResourceViewType;
		lookup.shaderRegister = binding.shaderRegister;
		lookup.registerSpace = binding.registerSpace;
		D3D12_DESCRIPTOR_RANGE_TYPE rangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
		if (binding.gameResourceViewType == RenderPass::GameResourceViewType::UnorderedAccess)
			rangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
		D3D12_SHADER_VISIBILITY shaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
		if (computePipeline)
			shaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
		RenderPassResourceRegistry::GetDescriptorBindingCandidates(
			rootSignature,
			rangeType,
			binding.shaderRegister,
			binding.registerSpace,
			renderPass.maximumTrackedDescriptors,
			shaderVisibility,
			lookup.locations);

		if (lookup.locations.empty())
			return nullptr;
		ThreadGameTextureBindingLookup& destination = gGameTextureBindingLookups[gNextGameTextureBindingLookup];
		destination = std::move(lookup);
		gNextGameTextureBindingLookup =
			(gNextGameTextureBindingLookup + 1) % gGameTextureBindingLookups.size();
		return &destination.locations;
	}

	//walk the captured descriptor state to find the game texture requested by a pass.
	bool ResolveGameTexture(
		const RenderPass::RenderPassDisk& renderPass,
		const RenderPass::LogicalResourceBindingDisk& binding,
		const CommandListRenderState& state,
		bool computePipeline,
		RenderPassTexturePool::TextureView& outTexture,
		std::string& outError)
	{
		outTexture = {};
		ID3D12RootSignature* rootSignature = state.graphicsRootSignature;
		if (computePipeline)
			rootSignature = state.computeRootSignature;
		if (!rootSignature)
		{
			outError = "The game texture's root signature is not currently bound.";
			return false;
		}

		const auto* locations = FindGameTextureBindingLocations(
			renderPass,
			binding,
			rootSignature,
			computePipeline);
		char registerPrefix = 't';
		if (binding.gameResourceViewType == RenderPass::GameResourceViewType::UnorderedAccess)
			registerPrefix = 'u';
		if (!locations)
		{
			outError = StringHelper::Format(
				"The target root signature does not expose %c%u, space%u.",
				registerPrefix,
				binding.shaderRegister,
				binding.registerSpace);
			return false;
		}

		const std::vector<RootBindingState>& rootBindings = RootBindings(state, computePipeline);
		const char* expectedBindingType = "SRV";
		if (binding.gameResourceViewType == RenderPass::GameResourceViewType::UnorderedAccess)
			expectedBindingType = "UAV";
		for (const RenderPassResourceRegistry::DescriptorBindingLocation& location : *locations)
		{
			if (location.rootParameterIndex >= rootBindings.size())
				continue;
			const RootBindingState& rootBinding = rootBindings[location.rootParameterIndex];
			if (rootBinding.type != RootBindingType::DescriptorTable || !rootBinding.value)
				continue;

			for (const DescriptorHeapState& heap : state.descriptorHeaps)
			{
				if (heap.type != location.heapType || !heap.gpuStart.ptr ||
					!heap.cpuStart.ptr || !heap.descriptorIncrementSize || !heap.descriptorCount)
				{
					continue;
				}
				const uint64_t heapByteSize = static_cast<uint64_t>(heap.descriptorIncrementSize) *
											  heap.descriptorCount;
				if (rootBinding.value < heap.gpuStart.ptr ||
					rootBinding.value >= heap.gpuStart.ptr + heapByteSize)
				{
					continue;
				}

				const uint64_t descriptorByteOffset = rootBinding.value - heap.gpuStart.ptr +
													  static_cast<uint64_t>(location.tableOffset) * heap.descriptorIncrementSize;
				if (descriptorByteOffset >= heapByteSize)
					continue;
				RenderPass::ResourceBindingDiagnostic metadata{};
				if (!RenderPassResourceRegistry::ResolveDescriptor(
						{heap.cpuStart.ptr + static_cast<SIZE_T>(descriptorByteOffset)},
						metadata) ||
					metadata.bindingType != expectedBindingType ||
					!metadata.resourcePointer)
				{
					continue;
				}

				ID3D12Resource* resource = reinterpret_cast<ID3D12Resource*>(metadata.resourcePointer);
				const D3D12_RESOURCE_DESC description = resource->GetDesc();
				if (description.Dimension != D3D12_RESOURCE_DIMENSION_TEXTURE2D &&
					description.Dimension != D3D12_RESOURCE_DIMENSION_TEXTURE3D)
				{
					outError = "The selected game binding is not a Texture2D or Texture3D resource.";
					return false;
				}

				outTexture.resource = resource;
				//translate the D3D12 shape into the texture view used by the pass runtime.
				outTexture.description.dimension = ShaderResource::TextureDimension::Texture2D;
				if (description.DepthOrArraySize > 1)
					outTexture.description.dimension = ShaderResource::TextureDimension::Texture2DArray;
				if (description.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE3D)
					outTexture.description.dimension = ShaderResource::TextureDimension::Texture3D;
				outTexture.description.format = description.Format;
				outTexture.description.shaderViewFormat = description.Format;
				if (metadata.resourceFormat)
					outTexture.description.shaderViewFormat = static_cast<DXGI_FORMAT>(metadata.resourceFormat);
				outTexture.description.width = static_cast<uint32_t>((std::min)(
					description.Width,
					static_cast<UINT64>((std::numeric_limits<uint32_t>::max)())));
				outTexture.description.height = description.Height;
				outTexture.description.depth = 1;
				outTexture.description.arraySize = description.DepthOrArraySize;
				if (description.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE3D)
				{
					outTexture.description.depth = description.DepthOrArraySize;
					outTexture.description.arraySize = 1;
				}
				outTexture.description.mipLevels = description.MipLevels;
				outTexture.description.sampleCount = description.SampleDesc.Count;
				outTexture.description.flags = description.Flags;
				outTexture.initialState = D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE;
				if (computePipeline)
					outTexture.initialState = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;
				if (binding.gameResourceViewType == RenderPass::GameResourceViewType::UnorderedAccess)
					outTexture.initialState = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;
				return true;
			}
		}

		outError = StringHelper::Format(
			"No live %s texture metadata is available for %c%u, space%u (rootSignature=%p rootBindings=%llu descriptorHeaps=%llu).",
			expectedBindingType,
			registerPrefix,
			binding.shaderRegister,
			binding.registerSpace,
			rootSignature,
			static_cast<unsigned long long>(rootBindings.size()),
			static_cast<unsigned long long>(state.descriptorHeaps.size()));
		return false;
	}

	//skip a pass group when the current shader invocation has not exposed all required inputs.
	bool RequiredGameInputsAreAvailable(
		const std::vector<RequiredGameInput>& requiredInputs,
		const CommandListRenderState& state,
		bool computePipeline,
		const RequiredGameInput*& unavailableInput,
		std::string& outError)
	{
		//a modified shader can back several PSOs with different root tables.
		//run the graph only when this invocation exposes every required game texture.
		//this avoids allocating outputs for a dependent chain that would fail every frame.
		for (const RequiredGameInput& requirement : requiredInputs)
		{
			if (!requirement.renderPass || !requirement.input)
				continue;

			RenderPassTexturePool::TextureView texture;
			if (!ResolveGameTexture(
					*requirement.renderPass,
					*requirement.input,
					state,
					computePipeline,
					texture,
					outError))
			{
				unavailableInput = &requirement;
				return false;
			}
		}

		return true;
	}

	RenderPassTexturePool::ReferenceExtent BuildTextureReference(
		const RenderPassTexturePool::TextureView& texture)
	{
		RenderPassTexturePool::ReferenceExtent reference{};
		reference.dimension = texture.description.dimension;
		reference.width = texture.description.width;
		reference.height = texture.description.height;
		reference.depth = texture.description.depth;
		reference.arraySize = texture.description.arraySize;
		reference.mipLevels = texture.description.mipLevels;
		reference.sampleCount = texture.description.sampleCount;
		reference.fallbackFormat = texture.description.format;
		reference.fallbackShaderViewFormat = texture.description.shaderViewFormat;
		return reference;
	}

	std::vector<RenderPass::ResourceBindingDiagnostic> BuildResourceSnapshot(
		const CommandListRenderState& state,
		bool computePipeline,
		uint32_t maximumTrackedDescriptors)
	{
		std::vector<RenderPass::ResourceBindingDiagnostic> bindings;
		const std::vector<RootBindingState>& rootBindings = RootBindings(state, computePipeline);
		bindings.reserve(state.descriptorHeaps.size() + rootBindings.size());

		for (const DescriptorHeapState& heap : state.descriptorHeaps)
		{
			RenderPass::ResourceBindingDiagnostic binding{};
			binding.pipeline = "Shared";
			binding.bindingType = "Descriptor Heap";
			binding.gpuDescriptorHandle = heap.gpuStart.ptr;
			binding.cpuDescriptorHandle = heap.cpuStart.ptr;
			binding.descriptorHeapType = static_cast<uint32_t>(heap.type);
			binding.descriptorCount = heap.descriptorCount;
			bindings.push_back(std::move(binding));
		}

		const std::string expectedPipeline = PipelineName(computePipeline);
		ID3D12RootSignature* rootSignature = state.graphicsRootSignature;
		if (computePipeline)
			rootSignature = state.computeRootSignature;
		for (UINT rootParameterIndex = 0;
			 rootParameterIndex < rootBindings.size();
			 ++rootParameterIndex)
		{
			const RootBindingState& rootBinding = rootBindings[rootParameterIndex];
			if (rootBinding.type == RootBindingType::None)
				continue;

			RenderPass::ResourceBindingDiagnostic binding = BuildRootBindingDiagnostic(
				rootBinding,
				rootParameterIndex,
				computePipeline);
			if (rootBinding.type == RootBindingType::DescriptorTable)
			{
				const DescriptorHeapState* descriptorHeap = ResolveDescriptorTableLocation(state, binding);
				if (descriptorHeap)
				{
					RenderPassResourceRegistry::ResolveDescriptorTable(
						rootSignature,
						binding.rootParameterIndex,
						{binding.cpuDescriptorHandle},
						binding.descriptorHeapType,
						binding.descriptorIndex,
						descriptorHeap->descriptorIncrementSize,
						maximumTrackedDescriptors,
						expectedPipeline,
						bindings);
				}
			}
			else if (binding.gpuAddress)
			{
				RenderPass::ResourceBindingDiagnostic resolvedResource{};
				if (RenderPassResourceRegistry::ResolveGpuVirtualAddress(binding.gpuAddress, resolvedResource))
				{
					resolvedResource.pipeline = binding.pipeline;
					resolvedResource.bindingType = binding.bindingType;
					resolvedResource.rootParameterIndex = binding.rootParameterIndex;
					binding = std::move(resolvedResource);
				}
				RenderPassResourceRegistry::AnnotateRootDescriptor(
					rootSignature,
					binding.rootParameterIndex,
					binding);
			}
			bindings.push_back(std::move(binding));
		}

		if (!computePipeline)
		{
			for (const RenderPass::ResourceBindingDiagnostic& trackedInput : state.inputBindings)
			{
				RenderPass::ResourceBindingDiagnostic binding = trackedInput;
				RenderPass::ResourceBindingDiagnostic resolvedResource{};
				if (binding.gpuAddress &&
					RenderPassResourceRegistry::ResolveGpuVirtualAddress(binding.gpuAddress, resolvedResource))
				{
					resolvedResource.pipeline = binding.pipeline;
					resolvedResource.bindingType = binding.bindingType;
					resolvedResource.shaderRegister = binding.shaderRegister;
					resolvedResource.gpuAddress = binding.gpuAddress;
					resolvedResource.bufferSize = binding.bufferSize;
					resolvedResource.structureByteStride = binding.structureByteStride;
					resolvedResource.resourceFormat = binding.resourceFormat;
					binding = std::move(resolvedResource);
				}
				bindings.push_back(std::move(binding));
			}

			for (const RenderPass::ResourceBindingDiagnostic& trackedOutput : state.outputBindings)
			{
				RenderPass::ResourceBindingDiagnostic binding = trackedOutput;
				RenderPass::ResourceBindingDiagnostic resolvedResource{};
				if (binding.cpuDescriptorHandle && RenderPassResourceRegistry::ResolveDescriptor(
													   {static_cast<SIZE_T>(binding.cpuDescriptorHandle)},
													   resolvedResource))
				{
					resolvedResource.pipeline = binding.pipeline;
					resolvedResource.bindingType = binding.bindingType;
					resolvedResource.cpuDescriptorHandle = binding.cpuDescriptorHandle;
					resolvedResource.descriptorIndex = binding.descriptorIndex;
					binding = std::move(resolvedResource);
				}
				bindings.push_back(std::move(binding));
			}
		}

		std::sort(bindings.begin(), bindings.end(), [](const auto& left, const auto& right)
				  {
				if (left.pipeline != right.pipeline)
					return left.pipeline < right.pipeline;
				if (left.rootParameterIndex != right.rootParameterIndex)
					return left.rootParameterIndex < right.rootParameterIndex;
				return left.bindingType < right.bindingType; });
		return bindings;
	}

	//one line per bound resource of a replacement shader's first draw: render-target size and format, viewport and
	//the textures it reads. Effect tuning needs these (which resolution does this pass run at, which formats does it
	//sample), and they are otherwise only visible in a frame capture.
	void LogShaderTargetBindingsOnce(
		const CommandListRenderState& state,
		bool computePipeline,
		const std::string& shaderTargetName,
		const char* operationName)
	{
		thread_local std::unordered_set<std::string> loggedOnThisThread;
		if (loggedOnThisThread.count(shaderTargetName))
			return;
		loggedOnThisThread.insert(shaderTargetName);

		static std::mutex loggedMutex;
		static std::unordered_set<std::string> loggedTargets;
		{
			std::lock_guard<std::mutex> lock(loggedMutex);
			if (!loggedTargets.insert(shaderTargetName).second)
				return;
		}

		std::string viewport = "none";
		if (!state.viewports.empty())
		{
			const D3D12_VIEWPORT& first = state.viewports.front();
			viewport = StringHelper::Format("%.0fx%.0f@%.0f,%.0f", first.Width, first.Height, first.TopLeftX, first.TopLeftY);
		}
		ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
			"RenderPassRuntime->ShaderTargetBindings: target=%s operation=%s pipeline=%s viewport=%s",
			shaderTargetName.c_str(),
			operationName ? operationName : "Unknown",
			computePipeline ? "Compute" : "Graphics",
			viewport.c_str()));
		for (const RenderPass::ResourceBindingDiagnostic& binding : BuildResourceSnapshot(state, computePipeline, 64))
		{
			if (!binding.resourceWidth && !binding.bufferSize)
				continue;
			ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
				"RenderPassRuntime->ShaderTargetBindings:   target=%s %s reg=%u space=%u root=%u size=%llux%ux%u mips=%u viewMips=%u/%u viewDimension=%u format=%u name=%s buffer=%llu",
				shaderTargetName.c_str(),
				binding.bindingType.c_str(),
				binding.shaderRegister,
				binding.registerSpace,
				binding.rootParameterIndex,
				static_cast<unsigned long long>(binding.resourceWidth),
				binding.resourceHeight,
				binding.resourceDepthOrArraySize,
				binding.resourceMipLevels,
				binding.descriptorMostDetailedMip,
				binding.descriptorMipLevels,
				binding.descriptorViewDimension,
				binding.resourceFormat,
				binding.resourceName.c_str(),
				static_cast<unsigned long long>(binding.bufferSize)));
		}
	}

	void BuildMipChainGraphicsState(
		const CommandListRenderState& state,
		RenderPassMipChain::GraphicsStateSnapshot& snapshot)
	{
		snapshot.rootSignature = state.graphicsRootSignature;
		snapshot.pipelineState = state.boundPipelineState;
		snapshot.primitiveTopology = state.primitiveTopology;
		snapshot.viewports.assign(state.viewports.begin(), state.viewports.end());
		snapshot.scissorRectangles.assign(
			state.scissorRectangles.begin(),
			state.scissorRectangles.end());

		snapshot.descriptorHeaps.clear();
		snapshot.descriptorHeaps.reserve(state.descriptorHeaps.size());
		for (const DescriptorHeapState& heap : state.descriptorHeaps)
		{
			snapshot.descriptorHeaps.push_back({heap.heap,
												heap.type,
												heap.descriptorCount,
												heap.descriptorIncrementSize,
												heap.cpuStart,
												heap.gpuStart});
		}

		snapshot.rootBindings.clear();
		for (UINT rootParameterIndex = 0;
			 rootParameterIndex < state.graphicsRootBindings.size();
			 ++rootParameterIndex)
		{
			const RootBindingState& rootBinding = state.graphicsRootBindings[rootParameterIndex];
			if (rootBinding.type != RootBindingType::None)
			{
				snapshot.rootBindings.push_back(BuildRootArgumentSnapshot(
					rootBinding,
					rootParameterIndex));
			}
		}

		UINT renderTargetCount = 0;
		for (const RenderPass::ResourceBindingDiagnostic& binding : state.outputBindings)
		{
			if (binding.bindingType == "RTV" && binding.descriptorIndex != UINT32_MAX)
				renderTargetCount = (std::max)(renderTargetCount, binding.descriptorIndex + 1);
		}
		snapshot.renderTargets.assign(renderTargetCount, {});
		snapshot.depthStencil = {};
		for (const RenderPass::ResourceBindingDiagnostic& binding : state.outputBindings)
		{
			if (binding.bindingType == "RTV" && binding.descriptorIndex < snapshot.renderTargets.size())
				snapshot.renderTargets[binding.descriptorIndex].ptr = binding.cpuDescriptorHandle;
			else if (binding.bindingType == "DSV")
				snapshot.depthStencil.ptr = binding.cpuDescriptorHandle;
		}
	}

	void BuildShaderResourceState(
		const CommandListRenderState& state,
		bool computePipeline,
		RenderPassMipChain::GraphicsStateSnapshot& snapshot)
	{
		snapshot.pipelineState = state.boundPipelineState;
		snapshot.primitiveTopology = D3D_PRIMITIVE_TOPOLOGY_UNDEFINED;
		snapshot.viewports.clear();
		snapshot.scissorRectangles.clear();
		snapshot.renderTargets.clear();
		snapshot.depthStencil = {};
		snapshot.rootSignature = state.graphicsRootSignature;
		if (computePipeline)
			snapshot.rootSignature = state.computeRootSignature;
		snapshot.descriptorHeaps.clear();
		snapshot.descriptorHeaps.reserve(state.descriptorHeaps.size());
		for (const DescriptorHeapState& heap : state.descriptorHeaps)
		{
			snapshot.descriptorHeaps.push_back({heap.heap,
												heap.type,
												heap.descriptorCount,
												heap.descriptorIncrementSize,
												heap.cpuStart,
												heap.gpuStart});
		}
		snapshot.rootBindings.clear();
		const std::vector<RootBindingState>& rootBindings = RootBindings(state, computePipeline);
		for (UINT rootParameterIndex = 0; rootParameterIndex < rootBindings.size(); ++rootParameterIndex)
		{
			if (rootBindings[rootParameterIndex].type != RootBindingType::None)
				snapshot.rootBindings.push_back(BuildRootArgumentSnapshot(
					rootBindings[rootParameterIndex], rootParameterIndex));
		}
	}

	uint32_t RaiseHighWater(std::atomic<uint32_t>& value, uint32_t candidate)
	{
		uint32_t current = value.load(std::memory_order_relaxed);
		while (candidate > current &&
			   !value.compare_exchange_weak(current, candidate, std::memory_order_relaxed))
		{
		}
		return (std::max)(current, candidate);
	}

	//the size of the bound render target, at the mip its view writes. TrackRenderTargets runs for every
	//OMSetRenderTargets call and keeps only the descriptor handles, so the size is looked up here, once per execution.
	bool ResolveBoundRenderTargetExtent(const CommandListRenderState& state, uint32_t& outWidth, uint32_t& outHeight)
	{
		for (const RenderPass::ResourceBindingDiagnostic& output : state.outputBindings)
		{
			RenderPass::ResourceBindingDiagnostic view{};
			if (output.bindingType != "RTV" || !output.cpuDescriptorHandle ||
				!RenderPassResourceRegistry::ResolveDescriptor({static_cast<SIZE_T>(output.cpuDescriptorHandle)}, view) ||
				view.bindingType != "RTV" || !view.resourceWidth || !view.resourceHeight)
			{
				continue;
			}

			const uint32_t mip = (std::min)(view.descriptorMostDetailedMip, 31u);
			const uint64_t width = (std::min)(view.resourceWidth, static_cast<uint64_t>(UINT32_MAX));
			outWidth = (std::max)(1u, static_cast<uint32_t>(width) >> mip);
			outHeight = (std::max)(1u, view.resourceHeight >> mip);
			return true;
		}
		return false;
	}

	//the reference is the game's scene-buffer size at this anchor: the bound render target for graphics anchors and the
	//dispatch's u0 output (Unreal's compute passes write their scene-sized result there) for compute anchors. dynamic
	//resolution keeps those buffers at full size and only shrinks the view inside them, so runtime textures keep this
	//size (and their history) while passes limit their work to the active fraction: the viewport for graphics anchors
	//(Unreal sets it to the view rectangle) or the original dispatch coverage for compute anchors. changing the game's
	//resolution setting reallocates the buffers, and the reference has to follow them down as well as up: shaders
	//compare texture sizes with View_BufferSizeAndInvSize to find their scale. without a readable buffer the largest
	//active extent seen so far stands in for it.
	AnchorView ResolveAnchorView(
		const CommandListRenderState& state,
		bool computePipeline,
		UINT originalThreadGroupCountX,
		UINT originalThreadGroupCountY,
		uint32_t threadGroupSizeX,
		uint32_t threadGroupSizeY,
		const RenderPass::RenderPassDisk* bindingPass,
		AnchorExtentRecord* record,
		const std::string& anchorName)
	{
		AnchorView view{};
		uint32_t activeWidth = 0;
		uint32_t activeHeight = 0;
		uint32_t targetWidth = 0;
		uint32_t targetHeight = 0;
		if (computePipeline)
		{
			activeWidth = originalThreadGroupCountX * (std::max)(1u, threadGroupSizeX);
			activeHeight = originalThreadGroupCountY * (std::max)(1u, threadGroupSizeY);
			static const RenderPass::LogicalResourceBindingDisk anchorOutputBinding = []
			{
				RenderPass::LogicalResourceBindingDisk binding{};
				binding.origin = ShaderResource::ResourceOrigin::Game;
				binding.gameResourceViewType = RenderPass::GameResourceViewType::UnorderedAccess;
				binding.shaderRegister = 0;
				binding.registerSpace = 0;
				return binding;
			}();
			RenderPassTexturePool::TextureView anchorOutput;
			std::string ignoredError;
			if (bindingPass && activeWidth && activeHeight &&
				ResolveGameTexture(*bindingPass, anchorOutputBinding, state, true, anchorOutput, ignoredError) &&
				anchorOutput.description.dimension == ShaderResource::TextureDimension::Texture2D)
			{
				//the dispatch rounds the view up to whole groups, so the output may be up to one group smaller.
				const uint32_t slackX = (std::max)(1u, threadGroupSizeX) - 1u;
				const uint32_t slackY = (std::max)(1u, threadGroupSizeY) - 1u;
				if (anchorOutput.description.width + slackX >= activeWidth &&
					anchorOutput.description.height + slackY >= activeHeight)
				{
					targetWidth = anchorOutput.description.width;
					targetHeight = anchorOutput.description.height;
				}
			}
		}
		else
		{
			ResolveBoundRenderTargetExtent(state, targetWidth, targetHeight);
			if (!state.viewports.empty())
			{
				//include the viewport origin so an offset view rectangle still fits inside the active region.
				const D3D12_VIEWPORT& viewport = state.viewports.front();
				activeWidth = static_cast<uint32_t>((std::max)(
					1.0, std::ceil(static_cast<double>((std::max)(0.0f, viewport.TopLeftX)) + viewport.Width)));
				activeHeight = static_cast<uint32_t>((std::max)(
					1.0, std::ceil(static_cast<double>((std::max)(0.0f, viewport.TopLeftY)) + viewport.Height)));

				//a view never extends past its buffer, so this size belongs to something else.
				if (activeWidth > targetWidth || activeHeight > targetHeight)
				{
					targetWidth = 0;
					targetHeight = 0;
				}
			}
			if (!activeWidth || !activeHeight)
			{
				activeWidth = targetWidth;
				activeHeight = targetHeight;
			}
		}
		if (!activeWidth || !activeHeight)
			return view;
		if (targetWidth && targetHeight)
		{
			activeWidth = (std::min)(activeWidth, targetWidth);
			activeHeight = (std::min)(activeHeight, targetHeight);
		}

		uint32_t referenceWidth = targetWidth;
		uint32_t referenceHeight = targetHeight;
		if (record)
		{
			const uint32_t previousWidth = record->width.load(std::memory_order_relaxed);
			const uint32_t previousHeight = record->height.load(std::memory_order_relaxed);
			if (targetWidth && targetHeight)
			{
				record->width.store(targetWidth, std::memory_order_relaxed);
				record->height.store(targetHeight, std::memory_order_relaxed);
			}
			else
			{
				referenceWidth = RaiseHighWater(record->width, activeWidth);
				referenceHeight = RaiseHighWater(record->height, activeHeight);
			}
			//rare: only when the reference changes, which reallocates this anchor's relative textures.
			if (referenceWidth != previousWidth || referenceHeight != previousHeight)
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
					"RenderPassRuntime->ResolveAnchorView: anchor=%s reference=%ux%u active=%ux%u source=%s mode=%s",
					anchorName.c_str(), referenceWidth, referenceHeight, activeWidth, activeHeight,
					(targetWidth && targetHeight) ? (computePipeline ? "u0" : "RTV") : "largest view",
					computePipeline ? "Compute" : "Graphics"));
		}
		else if (!referenceWidth || !referenceHeight)
		{
			referenceWidth = activeWidth;
			referenceHeight = activeHeight;
		}

		view.referenceWidth = referenceWidth;
		view.referenceHeight = referenceHeight;
		view.activeRegion.fractionX = (std::min)(1.0f, static_cast<float>(activeWidth) / static_cast<float>(referenceWidth));
		view.activeRegion.fractionY = (std::min)(1.0f, static_cast<float>(activeHeight) / static_cast<float>(referenceHeight));
		return view;
	}

	//explicit-size textures (exposure history, view history) and view-local passes are written whole; relative
	//scene-buffer textures follow the active region.
	bool FollowsActiveRegion(const RenderPass::RenderPassDisk& renderPass, const std::string& resourceId)
	{
		if (renderPass.textureLayout == RenderPass::TextureLayout::ViewLocal)
			return false;
		for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
		{
			if (definition.id != resourceId)
				continue;
			if (!definition.reuseFromResourceId.empty() || definition.texture.matchReferenceTexture)
				return true;
			return definition.texture.resolution.mode != ShaderResource::ResolutionMode::Explicit;
		}
		return renderPass.resolution.mode != ShaderResource::ResolutionMode::Explicit;
	}

	//resource ids are "<owner pass id>:<name>"; look the definition up on its owning pass.
	bool RuntimeResourceFollowsActiveRegion(
		const RenderPassConfigurationSnapshot& configuration,
		const std::string& resourceId)
	{
		const size_t separator = resourceId.find(':');
		if (separator == std::string::npos)
			return true;
		const auto ownerIt = configuration.renderPassIndices.find(resourceId.substr(0, separator));
		if (ownerIt == configuration.renderPassIndices.end() || ownerIt->second >= configuration.renderPasses.size())
			return true;
		return FollowsActiveRegion(configuration.renderPasses[ownerIt->second], resourceId);
	}

	RenderPassTexturePool::ReferenceExtent BuildRuntimeTextureReferenceExtent(
		const CommandListRenderState& state,
		const PipelineOutputState& pipelineOutputState)
	{
		RenderPassTexturePool::ReferenceExtent referenceExtent{};
		if (!state.viewports.empty())
		{
			referenceExtent.width = static_cast<uint32_t>(
				(std::max)(1.0, std::ceil(static_cast<double>(state.viewports.front().Width))));
			referenceExtent.height = static_cast<uint32_t>(
				(std::max)(1.0, std::ceil(static_cast<double>(state.viewports.front().Height))));
		}

		for (const RenderPass::ResourceBindingDiagnostic& output : state.outputBindings)
		{
			if (output.bindingType != "RTV")
				continue;
			if (!referenceExtent.width && output.resourceWidth)
				referenceExtent.width = static_cast<uint32_t>((std::min)(
					output.resourceWidth,
					static_cast<uint64_t>(UINT32_MAX)));
			if (!referenceExtent.height && output.resourceHeight)
				referenceExtent.height = output.resourceHeight;
			if (referenceExtent.fallbackFormat == DXGI_FORMAT_UNKNOWN && output.resourceFormat)
				referenceExtent.fallbackFormat = static_cast<DXGI_FORMAT>(output.resourceFormat);
			if (referenceExtent.fallbackShaderViewFormat == DXGI_FORMAT_UNKNOWN && output.resourceFormat)
				referenceExtent.fallbackShaderViewFormat = static_cast<DXGI_FORMAT>(output.resourceFormat);
		}

		if (referenceExtent.fallbackFormat == DXGI_FORMAT_UNKNOWN)
		{
			for (UINT renderTargetIndex = 0;
				 renderTargetIndex < pipelineOutputState.renderTargetCount;
				 ++renderTargetIndex)
			{
				if (pipelineOutputState.renderTargetFormats[renderTargetIndex] != DXGI_FORMAT_UNKNOWN)
				{
					referenceExtent.fallbackFormat =
						pipelineOutputState.renderTargetFormats[renderTargetIndex];
					referenceExtent.fallbackShaderViewFormat =
						referenceExtent.fallbackFormat;
					break;
				}
			}
		}
		return referenceExtent;
	}

	const RenderPass::LogicalResourceBindingDisk* FindRuntimeInput(
		const RenderPass::RenderPassDisk& renderPass,
		RenderPass::ResourceAccess preferredAccess)
	{
		const auto preferred = std::find_if(renderPass.inputs.begin(), renderPass.inputs.end(), [&](const auto& input)
											{ return input.origin == ShaderResource::ResourceOrigin::Runtime &&
													 input.access == preferredAccess && !input.resourceId.empty(); });
		if (preferred != renderPass.inputs.end())
			return &*preferred;
		const auto shaderInput = std::find_if(renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
											  { return input.origin == ShaderResource::ResourceOrigin::Runtime &&
													   input.access == RenderPass::ResourceAccess::ShaderResource && !input.resourceId.empty(); });
		if (shaderInput != renderPass.inputs.end())
			return &*shaderInput;
		return nullptr;
	}

	const RenderPass::LogicalResourceBindingDisk* FindCopyInput(
		const RenderPass::RenderPassDisk& renderPass)
	{
		const auto copyInput = std::find_if(renderPass.inputs.begin(), renderPass.inputs.end(), [](const auto& input)
											{ return input.access == RenderPass::ResourceAccess::CopySource &&
													 (input.origin == ShaderResource::ResourceOrigin::Game || !input.resourceId.empty()); });
		if (copyInput != renderPass.inputs.end())
			return &*copyInput;
		return FindRuntimeInput(renderPass, RenderPass::ResourceAccess::ShaderResource);
	}

	const RenderPass::LogicalResourceBindingDisk* FindRuntimeOutput(
		const RenderPass::RenderPassDisk& renderPass,
		RenderPass::ResourceAccess preferredAccess)
	{
		const auto preferred = std::find_if(renderPass.outputs.begin(), renderPass.outputs.end(), [&](const auto& output)
											{ return output.origin == ShaderResource::ResourceOrigin::Runtime &&
													 output.access == preferredAccess && !output.resourceId.empty(); });
		if (preferred != renderPass.outputs.end())
			return &*preferred;
		const auto renderTarget = std::find_if(renderPass.outputs.begin(), renderPass.outputs.end(), [](const auto& output)
											   { return output.origin == ShaderResource::ResourceOrigin::Runtime &&
														output.access == RenderPass::ResourceAccess::RenderTarget && !output.resourceId.empty(); });
		if (renderTarget != renderPass.outputs.end())
			return &*renderTarget;
		return nullptr;
	}

	bool ResolveRuntimeTexture(
		const RenderPass::LogicalResourceBindingDisk* binding,
		RenderPassTexturePool::TextureView& outTexture,
		std::string& outError,
		const char* role,
		bool inputTexture = false)
	{
		outTexture = {};
		if (!binding)
		{
			outError = std::string("Render Pass has no runtime ") + role + " binding.";
			return false;
		}
		//input lookups honor temporary overrides, while output lookups use the current texture.
		bool found = false;
		if (inputTexture)
			found = RenderPassTexturePool::GetInputTexture(binding->resourceId, binding->temporalView, outTexture);
		else
			found = RenderPassTexturePool::GetTexture(binding->resourceId, binding->temporalView, outTexture);
		if (!found)
		{
			outError = std::string("Runtime ") + role + " texture is unavailable: " + binding->resourceId;
			return false;
		}
		return true;
	}

	bool ResolveComputeDispatch(
		const RenderPass::RenderPassDisk& renderPass,
		UINT originalThreadGroupCountX,
		UINT originalThreadGroupCountY,
		UINT originalThreadGroupCountZ,
		const std::vector<RenderPassTexturePool::TextureView>& unorderedAccessOutputs,
		const RenderPass::ActiveViewRegion& activeRegion,
		UINT& outThreadGroupCountX,
		UINT& outThreadGroupCountY,
		UINT& outThreadGroupCountZ,
		std::string& outError)
	{
		outThreadGroupCountX = 0;
		outThreadGroupCountY = 0;
		outThreadGroupCountZ = 0;
		switch (renderPass.dispatch.mode)
		{
		case RenderPass::DispatchMode::InheritOriginal:
			outThreadGroupCountX = originalThreadGroupCountX;
			outThreadGroupCountY = originalThreadGroupCountY;
			outThreadGroupCountZ = originalThreadGroupCountZ;
			break;
		case RenderPass::DispatchMode::ExplicitThreadGroups:
			outThreadGroupCountX = renderPass.dispatch.explicitGroupCountX;
			outThreadGroupCountY = renderPass.dispatch.explicitGroupCountY;
			outThreadGroupCountZ = renderPass.dispatch.explicitGroupCountZ;
			break;
		case RenderPass::DispatchMode::ScaleByResolution:
		{
			uint32_t width = 0;
			uint32_t height = 0;
			uint32_t depth = 1;
			if (!unorderedAccessOutputs.empty())
			{
				width = unorderedAccessOutputs.front().description.width;
				height = unorderedAccessOutputs.front().description.height;
				depth = 1;
				if (unorderedAccessOutputs.front().description.dimension == ShaderResource::TextureDimension::Texture3D)
					depth = unorderedAccessOutputs.front().description.depth;
			}
			else if (renderPass.resolution.mode == ShaderResource::ResolutionMode::Explicit)
			{
				width = renderPass.resolution.width;
				height = renderPass.resolution.height;
			}
			if (!width || !height)
			{
				outError = "Scale-by-resolution dispatch requires a runtime UAV output or explicit pass resolution.";
				return false;
			}
			//skip the part of the full-size texture that dynamic resolution left outside the view.
			width = RenderPass::ScaleExtentToActiveRegion(width, activeRegion.fractionX);
			height = RenderPass::ScaleExtentToActiveRegion(height, activeRegion.fractionY);
			const uint32_t groupSizeX = (std::max)(1u, renderPass.dispatch.threadGroupSizeX);
			const uint32_t groupSizeY = (std::max)(1u, renderPass.dispatch.threadGroupSizeY);
			const uint32_t groupSizeZ = (std::max)(1u, renderPass.dispatch.threadGroupSizeZ);
			outThreadGroupCountX = (width + groupSizeX - 1u) / groupSizeX;
			outThreadGroupCountY = (height + groupSizeY - 1u) / groupSizeY;
			outThreadGroupCountZ = (depth + groupSizeZ - 1u) / groupSizeZ;
			break;
		}
		}

		if (!outThreadGroupCountX || !outThreadGroupCountY || !outThreadGroupCountZ)
		{
			outError = "Compute dispatch dimensions are unavailable for the selected dispatch policy.";
			return false;
		}
		return true;
	}

	AnchorExtentRecord* AcquireAnchorExtent(const std::string& modifiedShaderId)
	{
		std::lock_guard<std::mutex> lock(gAnchorExtentMutex);
		std::unique_ptr<AnchorExtentRecord>& record = gAnchorExtents[modifiedShaderId];
		if (!record)
			record = std::make_unique<AnchorExtentRecord>();
		return record.get();
	}

	void ResetAnchorExtents()
	{
		std::lock_guard<std::mutex> lock(gAnchorExtentMutex);
		for (auto& entry : gAnchorExtents)
		{
			entry.second->width.store(0, std::memory_order_relaxed);
			entry.second->height.store(0, std::memory_order_relaxed);
		}
	}

	//precompute pass order per modified shader so hot hooks do not traverse the graph.
	void BuildModifiedShaderExecutionPlans(RenderPassConfigurationSnapshot& configuration)
	{
		configuration.executionPlans.clear();
		for (const auto& compiledPlanEntry : configuration.compiledGraph.executionPlans)
		{
			ModifiedShaderExecutionPlan& plan = configuration.executionPlans[compiledPlanEntry.first];
			//keyed by anchor, not by snapshot, so republishing a configuration keeps the remembered full size.
			plan.anchorExtent = AcquireAnchorExtent(compiledPlanEntry.first);
			plan.graphicsBoundaryMask = compiledPlanEntry.second.graphicsBoundaryMask;
			plan.computeBoundaryMask = compiledPlanEntry.second.computeBoundaryMask;
			for (size_t boundaryIndex = 0; boundaryIndex < 2; ++boundaryIndex)
			{
				for (size_t renderPassIndex : compiledPlanEntry.second.executionOrders[boundaryIndex])
				{
					if (renderPassIndex < configuration.renderPasses.size())
					{
						const RenderPass::RenderPassDisk* renderPass = &configuration.renderPasses[renderPassIndex];
						plan.executionOrders[boundaryIndex].push_back(renderPass);
						plan.hasRuntimeResources = plan.hasRuntimeResources ||
												   !renderPass->runtimeResources.empty();

						for (const RenderPass::LogicalResourceBindingDisk& input : renderPass->inputs)
						{
							if (input.origin != ShaderResource::ResourceOrigin::Game || input.optional)
								continue;

							auto& requiredInputs = plan.requiredGameInputs[boundaryIndex];
							const bool alreadyRequired = std::any_of(
								requiredInputs.begin(),
								requiredInputs.end(),
								[&](const RequiredGameInput& existing)
								{
									return existing.input &&
										   existing.input->gameResourceViewType == input.gameResourceViewType &&
										   existing.input->shaderRegister == input.shaderRegister &&
										   existing.input->registerSpace == input.registerSpace &&
										   existing.renderPass &&
										   existing.renderPass->maximumTrackedDescriptors == renderPass->maximumTrackedDescriptors;
								});
							if (!alreadyRequired)
								requiredInputs.push_back({renderPass, &input});
						}
					}
				}
				for (size_t renderPassIndex : compiledPlanEntry.second.mipChainOrders[boundaryIndex])
				{
					if (renderPassIndex < configuration.renderPasses.size())
						plan.mipChainOrders[boundaryIndex].push_back(&configuration.renderPasses[renderPassIndex]);
				}
			}
		}
	}

	const ModifiedShaderExecutionPlan* FindModifiedShaderExecutionPlan(
		const RenderPassConfigurationSnapshot& configuration,
		const ShaderTargetBinding& shaderTarget)
	{
		const auto planIt = configuration.executionPlans.find(shaderTarget.modifiedShaderId);
		if (planIt == configuration.executionPlans.end())
			return nullptr;
		return &planIt->second;
	}

	//graph warnings of the last published configuration.
	std::mutex gLoggedGraphDiagnosticsMutex;
	std::unordered_set<std::string> gLoggedGraphDiagnostics;

	//build a fresh immutable configuration, then publish its pointer after every lookup is ready.
	void PublishRenderPassConfigurations(std::vector<RenderPass::RenderPassDisk> renderPassConfigurations)
	{
		RenderPassReplacement::InvalidateFailedPipelines();
		auto snapshot = std::make_unique<RenderPassConfigurationSnapshot>();
		//the caller hands over its prepared copy, so publishing does not duplicate every compiled variant again.
		snapshot->renderPasses = std::move(renderPassConfigurations);
		const std::vector<RenderPass::RenderPassDisk>& renderPasses = snapshot->renderPasses;

		snapshot->runtimeCounters.reserve(renderPasses.size());
		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
			snapshot->runtimeCounters.push_back(std::make_unique<RuntimeCounters>());
		BuildResolvedEventBindings(*snapshot);
		//after the bindings are resolved: textures that hold a mip chain need the chain's resolved level limit.
		RenderPassTexturePool::PublishConfigurations(renderPasses);
		BuildModifiedShaderExecutionPlans(*snapshot);
		{
			//every finished background compile publishes again; the graph rarely changes, so only new problems are logged.
			std::lock_guard<std::mutex> lock(gLoggedGraphDiagnosticsMutex);
			std::unordered_set<std::string> currentDiagnostics(snapshot->compiledGraph.diagnostics.begin(), snapshot->compiledGraph.diagnostics.end());
			for (const std::string& diagnostic : snapshot->compiledGraph.diagnostics)
			{
				if (gLoggedGraphDiagnostics.find(diagnostic) == gLoggedGraphDiagnostics.end())
					ShaderInjectorIO::WriteToLogFileWarning("RenderPassRuntime->PublishRenderPassConfigurations: graph: " + diagnostic);
			}
			//a problem that was fixed and comes back is new again.
			gLoggedGraphDiagnostics = std::move(currentDiagnostics);
		}
		bool hasEnabledRenderPass = false;
		bool hasEnabledMipChainPass = false;
		bool hasShaderResourcePass = false;
		bool hasInheritedGameBinding = false;
		bool hasCustomFullscreenPass = false;
		bool hasGameTextureInput = false;
		std::unordered_set<std::string> activeIds;

		for (size_t renderPassIndex = 0; renderPassIndex < renderPasses.size(); ++renderPassIndex)
		{
			const RenderPass::RenderPassDisk& renderPass = renderPasses[renderPassIndex];
			activeIds.insert(renderPass.id);
			const bool graphNodeValid = renderPassIndex < snapshot->compiledGraph.nodes.size() &&
										snapshot->compiledGraph.nodes[renderPassIndex].valid;
			const bool hasGameInput = std::any_of(
				renderPass.inputs.begin(),
				renderPass.inputs.end(),
				[](const RenderPass::LogicalResourceBindingDisk& input)
				{
					return input.origin == ShaderResource::ResourceOrigin::Game;
				});
			//counts passes that are off too. The game creates many views once, while loading, so they have to be recorded
			//then: a pass switched on later (SSGI in a preset that starts without passes) could not find its textures.
			hasGameTextureInput = hasGameTextureInput || hasGameInput;
			if (graphNodeValid)
			{
				const bool hasRuntimeShaderInput = std::any_of(
					renderPass.inputs.begin(),
					renderPass.inputs.end(),
					[](const RenderPass::LogicalResourceBindingDisk& input)
					{
						return input.origin == ShaderResource::ResourceOrigin::Runtime &&
							   input.access == RenderPass::ResourceAccess::ShaderResource;
					});
				const bool hasImportedShaderInput = std::any_of(
					renderPass.inputs.begin(), renderPass.inputs.end(),
					[](const RenderPass::LogicalResourceBindingDisk& input)
					{
						return input.origin == ShaderResource::ResourceOrigin::Disk &&
							input.access == RenderPass::ResourceAccess::ShaderResource;
					});
				const bool hasRuntimeUnorderedAccessOutput = std::any_of(
					renderPass.outputs.begin(),
					renderPass.outputs.end(),
					[](const RenderPass::LogicalResourceBindingDisk& output)
					{
						return output.origin == ShaderResource::ResourceOrigin::Runtime &&
							   output.access == RenderPass::ResourceAccess::UnorderedAccess;
					});
				hasEnabledRenderPass = true;
				hasEnabledMipChainPass = hasEnabledMipChainPass ||
										 renderPass.type == RenderPass::RenderPassType::MipChain;
				hasShaderResourcePass = hasShaderResourcePass ||
										hasImportedShaderInput || hasRuntimeShaderInput ||
										hasRuntimeUnorderedAccessOutput || hasGameInput;
				hasInheritedGameBinding = hasInheritedGameBinding ||
										  renderPass.inheritedGameBindings.shaderResources ||
										  renderPass.inheritedGameBindings.constantBuffers;
				hasCustomFullscreenPass = hasCustomFullscreenPass ||
										  ((renderPass.type == RenderPass::RenderPassType::Custom ||
											renderPass.type == RenderPass::RenderPassType::DownsampleUpsample) &&
										   RenderPass::ResolveExecutionMode(renderPass) == RenderPass::ExecutionMode::FullscreenPixel);
			}
		}

		for (const ShaderResource::CatalogEntry& resource : ShaderResourceCatalog::GetSnapshot())
		{
			if (resource.origin == ShaderResource::ResourceOrigin::Runtime &&
				!resource.ownerRenderPassId.empty() &&
				activeIds.find(resource.ownerRenderPassId) == activeIds.end())
			{
				ShaderResourceCatalog::RemoveRuntimeResourcesByOwner(resource.ownerRenderPassId);
			}
		}
		for (const RenderPass::RenderPassDisk& renderPass : renderPasses)
		{
			if (RenderPass::FindMipChainRuntimeSource(renderPass))
			{
				ShaderResource::CatalogEntry entry{};
				entry.id = RenderPass::MipChainOutputResourceId(renderPass);
				entry.name = renderPass.name + " Mip Chain";
				entry.origin = ShaderResource::ResourceOrigin::Runtime;
				entry.lifetime = ShaderResource::ResourceLifetime::Persistent;
				entry.ownerRenderPassId = renderPass.id;
				entry.dimension = ShaderResource::TextureDimension::Texture2D;
				entry.status = "Declared mip chain";
				ShaderResourceCatalog::Upsert(entry);
			}
			for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
			{
				if (definition.id.empty())
					continue;
				ShaderResource::CatalogEntry entry{};
				entry.id = definition.id;
				entry.name = definition.name;
				if (entry.name.empty())
					entry.name = definition.id;
				entry.origin = ShaderResource::ResourceOrigin::Runtime;
				entry.lifetime = definition.texture.lifetime;
				entry.ownerRenderPassId = renderPass.id;
				entry.dimension = definition.texture.dimension;
				entry.width = definition.texture.resolution.width;
				entry.height = definition.texture.resolution.height;
				entry.depth = definition.texture.depth;
				entry.arraySize = definition.texture.arraySize;
				entry.mipLevels = definition.texture.mipLevels;
				entry.format = definition.texture.format;
				entry.status = "Declared";
				ShaderResourceCatalog::Upsert(entry);
			}
		}

		const RenderPassConfigurationSnapshot* snapshotPointer = snapshot.get();
		{
			std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
			PushOwnedSnapshotLocked(gOwnedConfigurationSnapshots, std::move(snapshot));
		}

		gPublishedConfiguration.store(snapshotPointer, std::memory_order_release);
		gHasEnabledRenderPasses.store(hasEnabledRenderPass, std::memory_order_release);
		gHasEnabledMipChainPasses.store(hasEnabledMipChainPass, std::memory_order_release);
		gHasShaderResourcePasses.store(hasShaderResourcePass, std::memory_order_release);
		gHasInheritedGameBindings.store(hasInheritedGameBinding, std::memory_order_release);
		gHasCustomFullscreenPasses.store(hasCustomFullscreenPass, std::memory_order_release);
		gHasGameTextureInputs.store(hasGameTextureInput, std::memory_order_release);
		const ShaderTargetBindingMap* shaderTargetBindings =
			gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		gHasExecutableRenderPassBinding.store(
			HasLinkedShaderTargetBinding(*snapshotPointer, *shaderTargetBindings),
			std::memory_order_release);
		gHasExecutableMipChainBinding.store(
			HasLinkedMipChainBinding(*snapshotPointer, *shaderTargetBindings),
			std::memory_order_release);
		RefreshExecutionTrackingFlags(*snapshotPointer, *shaderTargetBindings);

		{
			std::lock_guard<std::mutex> diagnosticsLock(gDiagnosticsMutex);
			for (auto diagnosticsIt = gDiagnosticsByRenderPassId.begin(); diagnosticsIt != gDiagnosticsByRenderPassId.end();)
			{
				if (activeIds.find(diagnosticsIt->first) == activeIds.end())
					diagnosticsIt = gDiagnosticsByRenderPassId.erase(diagnosticsIt);
				else
					++diagnosticsIt;
			}
			for (const RenderPass::RenderPassDisk& renderPass : renderPasses)
			{
				if (renderPass.trackResourceBindings)
					continue;
				const auto diagnosticsIt = gDiagnosticsByRenderPassId.find(renderPass.id);
				if (diagnosticsIt != gDiagnosticsByRenderPassId.end())
				{
					diagnosticsIt->second.resourceSnapshotCaptured = false;
					diagnosticsIt->second.resourceBindings.clear();
				}
			}
		}
		RefreshPendingResourceSnapshots(*snapshotPointer, *shaderTargetBindings);
	}

	bool HasEnabledRenderPasses()
	{
		return gHasEnabledRenderPasses.load(std::memory_order_relaxed);
	}

	bool HasEnabledMipChainPasses()
	{
		return gHasEnabledMipChainPasses.load(std::memory_order_relaxed);
	}

	bool IsTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) & TrackingEnabled) != 0;
	}

	bool IsResourceTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) & ResourceTrackingEnabled) != 0;
	}

	bool IsRootBindingTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) &
				RootBindingTrackingEnabled) != 0;
	}

	bool IsGameTextureDescriptorTrackingRequired()
	{
		return gHasGameTextureInputs.load(std::memory_order_relaxed);
	}

	bool IsDescriptorTableTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) &
				DescriptorTableTrackingEnabled) != 0;
	}

	bool IsDescriptorRegistryTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) &
				DescriptorRegistryTrackingEnabled) != 0;
	}

	//whether anything published can read the game's descriptor tables: a pass that can run, the binding inspector or a
	//debug capture. Texture shader patches are not on the list, they add a table to the game's own heap.
	bool AreGameDescriptorsRead()
	{
		return gHasEnabledRenderPasses.load(std::memory_order_acquire) ||
			   gResourceTrackingRequired.load(std::memory_order_relaxed) ||
			   gDebugCaptureTrackingRequired.load(std::memory_order_relaxed);
	}

	bool IsGraphicsStateTrackingRequired()
	{
		return (gTrackingModeFlags.load(std::memory_order_relaxed) &
				GraphicsStateTrackingEnabled) != 0;
	}

	//the published mask lets hooks skip work for a pipeline with no active pass boundary.
	uint32_t PublishedExecutionBoundaryMask(bool computePipeline, std::memory_order memoryOrder)
	{
		const uint32_t timingMask = gStandaloneTargetTimingBoundaryMask.load(memoryOrder);
		if (computePipeline)
			return gComputeExecutionBoundaryMask.load(memoryOrder) | gShaderPatchComputeBoundaryMask.load(memoryOrder) |
				   timingMask;
		return gGraphicsExecutionBoundaryMask.load(memoryOrder) | gShaderPatchGraphicsBoundaryMask.load(memoryOrder) |
			   gDebugCaptureGraphicsBoundaryMask.load(memoryOrder) | timingMask;
	}

	uint32_t BoundaryBit(ExecutionBoundary boundary)
	{
		if (boundary == ExecutionBoundary::After)
			return 2;
		return 1;
	}

	bool IsPipelineExecutionTrackingRequired(bool computePipeline)
	{
		return PublishedExecutionBoundaryMask(computePipeline, std::memory_order_relaxed) != 0;
	}

	bool HasPendingCommandListSubmissionWork()
	{
		return RenderPassTexturePool::HasRecordedCommandListWork() ||
			   RenderPassMipChain::HasRecordedCommandListWork() ||
			   ShaderResourceRuntime::HasRecordedCommandListWork() ||
			   RenderPassGPUProfiler::HasRecordedCommandListWork();
	}

	bool IsExecutionTrackingRequired(bool computePipeline, ExecutionBoundary boundary)
	{
		const uint32_t requiredBoundary = BoundaryBit(boundary);
		const uint32_t boundaryMask = PublishedExecutionBoundaryMask(computePipeline, std::memory_order_acquire);
		return (boundaryMask & requiredBoundary) != 0;
	}

	bool ShouldRecordExecutionBoundary(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		ExecutionBoundary boundary)
	{
		const uint32_t requiredBoundary = BoundaryBit(boundary);
		return (GetExecutionBoundaryMask(commandList, computePipeline) & requiredBoundary) != 0;
	}

	uint32_t GetExecutionBoundaryMask(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline)
	{
		if (!commandList)
			return 0;
		const uint32_t globalBoundaryMask = PublishedExecutionBoundaryMask(computePipeline, std::memory_order_relaxed);
		if (!globalBoundaryMask)
			return 0;

		CommandListRenderState& state = GetCommandListState(commandList);
		const uint64_t currentGeneration =
			gExecutionTrackingGeneration.load(std::memory_order_relaxed);
		if (state.executionTrackingGeneration != currentGeneration)
			RefreshCommandListExecutionBoundaries(state);

		if (computePipeline)
			return state.computeExecutionBoundaryMask;
		return state.graphicsExecutionBoundaryMask;
	}

	//stage shader-target bindings while replacement pipelines are being refreshed.
	void BeginShaderTargetBindingUpdate()
	{
		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		gPendingShaderTargetBindings.clear();
		gPendingShaderPatchBindings.clear();
	}

	void AddShaderPatchBinding(
		ID3D12PipelineState* pipelineState,
		std::shared_ptr<const ShaderPatchBinding> binding)
	{
		if (!pipelineState || !binding || !binding->pipelineState || !binding->rootSignature)
			return;

		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		gPendingShaderPatchBindings[pipelineState] = std::move(binding);
	}

	void SetShaderPatchTrackingRequired(bool required)
	{
		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		gShaderPatchTrackingRequired.store(required, std::memory_order_release);
		RefreshTrackingModeFlags();
	}

	bool IsShaderPatchTrackingRequired()
	{
		return gShaderPatchTrackingRequired.load(std::memory_order_acquire);
	}

	void SetDebugCaptureTracking(bool trackingRequired, bool shaderTargetBoundaryRequired)
	{
		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		uint32_t boundaryMask = 0;
		if (trackingRequired && shaderTargetBoundaryRequired)
			boundaryMask = BoundaryBit(ExecutionBoundary::After);
		if (gDebugCaptureTrackingRequired.load(std::memory_order_relaxed) == trackingRequired &&
			gDebugCaptureGraphicsBoundaryMask.load(std::memory_order_relaxed) == boundaryMask)
		{
			//the selected target may still have changed; refresh per-list masks either way.
			gExecutionTrackingGeneration.fetch_add(1, std::memory_order_acq_rel);
			return;
		}
		gDebugCaptureTrackingRequired.store(trackingRequired, std::memory_order_release);
		gDebugCaptureGraphicsBoundaryMask.store(boundaryMask, std::memory_order_release);
		gExecutionTrackingGeneration.fetch_add(1, std::memory_order_acq_rel);
		RefreshTrackingModeFlags();
	}

	//a root constant range or root view an ExecuteIndirect signature writes.
	struct IndirectRootWrite
	{
		RootBindingType type = RootBindingType::Constants;
		UINT rootParameterIndex = 0;
		UINT destinationOffset = 0;
		UINT valueCount = 0;
	};

	struct CommandSignatureInfo
	{
		bool computeDispatch = false;
		bool writesRootArguments = false;
		std::vector<IndirectRootWrite> rootWrites;
	};
	std::shared_mutex gCommandSignatureMutex;
	std::unordered_map<ID3D12CommandSignature*, CommandSignatureInfo> gCommandSignatures;

	void TrackCommandSignature(ID3D12CommandSignature* commandSignature, const D3D12_COMMAND_SIGNATURE_DESC& description)
	{
		CommandSignatureInfo info;
		for (UINT index = 0; index < description.NumArgumentDescs && description.pArgumentDescs; ++index)
		{
			const D3D12_INDIRECT_ARGUMENT_DESC& argument = description.pArgumentDescs[index];
			if (argument.Type == D3D12_INDIRECT_ARGUMENT_TYPE_CONSTANT)
				info.rootWrites.push_back({RootBindingType::Constants, argument.Constant.RootParameterIndex, argument.Constant.DestOffsetIn32BitValues, argument.Constant.Num32BitValuesToSet});
			else if (argument.Type == D3D12_INDIRECT_ARGUMENT_TYPE_INCREMENTING_CONSTANT)
				info.rootWrites.push_back({RootBindingType::Constants, argument.IncrementingConstant.RootParameterIndex, argument.IncrementingConstant.DestOffsetIn32BitValues, 1});
			else if (argument.Type == D3D12_INDIRECT_ARGUMENT_TYPE_CONSTANT_BUFFER_VIEW)
				info.rootWrites.push_back({RootBindingType::ConstantBufferView, argument.ConstantBufferView.RootParameterIndex});
			else if (argument.Type == D3D12_INDIRECT_ARGUMENT_TYPE_SHADER_RESOURCE_VIEW)
				info.rootWrites.push_back({RootBindingType::ShaderResourceView, argument.ShaderResourceView.RootParameterIndex});
			else if (argument.Type == D3D12_INDIRECT_ARGUMENT_TYPE_UNORDERED_ACCESS_VIEW)
				info.rootWrites.push_back({RootBindingType::UnorderedAccessView, argument.UnorderedAccessView.RootParameterIndex});

			switch (argument.Type)
			{
			case D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH:
				info.computeDispatch = true;
				break;
			case D3D12_INDIRECT_ARGUMENT_TYPE_DRAW:
			case D3D12_INDIRECT_ARGUMENT_TYPE_DRAW_INDEXED:
			case D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH_MESH:
			case D3D12_INDIRECT_ARGUMENT_TYPE_VERTEX_BUFFER_VIEW:
			case D3D12_INDIRECT_ARGUMENT_TYPE_INDEX_BUFFER_VIEW:
				break;
			default:
				//root constants and views, and ray dispatches, depend on the game's root signature.
				info.writesRootArguments = true;
				break;
			}
		}

		std::unique_lock<std::shared_mutex> lock(gCommandSignatureMutex);
		gCommandSignatures[commandSignature] = info;
	}

	void FindCommandSignature(ID3D12CommandSignature* commandSignature, bool& outComputeDispatch, bool& outWritesRootArguments)
	{
		outComputeDispatch = false;
		outWritesRootArguments = true;
		std::shared_lock<std::shared_mutex> lock(gCommandSignatureMutex);
		const auto found = gCommandSignatures.find(commandSignature);
		if (found == gCommandSignatures.end())
			return;
		outComputeDispatch = found->second.computeDispatch;
		outWritesRootArguments = found->second.writesRootArguments;
	}

	//ExecuteIndirect leaves the root constants it wrote at 0 and the root views at null; replaying the
	//values set before it would hand later draws state the game never has.
	void TrackExecuteIndirect(ID3D12GraphicsCommandList* commandList, ID3D12CommandSignature* commandSignature, bool computePipeline)
	{
		if (!IsTrackingRequired() || !IsRootBindingTrackingRequired())
			return;

		std::shared_lock<std::shared_mutex> lock(gCommandSignatureMutex);
		const auto found = gCommandSignatures.find(commandSignature);
		if (found == gCommandSignatures.end() || found->second.rootWrites.empty())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		for (const IndirectRootWrite& write : found->second.rootWrites)
		{
			RootBindingState& binding = RootBindingAt(state, computePipeline, write.rootParameterIndex);
			if (write.type != RootBindingType::Constants)
			{
				binding.type = write.type;
				binding.value = 0;
				binding.constants.clear();
				continue;
			}

			if (binding.type != RootBindingType::Constants)
			{
				binding.type = RootBindingType::Constants;
				binding.value = 0;
				binding.constants.clear();
			}
			if (binding.constants.size() < write.destinationOffset + write.valueCount)
				binding.constants.resize(write.destinationOffset + write.valueCount);
			std::fill_n(binding.constants.begin() + write.destinationOffset, write.valueCount, 0u);
		}
	}

	//publish shader-patch bindings only when they change; like shader-target snapshots, they stay alive for recording threads.
	void CommitShaderPatchBindingUpdateLocked()
	{
		const ShaderPatchBindingMap& currentBindings = *gPublishedShaderPatchBindings.load(std::memory_order_acquire);
		if (currentBindings == gPendingShaderPatchBindings)
			return;

		uint32_t graphicsBoundaryMask = 0;
		uint32_t computeBoundaryMask = 0;
		for (const auto& entry : gPendingShaderPatchBindings)
		{
			if (entry.second->computePipeline)
				computeBoundaryMask = BoundaryBit(ExecutionBoundary::Before);
			else
				graphicsBoundaryMask = BoundaryBit(ExecutionBoundary::Before);
		}

		auto snapshot = std::make_unique<const ShaderPatchBindingMap>(gPendingShaderPatchBindings);
		const ShaderPatchBindingMap* snapshotPointer = snapshot.get();
		PushOwnedSnapshotLocked(gOwnedShaderPatchBindingSnapshots, std::move(snapshot));
		gPublishedShaderPatchBindings.store(snapshotPointer, std::memory_order_release);
		gShaderPatchGraphicsBoundaryMask.store(graphicsBoundaryMask, std::memory_order_release);
		gShaderPatchComputeBoundaryMask.store(computeBoundaryMask, std::memory_order_release);
		gHasShaderPatchBindings.store(!snapshotPointer->empty(), std::memory_order_release);
		gExecutionTrackingGeneration.fetch_add(1, std::memory_order_acq_rel);
		RefreshTrackingModeFlags();
	}

	void AddShaderTargetBinding(
		ID3D12PipelineState* pipelineState,
		const std::string& modifiedShaderId,
		const std::string& shaderTargetName,
		uint64_t shaderTargetHash,
		ShaderTarget::ShaderType shaderTargetType,
		const PipelineOutputState& outputState)
	{
		if (!pipelineState || modifiedShaderId.empty() || shaderTargetName.empty())
			return;

		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		gPendingShaderTargetBindings[pipelineState] = {
			modifiedShaderId,
			shaderTargetName,
			shaderTargetHash,
			shaderTargetType,
			outputState};
	}

	//publish the completed binding map so recording threads never use a half-built map.
	void CommitShaderTargetBindingUpdate()
	{
		std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
		CommitShaderPatchBindingUpdateLocked();
		const ShaderTargetBindingMap& currentBindings = *gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		bool bindingsChanged = currentBindings.size() != gPendingShaderTargetBindings.size();

		if (!bindingsChanged)
		{
			for (const auto& pendingEntry : gPendingShaderTargetBindings)
			{
				const auto currentEntry = currentBindings.find(pendingEntry.first);

				if (currentEntry == currentBindings.end())
				{
					bindingsChanged = true;
					break;
				}

				const ShaderTargetBinding& pending = pendingEntry.second;
				const ShaderTargetBinding& current = currentEntry->second;
				const PipelineOutputState& pendingOutput = pending.outputState;
				const PipelineOutputState& currentOutput = current.outputState;

				const bool shaderIdentityChanged = pending.modifiedShaderId != current.modifiedShaderId || pending.name != current.name || pending.hash != current.hash || pending.type != current.type;

				const bool outputLayoutChanged = pendingOutput.renderTargetCount != currentOutput.renderTargetCount || pendingOutput.depthStencilFormat != currentOutput.depthStencilFormat || pendingOutput.sampleCount != currentOutput.sampleCount || pendingOutput.sampleQuality != currentOutput.sampleQuality;

				const bool renderTargetFormatsChanged = !std::equal(std::begin(pendingOutput.renderTargetFormats), std::end(pendingOutput.renderTargetFormats), std::begin(currentOutput.renderTargetFormats));

				if (shaderIdentityChanged || outputLayoutChanged || renderTargetFormatsChanged)
				{
					bindingsChanged = true;
					break;
				}
			}
		}

		//toggles and unrelated marker changes can republish an identical map. reuse its immutable snapshot.
		//this also keeps failed render-pass PSOs cached until something relevant actually changes.
		if (!bindingsChanged)
			return;

		RenderPassReplacement::InvalidateFailedPipelines();
		auto snapshot = std::make_unique<const ShaderTargetBindingMap>(gPendingShaderTargetBindings);
		const ShaderTargetBindingMap* snapshotPointer = snapshot.get();
		PushOwnedSnapshotLocked(gOwnedShaderTargetBindingSnapshots, std::move(snapshot));
		gPublishedShaderTargetBindings.store(snapshotPointer, std::memory_order_release);
		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		gHasExecutableRenderPassBinding.store(
			HasLinkedShaderTargetBinding(*configuration, *snapshotPointer),
			std::memory_order_release);
		gHasExecutableMipChainBinding.store(
			HasLinkedMipChainBinding(*configuration, *snapshotPointer),
			std::memory_order_release);
		RefreshExecutionTrackingFlags(*configuration, *snapshotPointer);
		RefreshPendingResourceSnapshots(*configuration, *snapshotPointer);

		//publish diagnostics only when bindings change, not on every draw or an identical refresh.
		ShaderInjectorIO::WriteToLogFile(StringHelper::Format("RenderPassRuntime->CommitShaderTargetBindingUpdate: bindings=%llu linked=%u graphicsBoundaries=%u computeBoundaries=%u trackingFlags=0x%X", static_cast<unsigned long long>(snapshotPointer->size()), static_cast<unsigned>(gHasExecutableRenderPassBinding.load(std::memory_order_relaxed)), gGraphicsExecutionBoundaryMask.load(std::memory_order_relaxed), gComputeExecutionBoundaryMask.load(std::memory_order_relaxed), gTrackingModeFlags.load(std::memory_order_relaxed)));
	}

	//drop the previous recording's state before the game starts filling this command list again.
	void NotifyCommandListTrackingHooksInstalled()
	{
		gCommandListTrackingHooksInstalled.store(true, std::memory_order_release);
		gTrackingEpoch.fetch_add(1, std::memory_order_acq_rel);
	}

	void ResetCommandList(ID3D12GraphicsCommandList* commandList, ID3D12PipelineState* initialPipelineState)
	{
		if (!IsTrackingRequired())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		state.trackingEpoch = gCommandListTrackingHooksInstalled.load(std::memory_order_acquire) ? gTrackingEpoch.load(std::memory_order_acquire) : 0;
		state.pipelineState = initialPipelineState;
		state.boundPipelineState = initialPipelineState;
		state.graphicsRootSignature = nullptr;
		state.computeRootSignature = nullptr;
		state.primitiveTopology = D3D_PRIMITIVE_TOPOLOGY_UNDEFINED;
		state.descriptorHeaps.clear();
		ResetRootBindings(state.graphicsRootBindings);
		ResetRootBindings(state.computeRootBindings);
		state.inputBindings.clear();
		state.outputBindings.clear();
		state.viewports.clear();
		state.scissorRectangles.clear();
		RefreshCommandListExecutionBoundaries(state);
	}

	void CompleteCommandListReset(ID3D12GraphicsCommandList* commandList, bool resetSucceeded)
	{
		if (resetSucceeded)
		{
			RenderPassTexturePool::ResetCommandListRecording(commandList);
			RenderPassMipChain::ResetCommandListRecording(commandList);
			ShaderResourceRuntime::ResetCommandList(commandList);
			RenderPassGPUProfiler::ResetCommandList(commandList);
		}
	}

	//remember the game's requested pipeline so injected passes can restore it later.
	void TrackPipelineState(ID3D12GraphicsCommandList* commandList, ID3D12PipelineState* pipelineState)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackPipelineState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (state.pipelineState == pipelineState)
			return;
		state.pipelineState = pipelineState;
		state.boundPipelineState = pipelineState;
		RefreshCommandListExecutionBoundaries(state);
	}

	void RecordShaderTargetUse(ID3D12PipelineState* pipelineState)
	{
		if (!pipelineState)
			return;

		const ShaderTargetBindingMap* shaderTargetBindings =
			gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		const auto binding = shaderTargetBindings->find(pipelineState);

		if (binding != shaderTargetBindings->end())
			DatabaseModifiedShaders::RecordVariantUse(binding->second.hash);
	}

	void TrackBoundPipelineState(ID3D12GraphicsCommandList* commandList, ID3D12PipelineState* pipelineState)
	{
		if (!IsTrackingRequired())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		if (state.boundPipelineState != pipelineState)
			state.boundPipelineState = pipelineState;
	}

	void TrackPrimitiveTopology(
		ID3D12GraphicsCommandList* commandList,
		D3D12_PRIMITIVE_TOPOLOGY primitiveTopology)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackGraphicsState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (state.primitiveTopology != primitiveTopology)
			state.primitiveTopology = primitiveTopology;
	}

	void TrackRootSignature(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		ID3D12RootSignature* rootSignature)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackGraphicsState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		ID3D12RootSignature** currentRootSignature = &state.graphicsRootSignature;
		if (computePipeline)
			currentRootSignature = &state.computeRootSignature;
		if (*currentRootSignature == rootSignature)
			return;

		*currentRootSignature = rootSignature;

		//early roots were captured before pass loading; compute layouts need the same lazy registration as graphics.
		HookD3D12::EnsureRenderPassRootSignatureRegistered(rootSignature);

		ResetRootBindings(RootBindings(state, computePipeline));
	}

	//record heap bounds here; later root-table handles are interpreted relative to these heaps.
	void TrackDescriptorHeaps(
		ID3D12GraphicsCommandList* commandList,
		UINT descriptorHeapCount,
		ID3D12DescriptorHeap* const* descriptorHeaps)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackDescriptorHeaps, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		bool heapsUnchanged = state.descriptorHeaps.size() == descriptorHeapCount;
		for (UINT heapIndex = 0; heapsUnchanged && heapIndex < descriptorHeapCount; ++heapIndex)
		{
			heapsUnchanged = descriptorHeaps &&
							 state.descriptorHeaps[heapIndex].heap == descriptorHeaps[heapIndex];
		}
		if (heapsUnchanged)
			return;

		state.descriptorHeaps.clear();
		state.descriptorHeaps.reserve(descriptorHeapCount);

		EnsureDescriptorIncrementSizes(commandList, state);

		for (UINT heapIndex = 0; heapIndex < descriptorHeapCount; ++heapIndex)
		{
			ID3D12DescriptorHeap* descriptorHeap = nullptr;
			if (descriptorHeaps)
				descriptorHeap = descriptorHeaps[heapIndex];
			if (!descriptorHeap)
				continue;

			DescriptorHeapState heap{};
			heap.heap = descriptorHeap;
			const D3D12_DESCRIPTOR_HEAP_DESC description = descriptorHeap->GetDesc();
			heap.type = description.Type;
			heap.descriptorCount = description.NumDescriptors;
			if (description.Type < D3D12_DESCRIPTOR_HEAP_TYPE_NUM_TYPES)
				heap.descriptorIncrementSize = state.descriptorIncrementSizes[description.Type];
			heap.cpuStart = descriptorHeap->GetCPUDescriptorHandleForHeapStart();
			if ((description.Flags & D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE) != 0)
				heap.gpuStart = descriptorHeap->GetGPUDescriptorHandleForHeapStart();
			RenderPassResourceRegistry::RegisterDescriptorHeap(
				descriptorHeap,
				heap.descriptorIncrementSize);

			state.descriptorHeaps.push_back(heap);
		}

		//rebinding a heap keeps its tables valid (e.g. only the sampler heap changed), and the game does not
		//set them again; drop only tables that point outside every heap now bound.
		for (std::vector<RootBindingState>* bindings : {&state.graphicsRootBindings, &state.computeRootBindings})
		{
			for (RootBindingState& binding : *bindings)
			{
				if (binding.type != RootBindingType::DescriptorTable)
					continue;
				const bool insideBoundHeap = std::any_of(state.descriptorHeaps.begin(), state.descriptorHeaps.end(), [&](const DescriptorHeapState& heap)
														 { return heap.gpuStart.ptr && binding.value >= heap.gpuStart.ptr &&
																  binding.value < heap.gpuStart.ptr + static_cast<uint64_t>(heap.descriptorCount) * heap.descriptorIncrementSize; });
				if (!insideBoundHeap)
				{
					binding.type = RootBindingType::None;
					binding.value = 0;
				}
			}
		}
	}

	//save the table handle the game bound at this root parameter for restoration and lookup.
	void TrackRootDescriptorTable(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		UINT rootParameterIndex,
		D3D12_GPU_DESCRIPTOR_HANDLE descriptorHandle)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackRootDescriptorTable, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		RootBindingState& binding = RootBindingAt(state, computePipeline, rootParameterIndex);
		if (binding.type == RootBindingType::DescriptorTable && binding.value == descriptorHandle.ptr)
			return;
		binding.type = RootBindingType::DescriptorTable;
		binding.value = descriptorHandle.ptr;
		binding.constants.clear();
	}

	void TrackRootDescriptor(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		const char* bindingType,
		UINT rootParameterIndex,
		D3D12_GPU_VIRTUAL_ADDRESS gpuAddress)
	{
		if (!IsTrackingRequired())
			return;

		RootBindingType rootBindingType = RootBindingType::ConstantBufferView;
		if (bindingType && bindingType[0] == 'S')
			rootBindingType = RootBindingType::ShaderResourceView;
		else if (bindingType && bindingType[0] == 'U')
			rootBindingType = RootBindingType::UnorderedAccessView;

		RootBindingState& binding = RootBindingAt(
			GetCommandListState(commandList),
			computePipeline,
			rootParameterIndex);
		if (binding.type == rootBindingType && binding.value == gpuAddress)
			return;
		binding.type = rootBindingType;
		binding.value = gpuAddress;
		binding.constants.clear();
	}

	void TrackRootConstants(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		UINT rootParameterIndex,
		UINT valueCount,
		const void* values,
		UINT destinationOffset)
	{
		if (!IsTrackingRequired())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		RootBindingState& binding = RootBindingAt(state, computePipeline, rootParameterIndex);
		if (binding.type != RootBindingType::Constants)
		{
			binding.type = RootBindingType::Constants;
			binding.value = 0;
			binding.constants.clear();
		}

		if (!values)
			return;

		if (destinationOffset > UINT_MAX - valueCount)
			return;
		const UINT capturedValueCount = valueCount;
		const size_t requiredSize = destinationOffset + capturedValueCount;
		const uint32_t* sourceValues = static_cast<const uint32_t*>(values);
		if (binding.constants.size() >= requiredSize &&
			std::equal(
				sourceValues,
				sourceValues + capturedValueCount,
				binding.constants.begin() + destinationOffset))
		{
			return;
		}
		if (binding.constants.size() < requiredSize)
			binding.constants.resize(requiredSize);

		std::copy(
			sourceValues,
			sourceValues + capturedValueCount,
			binding.constants.begin() + destinationOffset);
	}

	void TrackIndexBuffer(
		ID3D12GraphicsCommandList* commandList,
		const D3D12_INDEX_BUFFER_VIEW* view)
	{
		if (!IsTrackingRequired())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		auto bindingIterator = std::find_if(
			state.inputBindings.begin(),
			state.inputBindings.end(),
			[](const auto& binding)
			{ return binding.bindingType == "Index Buffer"; });
		if (!view || !view->BufferLocation)
		{
			if (bindingIterator != state.inputBindings.end())
				state.inputBindings.erase(bindingIterator);
			return;
		}

		if (bindingIterator != state.inputBindings.end())
		{
			const bool bindingUnchanged = bindingIterator->pipeline == "Graphics" &&
								  bindingIterator->gpuAddress == view->BufferLocation &&
								  bindingIterator->bufferSize == view->SizeInBytes &&
								  bindingIterator->resourceFormat == static_cast<uint32_t>(view->Format);
			if (bindingUnchanged)
				return;

			bindingIterator->pipeline = "Graphics";
			bindingIterator->gpuAddress = view->BufferLocation;
			bindingIterator->bufferSize = view->SizeInBytes;
			bindingIterator->resourceFormat = static_cast<uint32_t>(view->Format);
			return;
		}

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.pipeline = "Graphics";
		binding.bindingType = "Index Buffer";
		binding.gpuAddress = view->BufferLocation;
		binding.bufferSize = view->SizeInBytes;
		binding.resourceFormat = static_cast<uint32_t>(view->Format);
		state.inputBindings.push_back(std::move(binding));
	}

	void TrackVertexBuffers(
		ID3D12GraphicsCommandList* commandList,
		UINT startSlot,
		UINT viewCount,
		const D3D12_VERTEX_BUFFER_VIEW* views)
	{
		if (!IsTrackingRequired())
			return;

		CommandListRenderState& state = GetCommandListState(commandList);
		const uint64_t endSlot = static_cast<uint64_t>(startSlot) + viewCount;
		if (!views)
		{
			state.inputBindings.erase(
				std::remove_if(state.inputBindings.begin(), state.inputBindings.end(), [startSlot, endSlot](const auto& binding)
							   { return binding.bindingType == "Vertex Buffer" &&
									binding.shaderRegister >= startSlot &&
									binding.shaderRegister < endSlot; }),
				state.inputBindings.end());
			return;
		}
		for (UINT viewIndex = 0; viewIndex < viewCount; ++viewIndex)
		{
			const D3D12_VERTEX_BUFFER_VIEW& view = views[viewIndex];
			const UINT slot = startSlot + viewIndex;
			auto bindingIterator = std::find_if(
				state.inputBindings.begin(),
				state.inputBindings.end(),
				[slot](const auto& binding)
				{ return binding.bindingType == "Vertex Buffer" && binding.shaderRegister == slot; });

			if (!view.BufferLocation)
			{
				if (bindingIterator != state.inputBindings.end())
					state.inputBindings.erase(bindingIterator);
				continue;
			}

			if (bindingIterator != state.inputBindings.end())
			{
				const bool bindingUnchanged = bindingIterator->pipeline == "Graphics" &&
								  bindingIterator->gpuAddress == view.BufferLocation &&
								  bindingIterator->bufferSize == view.SizeInBytes &&
								  bindingIterator->structureByteStride == view.StrideInBytes;
				if (bindingUnchanged)
					continue;

				bindingIterator->pipeline = "Graphics";
				bindingIterator->gpuAddress = view.BufferLocation;
				bindingIterator->bufferSize = view.SizeInBytes;
				bindingIterator->structureByteStride = view.StrideInBytes;
				continue;
			}

			RenderPass::ResourceBindingDiagnostic binding{};
			binding.pipeline = "Graphics";
			binding.bindingType = "Vertex Buffer";
			binding.shaderRegister = slot;
			binding.gpuAddress = view.BufferLocation;
			binding.bufferSize = view.SizeInBytes;
			binding.structureByteStride = view.StrideInBytes;
			state.inputBindings.push_back(std::move(binding));
		}
	}

	//the OM binding can name each descriptor or give the start of one contiguous range.
	D3D12_CPU_DESCRIPTOR_HANDLE RenderTargetDescriptorAt(const D3D12_CPU_DESCRIPTOR_HANDLE* descriptors, UINT index, BOOL contiguous, UINT increment)
	{
		if (contiguous)
			return {descriptors[0].ptr + static_cast<SIZE_T>(index) * increment};
		return descriptors[index];
	}

	//capture render-target and depth bindings before a custom pass temporarily replaces them.
	void TrackRenderTargets(
		ID3D12GraphicsCommandList* commandList,
		UINT renderTargetCount,
		const D3D12_CPU_DESCRIPTOR_HANDLE* renderTargetDescriptors,
		BOOL descriptorsAreContiguous,
		const D3D12_CPU_DESCRIPTOR_HANDLE* depthStencilDescriptor)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackGraphicsState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		EnsureDescriptorIncrementSizes(commandList, state);
		UINT capturedRenderTargetCount = 0;
		if (renderTargetDescriptors)
			capturedRenderTargetCount = renderTargetCount;
		const bool hasDepthStencil = depthStencilDescriptor && depthStencilDescriptor->ptr;
		size_t expectedBindingCount = capturedRenderTargetCount;
		if (hasDepthStencil)
			++expectedBindingCount;
		bool outputsUnchanged = state.outputBindings.size() == expectedBindingCount;
		const UINT renderTargetIncrement = state.descriptorIncrementSizes[D3D12_DESCRIPTOR_HEAP_TYPE_RTV];
		for (UINT renderTargetIndex = 0;
			 outputsUnchanged && renderTargetIndex < capturedRenderTargetCount;
			 ++renderTargetIndex)
		{
			const D3D12_CPU_DESCRIPTOR_HANDLE descriptor = RenderTargetDescriptorAt(renderTargetDescriptors, renderTargetIndex, descriptorsAreContiguous, renderTargetIncrement);
			const RenderPass::ResourceBindingDiagnostic& binding = state.outputBindings[renderTargetIndex];
			outputsUnchanged = binding.bindingType == "RTV" &&
							   binding.cpuDescriptorHandle == descriptor.ptr &&
							   binding.descriptorIndex == renderTargetIndex;
		}
		if (outputsUnchanged && hasDepthStencil)
		{
			const RenderPass::ResourceBindingDiagnostic& binding = state.outputBindings.back();
			outputsUnchanged = binding.bindingType == "DSV" &&
							   binding.cpuDescriptorHandle == depthStencilDescriptor->ptr;
		}
		if (outputsUnchanged)
			return;

		state.outputBindings.resize(expectedBindingCount);

		for (UINT renderTargetIndex = 0; renderTargetIndex < capturedRenderTargetCount; ++renderTargetIndex)
		{
			D3D12_CPU_DESCRIPTOR_HANDLE descriptor = RenderTargetDescriptorAt(renderTargetDescriptors, renderTargetIndex, descriptorsAreContiguous, renderTargetIncrement);
			RenderPass::ResourceBindingDiagnostic& binding = state.outputBindings[renderTargetIndex];
			if (binding.bindingType != "RTV")
			{
				binding = {};
				binding.pipeline = "Graphics";
				binding.bindingType = "RTV";
			}
			binding.cpuDescriptorHandle = descriptor.ptr;
			binding.descriptorIndex = renderTargetIndex;
		}

		if (hasDepthStencil)
		{
			RenderPass::ResourceBindingDiagnostic& binding =
				state.outputBindings[capturedRenderTargetCount];
			if (binding.bindingType != "DSV")
			{
				binding = {};
				binding.pipeline = "Graphics";
				binding.bindingType = "DSV";
			}
			binding.cpuDescriptorHandle = depthStencilDescriptor->ptr;
			binding.descriptorIndex = 0;
		}
	}

	void TrackViewports(
		ID3D12GraphicsCommandList* commandList,
		UINT viewportCount,
		const D3D12_VIEWPORT* viewports)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackGraphicsState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (viewports && viewportCount == state.viewports.size() &&
			(viewportCount == 0 || std::memcmp(
									   viewports,
									   state.viewports.data(),
									   static_cast<size_t>(viewportCount) * sizeof(D3D12_VIEWPORT)) == 0))
		{
			return;
		}
		if (viewports && viewportCount)
			state.viewports.assign(viewports, viewports + viewportCount);
		else
			state.viewports.clear();
	}

	void TrackScissorRectangles(
		ID3D12GraphicsCommandList* commandList,
		UINT rectangleCount,
		const D3D12_RECT* rectangles)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::ScopedTimer timer(PerformanceMetrics::Timing::TrackGraphicsState, 64);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (rectangles && rectangleCount == state.scissorRectangles.size() &&
			(rectangleCount == 0 || std::memcmp(
										rectangles,
										state.scissorRectangles.data(),
										static_cast<size_t>(rectangleCount) * sizeof(D3D12_RECT)) == 0))
		{
			return;
		}
		if (rectangles && rectangleCount)
			state.scissorRectangles.assign(rectangles, rectangles + rectangleCount);
		else
			state.scissorRectangles.clear();
	}

	//patches only change the native root while hook tracking is suspended.
	//read the recorded arguments directly on each side of the draw to avoid copying heaps and constant arrays.
	void ReplayShaderPatchArguments(ID3D12GraphicsCommandList* commandList, const CommandListRenderState& state, bool computePipeline)
	{
		const auto& bindings = RootBindings(state, computePipeline);

		for (UINT index = 0; index < bindings.size(); ++index)
		{
			const auto& binding = bindings[index];

			switch (binding.type)
			{
			case RootBindingType::DescriptorTable:
				if (computePipeline)
					commandList->SetComputeRootDescriptorTable(index, {binding.value});
				else
					commandList->SetGraphicsRootDescriptorTable(index, {binding.value});
				break;

			case RootBindingType::ConstantBufferView:
				if (computePipeline)
					commandList->SetComputeRootConstantBufferView(index, binding.value);
				else
					commandList->SetGraphicsRootConstantBufferView(index, binding.value);
				break;

			case RootBindingType::ShaderResourceView:
				if (computePipeline)
					commandList->SetComputeRootShaderResourceView(index, binding.value);
				else
					commandList->SetGraphicsRootShaderResourceView(index, binding.value);
				break;

			case RootBindingType::UnorderedAccessView:
				if (computePipeline)
					commandList->SetComputeRootUnorderedAccessView(index, binding.value);
				else
					commandList->SetGraphicsRootUnorderedAccessView(index, binding.value);
				break;

			case RootBindingType::Constants:
				if (binding.constants.empty())
					break;

				if (computePipeline)
					commandList->SetComputeRoot32BitConstants(index, static_cast<UINT>(binding.constants.size()), binding.constants.data(), 0);
				else
					commandList->SetGraphicsRoot32BitConstants(index, static_cast<UINT>(binding.constants.size()), binding.constants.data(), 0);
				break;

			case RootBindingType::None:
				break;
			}
		}
	}

	//bind a texture shader patch for the following game draw or dispatch, like a replacement pass.
	//on failure the game's own pipeline and bindings stay in place for this call.
	void RecordShaderPatchBoundary(
		ID3D12GraphicsCommandList* commandList,
		CommandListRenderState& state,
		bool computePipeline,
		bool indirectWritesRootArguments)
	{
		const ShaderPatchBindingMap* shaderPatchBindings =
			gPublishedShaderPatchBindings.load(std::memory_order_acquire);
		const auto shaderPatchIt = shaderPatchBindings->find(state.pipelineState);
		if (shaderPatchIt == shaderPatchBindings->end())
			return;
		if (shaderPatchIt->second->computePipeline != computePipeline)
			return;

		//indirect command signatures that write root arguments are laid out for the game's root.
		if (indirectWritesRootArguments)
			return;

		//a recording that began before its root arguments were tracked could not be replayed; the next one will.
		if (!state.trackingEpoch || state.trackingEpoch != gTrackingEpoch.load(std::memory_order_acquire) ||
			!(computePipeline ? state.computeRootSignature : state.graphicsRootSignature))
			return;

		const ShaderPatchBinding& binding = *shaderPatchIt->second;
		//report each distinct reason once per pipeline; a transient failure must not hide a later one.
		const auto reportSkipped = [&](const std::string& reason)
		{
			static std::mutex reportedMutex;
			static std::unordered_set<std::string> reported;
			{
				std::lock_guard<std::mutex> lock(reportedMutex);
				if (!reported.insert(StringHelper::PointerToString(state.pipelineState) + reason).second)
					return;
			}
			ShaderInjectorIO::WriteToLogFileWarning(StringHelper::Format("RenderPassRuntime->RecordShaderPatchBoundary: texture patch skipped for PSO %p: %s", state.pipelineState, reason.c_str()));
		};

		//patches only use textures ShaderResourceRuntime has loaded; the original draws until they are.
		thread_local std::vector<D3D12_CPU_DESCRIPTOR_HANDLE> shaderResourceViews;
		shaderResourceViews.resize(binding.textures.size());
		for (size_t textureIndex = 0; textureIndex < binding.textures.size(); ++textureIndex)
		{
			if (!ShaderResourceRuntime::FindTextureShaderResourceView(binding.adapterLuid, binding.textures[textureIndex], shaderResourceViews[textureIndex]))
			{
				reportSkipped("texture " + binding.textures[textureIndex] + " is not loaded");
				return;
			}
		}

		//the added table lives in the tail of the game's bound heap, so the game's tables stay valid as-is.
		ID3D12DescriptorHeap* resourceHeap = nullptr;
		for (const DescriptorHeapState& heap : state.descriptorHeaps)
		{
			if (heap.type == D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV)
				resourceHeap = heap.heap;
		}

		D3D12_GPU_DESCRIPTOR_HANDLE addedTable{};
		if (!resourceHeap)
		{
			reportSkipped("no CBV/SRV/UAV heap is bound");
			return;
		}
		if (!ShaderResourceRuntime::GetOrCreateReservedTable(resourceHeap, shaderResourceViews, addedTable))
		{
			reportSkipped("the bound descriptor heap has no free texture-patch reserve (created before recipes loaded, or full)");
			return;
		}

		//a root-signature change drops every root argument, so the game's are replayed on the expanded root.
		HookD3D12::ScopedRenderPassInjection injectionScope;
		if (computePipeline)
		{
			commandList->SetComputeRootSignature(binding.rootSignature);
			ReplayShaderPatchArguments(commandList, state, true);
			commandList->SetComputeRootDescriptorTable(binding.appendedTableIndex, addedTable);
		}
		else
		{
			commandList->SetGraphicsRootSignature(binding.rootSignature);
			ReplayShaderPatchArguments(commandList, state, false);
			commandList->SetGraphicsRootDescriptorTable(binding.appendedTableIndex, addedTable);
		}
		//the hook returns early inside the injection scope, so record this bind here; recording it first
		//keeps a retire that raced the binding lookup from releasing the pipeline before the bind.
		HookD3D12::RecordReplacementBinding(binding.pipelineState, commandList);
		commandList->SetPipelineState(binding.pipelineState);

		state.replacementPassActive = true;
		state.shaderPatchActive = true;
	}

	//put the game's root signature and arguments back after a texture-patched draw or dispatch.
	void RestoreShaderPatchRoot(ID3D12GraphicsCommandList* commandList, CommandListRenderState& state, bool computePipeline)
	{
		if (!state.shaderPatchActive)
			return;

		state.shaderPatchActive = false;
		if (computePipeline)
			commandList->SetComputeRootSignature(state.computeRootSignature);
		else
			commandList->SetGraphicsRootSignature(state.graphicsRootSignature);
		ReplayShaderPatchArguments(commandList, state, computePipeline);
	}

	//match this draw or dispatch against the published graph and record eligible passes.
	void RecordExecutionBoundary(
		ID3D12GraphicsCommandList* commandList,
		bool computePipeline,
		ExecutionBoundary boundary,
		const char* operationName,
		UINT originalThreadGroupCountX,
		UINT originalThreadGroupCountY,
		UINT originalThreadGroupCountZ,
		bool indirectExecution,
		bool indirectWritesRootArguments)
	{
		if (!IsTrackingRequired())
			return;
		PerformanceMetrics::Increment(PerformanceMetrics::Counter::ExecutionBoundaryRecorded);
		//thousands of calls a frame, so most only count; the report scales the total up from the sampled ones.
		PerformanceMetrics::ScopedTimer boundaryTimer(
			PerformanceMetrics::Timing::RecordExecutionBoundary, 16);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (!state.pipelineState)
			return;

		const ShaderTargetBindingMap* shaderTargetBindings =
			gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		const auto targetIt = shaderTargetBindings->find(state.pipelineState);
		if (targetIt == shaderTargetBindings->end())
		{
			if (boundary == ExecutionBoundary::Before)
				RecordShaderPatchBoundary(commandList, state, computePipeline, indirectWritesRootArguments);
			return;
		}

		//a recording reset while tracking was off can still hold another recording's render targets; the
		//preview transitions them as RENDER_TARGET, so it only trusts lists tracked since their Reset.
		const bool debugRenderTargetsTracked =
			state.trackingEpoch != 0 && state.trackingEpoch == gTrackingEpoch.load(std::memory_order_acquire);
		if (boundary == ExecutionBoundary::After && !computePipeline &&
			gDebugCaptureGraphicsBoundaryMask.load(std::memory_order_relaxed))
		{
			//crop the preview to the view the game drew: its viewport inside the (full-size) render target.
			RenderPass::ActiveViewRegion targetRegion{};
			uint32_t targetWidth = 0;
			uint32_t targetHeight = 0;
			if (!state.viewports.empty() && ResolveBoundRenderTargetExtent(state, targetWidth, targetHeight))
			{
				const D3D12_VIEWPORT& viewport = state.viewports.front();
				targetRegion.fractionX = (std::min)(1.0f, ((std::max)(0.0f, viewport.TopLeftX) + viewport.Width) / static_cast<float>(targetWidth));
				targetRegion.fractionY = (std::min)(1.0f, ((std::max)(0.0f, viewport.TopLeftY) + viewport.Height) / static_cast<float>(targetHeight));
			}
			DebugTextureCapture::CaptureShaderTargetOutput(
				commandList, targetIt->second, debugRenderTargetsTracked ? state.outputBindings : gNoTrackedOutputBindings,
				targetRegion);
		}

		//render passes keep their graphics-only ExecuteIndirect boundary; compute indirect is for patches.
		if (indirectExecution && computePipeline)
			return;

		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		const ModifiedShaderExecutionPlan* executionPlan =
			FindModifiedShaderExecutionPlan(*configuration, targetIt->second);
		size_t boundaryIndex = 0;
		if (boundary == ExecutionBoundary::After)
			boundaryIndex = 1;
		if (!executionPlan || executionPlan->executionOrders[boundaryIndex].empty())
		{
			//replacement shaders with no graph before their draw were invisible to the GPU profiler, so their cost
			//(often the largest in a preset) could only be estimated by toggling them and comparing FPS.
			if (boundary == ExecutionBoundary::Before)
			{
				LogShaderTargetBindingsOnce(state, computePipeline, targetIt->second.name, operationName);
				RenderPassGPUProfiler::BeginStandaloneTargetDraw(commandList, targetIt->second.name);
			}
			return;
		}
		const char* operationDisplayName = "Unknown";
		if (operationName)
			operationDisplayName = operationName;
		const std::vector<const RenderPass::RenderPassDisk*>& executionOrder =
			executionPlan->executionOrders[boundaryIndex];
		const RequiredGameInput* unavailableInput = nullptr;
		std::string unavailableInputError;

		if (!RequiredGameInputsAreAvailable(
				executionPlan->requiredGameInputs[boundaryIndex],
				state,
				computePipeline,
				unavailableInput,
				unavailableInputError))
		{
			//a blocked graph used to disappear before any diagnostic counters were updated.
			//count every skipped pass, but report only once per configuration to avoid noisy PSO variants.
			for (const RenderPass::RenderPassDisk* blockedPass : executionOrder)
			{
				const size_t blockedPassIndex = static_cast<size_t>(blockedPass - configuration->renderPasses.data());
				RuntimeCounters& counters = *configuration->runtimeCounters[blockedPassIndex];
				counters.triggerCount.fetch_add(1, std::memory_order_relaxed);
				const bool firstBlockedInput = counters.blockedInputCount.fetch_add(1, std::memory_order_relaxed) == 0;

				if (!firstBlockedInput)
					continue;

				counters.lastExecutionResult.store(3, std::memory_order_relaxed);

				const std::string& sourcePassName = unavailableInput->renderPass->name;
				const std::string executionError = "Required game input for " + sourcePassName + ": " + unavailableInputError;

				{
					std::lock_guard<std::mutex> diagnosticsLock(gDiagnosticsMutex);
					RenderPass::RuntimeDiagnostics& diagnostics = gDiagnosticsByRenderPassId[blockedPass->id];
					diagnostics.lastExecutionError = executionError;
					diagnostics.lastModifiedShaderId = targetIt->second.modifiedShaderId;
					diagnostics.lastShaderTargetName = targetIt->second.name;
				}

				ShaderInjectorIO::WriteToLogFileWarning(StringHelper::Format("RenderPassRuntime->RecordExecutionBoundary: blocked pass=%s target=%s requestedPSO=%p sourcePass=%s reason=%s", blockedPass->name.c_str(), targetIt->second.name.c_str(), state.pipelineState, sourcePassName.c_str(), unavailableInputError.c_str()));
			}

			return;
		}
		//declared first so it is destroyed last: its boundary timing then also covers the binding batch's
		//deferred restore, which runs in the batch destructor.
		RenderPassGPUProfiler::ScopedExecutionSample executionSample(commandList, targetIt->second.modifiedShaderId, boundary == ExecutionBoundary::After);
		executionSample.BeginBoundary(targetIt->second.modifiedShaderId, boundary == ExecutionBoundary::After);

		if (Globals::gDebugBoundaryDrain.load(std::memory_order_relaxed))
		{
			HookD3D12::ScopedRenderPassInjection injectionScope;
			D3D12_RESOURCE_BARRIER drainBarrier{};
			drainBarrier.Type = D3D12_RESOURCE_BARRIER_TYPE_UAV;
			commandList->ResourceBarrier(1, &drainBarrier);
		}

		//the game's PSO and the side of its draw identify this graph; the pool uses repeats to find frame boundaries.
		const uint64_t graphKey = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(state.pipelineState)) + boundaryIndex;
		RenderPassTexturePool::ScopedInputTextureOverrides inputTextureOverrides(commandList, graphKey);

		ShaderResourceRuntime::ScopedResourceBindingBatch shaderResourceBindingBatch(commandList);

		thread_local std::vector<RenderPassMipChain::ExecutionResult> mipChainResults;
		mipChainResults.clear();
		thread_local std::unordered_set<std::string> unavailableRuntimeResources;
		unavailableRuntimeResources.clear();
		bool mipChainsPrepared = false;
		RenderPassTexturePool::ReferenceExtent runtimeTextureReference{};
		bool runtimeTextureReferenceBuilt = false;
		bool shaderResourceStateBuilt = false;
		bool fullscreenGraphicsStateBuilt = false;
		const auto captureShaderResourceState = [&]
		{
			if (!shaderResourceStateBuilt)
			{
				BuildShaderResourceState(state, computePipeline, gShaderResourceState);
				BuildShaderResourceState(state, !computePipeline, gOppositeShaderResourceState);
				shaderResourceStateBuilt = true;
			}
		};
		const auto captureFullscreenGraphicsState = [&]
		{
			if (!fullscreenGraphicsStateBuilt)
			{
				BuildMipChainGraphicsState(state, gFullscreenGraphicsState);
				fullscreenGraphicsStateBuilt = true;
			}
		};
		//resolve one reference size and active region per graph execution, so every pass in it agrees on texture
		//sizes even when the view reaches a new maximum mid-graph. compute coverage assumes the passes share the
		//game shader's thread-group size, as the dispatch-sized reference always has.
		uint32_t anchorThreadGroupSizeX = 1;
		uint32_t anchorThreadGroupSizeY = 1;
		if (computePipeline)
		{
			for (const RenderPass::RenderPassDisk* renderPassPointer : executionOrder)
			{
				if (RenderPass::ResolveExecutionMode(*renderPassPointer) != RenderPass::ExecutionMode::Compute)
					continue;
				anchorThreadGroupSizeX = renderPassPointer->dispatch.threadGroupSizeX;
				anchorThreadGroupSizeY = renderPassPointer->dispatch.threadGroupSizeY;
				break;
			}
		}
		AnchorView anchorView{};
		if (executionPlan->hasRuntimeResources)
			anchorView = ResolveAnchorView(
				state,
				computePipeline,
				originalThreadGroupCountX,
				originalThreadGroupCountY,
				anchorThreadGroupSizeX,
				anchorThreadGroupSizeY,
				executionOrder.front(),
				executionPlan->anchorExtent,
				targetIt->second.modifiedShaderId);
		for (const RenderPass::RenderPassDisk* renderPassPointer : executionOrder)
		{
			const RenderPass::RenderPassDisk& renderPass = *renderPassPointer;
			const RenderPass::PassOperation passOperation = RenderPass::ResolvePassOperation(renderPass);

			//measure the whole injected operation, including copies, descriptor switches, and barriers.
			RenderPassGPUProfiler::ScopedPassTiming passTiming(commandList, renderPass.name);

			if (passOperation == RenderPass::PassOperation::MipChain)
			{
				//mip generation manages its own root signature and heaps; finish the preceding binding batch first.
				HookD3D12::ScopedRenderPassInjection injectionScope;

				ShaderResourceRuntime::RestoreResourcesImmediately(commandList);
			}
			const ResolvedEventBinding* resolvedEvent =
				FindResolvedEventBinding(*configuration, renderPass);
			if (!resolvedEvent)
			{
				continue;
			}

			bool executionAttempted = false;
			bool executionSucceeded = false;
			std::string executionError;
			const RenderPass::LogicalResourceBindingDisk* mipRuntimeSource =
				RenderPass::FindMipChainRuntimeSource(renderPass);
			RenderPassTexturePool::TextureView generatedMipTexture;
			bool dependenciesReady = true;
			for (const RenderPass::LogicalResourceBindingDisk& input : renderPass.inputs)
			{
				if (input.origin != ShaderResource::ResourceOrigin::Runtime || input.optional ||
					input.temporalView == ShaderResource::TemporalView::Previous ||
					input.resourceId.empty() ||
					unavailableRuntimeResources.find(input.resourceId) == unavailableRuntimeResources.end())
				{
					continue;
				}

				dependenciesReady = false;
				executionError = "A required runtime texture was not produced during this execution: " +
								 input.resourceId;
				break;
			}
			if (dependenciesReady)
			{
				for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
				{
					if (!definition.reuseFromResourceId.empty() &&
						unavailableRuntimeResources.find(definition.reuseFromResourceId) != unavailableRuntimeResources.end())
					{
						dependenciesReady = false;
						executionError = "The texture selected for reuse was not produced: " + definition.reuseFromResourceId;
						break;
					}
				}
			}
			if (!runtimeTextureReferenceBuilt && !renderPass.runtimeResources.empty() &&
				passOperation != RenderPass::PassOperation::Copy &&
				passOperation != RenderPass::PassOperation::TemporalHistory)
			{
				runtimeTextureReference = BuildRuntimeTextureReferenceExtent(state, targetIt->second.outputState);
				//the anchor's full-resolution size, not this frame's viewport or dispatch: those shrink with dynamic
				//resolution and would reallocate (and clear the history of) every relative texture on each change.
				if (anchorView.referenceWidth && anchorView.referenceHeight)
				{
					runtimeTextureReference.width = anchorView.referenceWidth;
					runtimeTextureReference.height = anchorView.referenceHeight;
				}
				runtimeTextureReferenceBuilt = true;
			}
			RenderPassTexturePool::ReferenceExtent passTextureReference = runtimeTextureReference;

			const RenderPass::LogicalResourceBindingDisk* copySourceBinding = nullptr;
			RenderPassTexturePool::TextureView copySourceTexture;
			bool copySourceReady = dependenciesReady;
			if (dependenciesReady &&
				(passOperation == RenderPass::PassOperation::Copy ||
				 passOperation == RenderPass::PassOperation::TemporalHistory))
			{
				copySourceBinding = FindCopyInput(renderPass);
				if (!copySourceBinding)
				{
					copySourceReady = false;
					executionError = "Render Pass has no copy source binding.";
				}
				else if (copySourceBinding->origin == ShaderResource::ResourceOrigin::Game)
				{
					copySourceReady = ResolveGameTexture(
						renderPass,
						*copySourceBinding,
						state,
						computePipeline,
						copySourceTexture,
						executionError);
				}
				else
				{
					copySourceReady = ResolveRuntimeTexture(
						copySourceBinding,
						copySourceTexture,
						executionError,
						"copy source",
						true);
				}
				if (copySourceReady)
					passTextureReference = BuildTextureReference(copySourceTexture);
			}

			//a runtime mip chain writes only its generated MipChain texture; textures it still declares as
			//outputs (older pass files carry a full-resolution "Texture1") are never read, so allocating them
			//only costs VRAM.
			const bool runtimeResourcesReady = dependenciesReady && copySourceReady &&
											   (renderPass.runtimeResources.empty() || mipRuntimeSource ||
												RenderPassTexturePool::EnsurePassResources(
													renderPass,
													commandList,
													passTextureReference,
													executionError));
			RenderPass::ExecutionMode expectedExecutionMode = RenderPass::ExecutionMode::FullscreenPixel;
			if (computePipeline)
				expectedExecutionMode = RenderPass::ExecutionMode::Compute;
			if (!runtimeResourcesReady)
			{
				executionAttempted = true;
			}
			else if (mipRuntimeSource && RenderPass::ResolveExecutionMode(renderPass) == expectedExecutionMode)
			{
				executionAttempted = true;
				RenderPassTexturePool::TextureView sourceTexture;
				if (ResolveRuntimeTexture(mipRuntimeSource, sourceTexture, executionError, "mip source", true))
				{
					captureShaderResourceState();
					if (!computePipeline)
						captureFullscreenGraphicsState();
					PerformanceMetrics::ScopedTimer prepareTimer(PerformanceMetrics::Timing::PrepareMipChains);
					RenderPassMipChain::GraphicsStateSnapshot* sourceState = &gFullscreenGraphicsState;
					if (computePipeline)
						sourceState = &gShaderResourceState;
					//a runtime source follows this anchor's reference size, so its covered part is the active region.
					RenderPass::ActiveViewRegion mipRegion{};
					if (RuntimeResourceFollowsActiveRegion(*configuration, mipRuntimeSource->resourceId))
						mipRegion = anchorView.activeRegion;
					executionSucceeded = RenderPassMipChain::GenerateRuntimeMipChain(
						renderPass,
						commandList,
						sourceTexture,
						*sourceState,
						gOppositeShaderResourceState,
						computePipeline,
						generatedMipTexture,
						executionError,
						mipRegion);
				}
				PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassAttempted);
				if (executionSucceeded)
					PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassSucceeded);
				else
					PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassFailed);
			}
			else if (passOperation == RenderPass::PassOperation::MipChain && !mipRuntimeSource && RenderPass::ResolveExecutionMode(renderPass) == expectedExecutionMode)
			{
				if (!mipChainsPrepared)
				{
					{
						PerformanceMetrics::ScopedTimer buildStateTimer(
							PerformanceMetrics::Timing::BuildMipGraphicsState);
						if (computePipeline)
							BuildShaderResourceState(state, true, gMipChainGraphicsState);
						else
							BuildMipChainGraphicsState(state, gMipChainGraphicsState);
					}
					{
						PerformanceMetrics::ScopedTimer prepareTimer(
							PerformanceMetrics::Timing::PrepareMipChains);
						RenderPassMipChain::PrepareForTargetDraw(
							executionPlan->mipChainOrders[boundaryIndex],
							commandList,
							gMipChainGraphicsState,
							computePipeline,
							mipChainResults);
					}
					gPendingMipRestore = std::any_of(
						mipChainResults.begin(),
						mipChainResults.end(),
						[](const auto& result)
						{ return result.succeeded; });
					gPendingMipRestoreCommandList = nullptr;
					if (gPendingMipRestore)
						gPendingMipRestoreCommandList = commandList;
					mipChainsPrepared = true;
				}

				const auto resultIt = std::find_if(mipChainResults.begin(), mipChainResults.end(), [&](const auto& result)
												   { return result.renderPass == &renderPass; });
				if (resultIt != mipChainResults.end())
				{
					executionAttempted = resultIt->attempted;
					executionSucceeded = resultIt->succeeded;
					executionError = resultIt->error;
					PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassAttempted);
					if (executionSucceeded)
						PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassSucceeded);
					else
						PerformanceMetrics::Increment(PerformanceMetrics::Counter::MipPassFailed);
				}
			}
			else if (passOperation == RenderPass::PassOperation::Copy ||
					 passOperation == RenderPass::PassOperation::TemporalHistory)
			{
				executionAttempted = true;
				RenderPassTexturePool::TextureView destinationTexture;
				if (ResolveRuntimeTexture(
						FindRuntimeOutput(renderPass, RenderPass::ResourceAccess::CopyDestination),
						destinationTexture,
						executionError,
						"copy destination"))
				{
					executionSucceeded = RenderPassExecutor::ExecuteTextureCopy(
						commandList,
						copySourceTexture,
						destinationTexture,
						executionError);
				}
			}
			else if (RenderPass::IsReplacementPass(renderPass.type) &&
					 RenderPass::HasCompiledShaders(renderPass) &&
					 ((computePipeline && renderPass.type == RenderPass::RenderPassType::ReplacementComputeShader) ||
					  (!computePipeline && renderPass.type == RenderPass::RenderPassType::ReplacementPixelShader)))
			{
				PerformanceMetrics::Increment(PerformanceMetrics::Counter::ReplacementPassAttempted);
				executionAttempted = true;
				if (state.replacementPassActive)
				{
					HookD3D12::ScopedRenderPassInjection injectionScope;
					commandList->SetPipelineState(state.boundPipelineState);
					ShaderResourceRuntime::RestoreResources(commandList);
					state.replacementPassActive = false;
				}
				captureShaderResourceState();
				bool shaderResourcesBound = false;
				{
					//injected descriptor heaps and root tables are temporary.
					//keep the mirrored game bindings so later passes restore the original state.
					HookD3D12::ScopedRenderPassInjection injectionScope;
					shaderResourcesBound = ShaderResourceRuntime::BindResources(
						renderPass,
						commandList,
						gShaderResourceState,
						gOppositeShaderResourceState,
						computePipeline,
						executionError);
				}
				if (!shaderResourcesBound)
				{
					executionSucceeded = false;
				}
				else
				{
					PerformanceMetrics::ScopedTimer replacementTimer(
						PerformanceMetrics::Timing::ResolveReplacementPipeline);
					ID3D12PipelineState* replacementPipeline = RenderPassReplacement::GetOrCreatePipeline(
						renderPass,
						state.pipelineState,
						targetIt->second,
						executionError);
					if (replacementPipeline)
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						commandList->SetPipelineState(replacementPipeline);
						state.replacementPassActive = true;
						executionSucceeded = true;
						PerformanceMetrics::Increment(PerformanceMetrics::Counter::ReplacementPassSucceeded);
					}
					else
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						ShaderResourceRuntime::RestoreResources(commandList);
					}
				}
			}
			else if ((renderPass.type == RenderPass::RenderPassType::Custom ||
					  renderPass.type == RenderPass::RenderPassType::DownsampleUpsample) &&
					 RenderPass::ResolveExecutionMode(renderPass) == RenderPass::ExecutionMode::Compute &&
					 (passOperation == RenderPass::PassOperation::Custom ||
					  passOperation == RenderPass::PassOperation::Downsample ||
					  passOperation == RenderPass::PassOperation::UpsampleChain ||
					  passOperation == RenderPass::PassOperation::DownsampleUpsample) &&
					 RenderPass::HasCompiledShaders(renderPass))
			{
				PerformanceMetrics::Increment(PerformanceMetrics::Counter::CustomPassAttempted);
				executionAttempted = true;
				captureShaderResourceState();

				thread_local RenderPassMipChain::GraphicsStateSnapshot graphicsComputeState;
				const RenderPassMipChain::GraphicsStateSnapshot* computeResourceState = &gShaderResourceState;
				const RenderPassMipChain::GraphicsStateSnapshot* oppositeComputeResourceState = &gOppositeShaderResourceState;
				ID3D12PipelineState* graphicsComputePipelineState = nullptr;
				bool computeStateReady = true;

				if (!computePipeline)
				{
					HookD3D12::ScopedRenderPassInjection injectionScope;
					ShaderResourceRuntime::RestoreResourcesImmediately(commandList);
					computeStateReady = RenderPassExecutor::PrepareGraphicsComputeState(renderPass, commandList, gShaderResourceState, graphicsComputeState, graphicsComputePipelineState, executionError);
					computeResourceState = &graphicsComputeState;
					oppositeComputeResourceState = &gShaderResourceState;

					if (computeStateReady)
						commandList->SetComputeRootSignature(graphicsComputeState.rootSignature);
				}

				thread_local std::vector<RenderPassTexturePool::TextureView> unorderedAccessOutputs;
				unorderedAccessOutputs.clear();
				if (!computeStateReady)
				{
					executionSucceeded = false;
				}
				else if (passOperation == RenderPass::PassOperation::UpsampleChain ||
						 passOperation == RenderPass::PassOperation::DownsampleUpsample)
				{
					const RenderPass::LogicalResourceBindingDisk* sourceBinding =
						FindRuntimeInput(renderPass, RenderPass::ResourceAccess::ShaderResource);
					const RenderPass::LogicalResourceBindingDisk* destinationBinding =
						FindRuntimeOutput(renderPass, RenderPass::ResourceAccess::UnorderedAccess);
					RenderPassTexturePool::TextureView sourceTexture;
					RenderPassTexturePool::TextureView destinationTexture;
					thread_local std::vector<RenderPassTexturePool::TextureView> stageTargets;
					stageTargets.clear();
					bool stagesReady = false;
					if (ResolveRuntimeTexture(sourceBinding, sourceTexture, executionError, "chain source", true) &&
						ResolveRuntimeTexture(destinationBinding, destinationTexture, executionError, "chain destination"))
					{
						if (passOperation == RenderPass::PassOperation::DownsampleUpsample)
							stagesReady = RenderPassTexturePool::EnsureDownsampleUpsampleStages(
								renderPass, commandList, sourceTexture, destinationTexture, true, stageTargets, executionError);
						else
							stagesReady = RenderPassTexturePool::EnsureUpsampleChainStages(
								renderPass, commandList, sourceTexture, destinationTexture, true, stageTargets, executionError);
					}
					if (stagesReady)
					{
						std::vector<RenderPassRuntime::DownsampleUpsampleStage> stagePlan;
						RenderPass::RenderPassDisk upsamplePass;
						if (passOperation == RenderPass::PassOperation::DownsampleUpsample)
						{
							RenderPassRuntime::BuildDownsampleUpsampleStagePlan(sourceTexture.description.width, sourceTexture.description.height, renderPass.chainDownsampleFactor, stagePlan);
							upsamplePass = RenderPass::CreateUpsampleStagePass(renderPass);
						}
						executionSucceeded = true;
						RenderPassTexturePool::TextureView stageSource = sourceTexture;
						thread_local RenderPassMipChain::GraphicsStateSnapshot upsampleComputeState;
						ID3D12PipelineState* upsampleGraphicsComputePipelineState = nullptr;
						bool upsampleComputeStateReady = false;
						for (size_t stageIndex = 0; stageIndex < stageTargets.size(); ++stageIndex)
						{
							const RenderPassTexturePool::TextureView& stageTarget = stageTargets[stageIndex];
							const bool upsampleStage = passOperation == RenderPass::PassOperation::UpsampleChain ||
								(passOperation == RenderPass::PassOperation::DownsampleUpsample && stagePlan[stageIndex].upsample);
							const RenderPass::RenderPassDisk* stagePass = &renderPass;
							if (upsampleStage && passOperation == RenderPass::PassOperation::DownsampleUpsample)
								stagePass = &upsamplePass;
							const RenderPassMipChain::GraphicsStateSnapshot* stageComputeResourceState = computeResourceState;
							const RenderPassMipChain::GraphicsStateSnapshot* stageOppositeComputeResourceState = oppositeComputeResourceState;
							ID3D12PipelineState* computePipelineState = graphicsComputePipelineState;
							if (computePipeline)
								computePipelineState = RenderPassReplacement::GetOrCreatePipeline(*stagePass, state.pipelineState, targetIt->second, executionError);
							else if (upsampleStage && passOperation == RenderPass::PassOperation::DownsampleUpsample)
							{
								if (!upsampleComputeStateReady)
								{
									HookD3D12::ScopedRenderPassInjection injectionScope;
									ShaderResourceRuntime::RestoreResourcesImmediately(commandList);
									upsampleComputeStateReady = RenderPassExecutor::PrepareGraphicsComputeState(
										*stagePass, commandList, gShaderResourceState, upsampleComputeState,
										upsampleGraphicsComputePipelineState, executionError);
									if (upsampleComputeStateReady)
										commandList->SetComputeRootSignature(upsampleComputeState.rootSignature);
								}
								stageComputeResourceState = &upsampleComputeState;
								stageOppositeComputeResourceState = &gShaderResourceState;
								computePipelineState = upsampleGraphicsComputePipelineState;
							}
							const ShaderResourceRuntime::RuntimeTextureBindingOverride textureOverride{
								sourceBinding->resourceId,
								stageSource.shaderResourceView,
								destinationBinding->resourceId,
								stageTarget.unorderedAccessView};
							bool resourcesBound = false;
							{
								HookD3D12::ScopedRenderPassInjection injectionScope;
								if (computePipelineState)
									resourcesBound = ShaderResourceRuntime::BindResources(
										*stagePass, commandList, *stageComputeResourceState,
										*stageOppositeComputeResourceState, true, executionError, &textureOverride);
							}
							unorderedAccessOutputs.assign(1, stageTarget);
							UINT threadGroupCountX = 0;
							UINT threadGroupCountY = 0;
							UINT threadGroupCountZ = 0;
							if (resourcesBound && ResolveComputeDispatch(
													  *stagePass,
													  originalThreadGroupCountX,
													  originalThreadGroupCountY,
													  originalThreadGroupCountZ,
													  unorderedAccessOutputs,
													  RenderPass::ActiveViewRegion{},
													  threadGroupCountX,
													  threadGroupCountY,
													  threadGroupCountZ,
													  executionError))
							{
								executionSucceeded = RenderPassExecutor::ExecuteCompute(
									*stagePass,
									commandList,
									computePipelineState,
									state.boundPipelineState,
									threadGroupCountX,
									threadGroupCountY,
									threadGroupCountZ,
									unorderedAccessOutputs,
									executionError);
							}
							else
							{
								executionSucceeded = false;
							}
							{
								HookD3D12::ScopedRenderPassInjection injectionScope;
								ShaderResourceRuntime::RestoreResources(commandList);
							}
							if (!executionSucceeded)
								break;
							stageSource = stageTarget;
						}
					}
				}
				else
				{
					for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
					{
						if (output.origin != ShaderResource::ResourceOrigin::Runtime ||
							output.access != RenderPass::ResourceAccess::UnorderedAccess)
							continue;
						RenderPassTexturePool::TextureView texture;
						if (!RenderPassTexturePool::GetTexture(output.resourceId, output.temporalView, texture) ||
							!texture.unorderedAccessView.ptr)
						{
							if (output.optional)
								continue;
							executionError = "Runtime unordered-access output is unavailable: " + output.resourceId;
							break;
						}
						const bool duplicate = std::any_of(
							unorderedAccessOutputs.begin(),
							unorderedAccessOutputs.end(),
							[&](const auto& existing)
							{ return existing.resource.Get() == texture.resource.Get(); });
						if (!duplicate)
							unorderedAccessOutputs.push_back(std::move(texture));
					}

					bool shaderResourcesBound = false;
					if (executionError.empty())
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						shaderResourcesBound = ShaderResourceRuntime::BindResources(
							renderPass,
							commandList,
							*computeResourceState,
							*oppositeComputeResourceState,
							true,
							executionError);
					}

					ID3D12PipelineState* computePipelineState = graphicsComputePipelineState;
					if (shaderResourcesBound && computePipeline)
						computePipelineState = RenderPassReplacement::GetOrCreatePipeline(renderPass, state.pipelineState, targetIt->second, executionError);
					UINT threadGroupCountX = 0;
					UINT threadGroupCountY = 0;
					UINT threadGroupCountZ = 0;
					//dispatch only over the active view when the first UAV output follows the anchor's size.
					RenderPass::ActiveViewRegion dispatchRegion{};
					for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
					{
						if (output.origin != ShaderResource::ResourceOrigin::Runtime ||
							output.access != RenderPass::ResourceAccess::UnorderedAccess)
							continue;
						if (FollowsActiveRegion(renderPass, output.resourceId))
							dispatchRegion = anchorView.activeRegion;
						break;
					}
					if (shaderResourcesBound && computePipelineState && ResolveComputeDispatch(
													renderPass,
													originalThreadGroupCountX,
													originalThreadGroupCountY,
													originalThreadGroupCountZ,
													unorderedAccessOutputs,
													dispatchRegion,
													threadGroupCountX,
													threadGroupCountY,
													threadGroupCountZ,
													executionError))
					{
						executionSucceeded = RenderPassExecutor::ExecuteCompute(
							renderPass,
							commandList,
							computePipelineState,
							state.boundPipelineState,
							threadGroupCountX,
							threadGroupCountY,
							threadGroupCountZ,
							unorderedAccessOutputs,
							executionError);
					}
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						ShaderResourceRuntime::RestoreResources(commandList);
					}
				}
				if (!computePipeline && computeStateReady)
				{
					//descriptor heaps affect both pipelines; restore them before reinstating the game's compute arguments.
					HookD3D12::ScopedRenderPassInjection injectionScope;
					ShaderResourceRuntime::RestoreResourcesImmediately(commandList);
					RenderPassExecutor::RestoreComputeState(commandList, gOppositeShaderResourceState);
				}

				if (executionSucceeded)
					PerformanceMetrics::Increment(PerformanceMetrics::Counter::CustomPassSucceeded);
			}
			else if (!computePipeline && RenderPass::HasCompiledShaders(renderPass) &&
					 (passOperation == RenderPass::PassOperation::Custom ||
					  passOperation == RenderPass::PassOperation::Downsample ||
					  passOperation == RenderPass::PassOperation::UpsampleChain ||
					  passOperation == RenderPass::PassOperation::DownsampleUpsample))
			{
				PerformanceMetrics::Increment(PerformanceMetrics::Counter::CustomPassAttempted);
				thread_local std::vector<RenderPass::ResourceBindingDiagnostic> effectiveOutputBindings;
				effectiveOutputBindings.assign(state.outputBindings.begin(), state.outputBindings.end());
				const PipelineOutputState& pipelineOutputs = targetIt->second.outputState;
				for (UINT renderTargetIndex = 0;
					 renderTargetIndex < pipelineOutputs.renderTargetCount &&
					 renderTargetIndex < D3D12_SIMULTANEOUS_RENDER_TARGET_COUNT;
					 ++renderTargetIndex)
				{
					auto outputIt = std::find_if(
						effectiveOutputBindings.begin(),
						effectiveOutputBindings.end(),
						[renderTargetIndex](const RenderPass::ResourceBindingDiagnostic& binding)
						{
							return binding.bindingType == "RTV" && binding.descriptorIndex == renderTargetIndex;
						});

					if (outputIt == effectiveOutputBindings.end())
					{
						RenderPass::ResourceBindingDiagnostic output{};
						output.pipeline = "Graphics";
						output.bindingType = "RTV";
						output.descriptorIndex = renderTargetIndex;
						effectiveOutputBindings.push_back(std::move(output));
						outputIt = std::prev(effectiveOutputBindings.end());
					}

					if (outputIt->resourceFormat == DXGI_FORMAT_UNKNOWN)
						outputIt->resourceFormat = static_cast<uint32_t>(pipelineOutputs.renderTargetFormats[renderTargetIndex]);
					if (!outputIt->resourceSampleCount)
						outputIt->resourceSampleCount = pipelineOutputs.sampleCount;
					outputIt->resourceSampleQuality = pipelineOutputs.sampleQuality;
				}

				executionAttempted = true;
				captureShaderResourceState();
				captureFullscreenGraphicsState();
				if (passOperation == RenderPass::PassOperation::UpsampleChain ||
					passOperation == RenderPass::PassOperation::DownsampleUpsample)
				{
					const RenderPass::LogicalResourceBindingDisk* sourceBinding =
						FindRuntimeInput(renderPass, RenderPass::ResourceAccess::ShaderResource);
					RenderPassTexturePool::TextureView sourceTexture;
					RenderPassTexturePool::TextureView destinationTexture;
					thread_local std::vector<RenderPassTexturePool::TextureView> stageTargets;
					stageTargets.clear();
					bool stagesReady = false;
					if (ResolveRuntimeTexture(sourceBinding, sourceTexture, executionError, "chain source", true) &&
						ResolveRuntimeTexture(
							FindRuntimeOutput(renderPass, RenderPass::ResourceAccess::RenderTarget),
							destinationTexture,
							executionError,
							"chain destination"))
					{
						if (passOperation == RenderPass::PassOperation::DownsampleUpsample)
							stagesReady = RenderPassTexturePool::EnsureDownsampleUpsampleStages(
								renderPass, commandList, sourceTexture, destinationTexture, false, stageTargets, executionError);
						else
							stagesReady = RenderPassTexturePool::EnsureUpsampleChainStages(
								renderPass, commandList, sourceTexture, destinationTexture, false, stageTargets, executionError);
					}
					if (stagesReady)
					{
						executionSucceeded = true;
						RenderPassTexturePool::TextureView stageSource = sourceTexture;
						std::vector<RenderPassRuntime::DownsampleUpsampleStage> stagePlan;
						RenderPass::RenderPassDisk upsamplePass;
						if (passOperation == RenderPass::PassOperation::DownsampleUpsample)
						{
							RenderPassRuntime::BuildDownsampleUpsampleStagePlan(sourceTexture.description.width, sourceTexture.description.height, renderPass.chainDownsampleFactor, stagePlan);
							upsamplePass = RenderPass::CreateUpsampleStagePass(renderPass);
						}
						for (size_t stageIndex = 0; stageIndex < stageTargets.size(); ++stageIndex)
						{
							const RenderPassTexturePool::TextureView& stageTarget = stageTargets[stageIndex];
							const RenderPass::RenderPassDisk* stagePass = &renderPass;
							if (passOperation == RenderPass::PassOperation::DownsampleUpsample && stagePlan[stageIndex].upsample)
								stagePass = &upsamplePass;
							const ShaderResourceRuntime::RuntimeTextureBindingOverride sourceOverride{
								sourceBinding->resourceId,
								stageSource.shaderResourceView};
							bool resourcesBound = false;
							{
								HookD3D12::ScopedRenderPassInjection injectionScope;
								resourcesBound = ShaderResourceRuntime::BindResources(
									*stagePass, commandList, gShaderResourceState,
									gOppositeShaderResourceState, false, executionError, &sourceOverride);
							}
							if (resourcesBound)
							{
								executionSucceeded = RenderPassExecutor::ExecuteFullscreenTriangle(
									*stagePass,
									commandList,
									state.graphicsRootSignature,
									state.boundPipelineState,
									state.primitiveTopology,
									effectiveOutputBindings,
									&stageTarget,
									&gFullscreenGraphicsState,
									executionError);
							}
							else
							{
								executionSucceeded = false;
							}
							{
								HookD3D12::ScopedRenderPassInjection injectionScope;
								ShaderResourceRuntime::RestoreResources(commandList);
							}
							if (!executionSucceeded)
								break;
							stageSource = stageTarget;
						}
					}
				}
				else
				{
					RenderPassTexturePool::TextureView runtimeOutputTexture;
					const RenderPass::LogicalResourceBindingDisk* outputBinding =
						FindRuntimeOutput(renderPass, RenderPass::ResourceAccess::RenderTarget);
					const RenderPassTexturePool::TextureView* runtimeOutput = nullptr;
					bool outputAvailable = true;
					if (outputBinding)
					{
						outputAvailable = ResolveRuntimeTexture(
							outputBinding,
							runtimeOutputTexture,
							executionError,
							"render target");
						if (outputAvailable)
							runtimeOutput = &runtimeOutputTexture;
					}

					bool shaderResourcesBound = false;
					if (outputAvailable)
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						shaderResourcesBound = ShaderResourceRuntime::BindResources(
							renderPass,
							commandList,
							gShaderResourceState,
							gOppositeShaderResourceState,
							false,
							executionError);
					}
					if (!shaderResourcesBound)
					{
						executionSucceeded = false;
					}
					else
					{
						PerformanceMetrics::ScopedTimer customPassTimer(
							PerformanceMetrics::Timing::ExecuteCustomPass);
						RenderPassMipChain::GraphicsStateSnapshot* fullscreenState = nullptr;
						if (runtimeOutput)
							fullscreenState = &gFullscreenGraphicsState;
						RenderPass::ActiveViewRegion outputRegion{};
						if (outputBinding && FollowsActiveRegion(renderPass, outputBinding->resourceId))
							outputRegion = anchorView.activeRegion;
						executionSucceeded = RenderPassExecutor::ExecuteFullscreenTriangle(
							renderPass,
							commandList,
							state.graphicsRootSignature,
							state.boundPipelineState,
							state.primitiveTopology,
							effectiveOutputBindings,
							runtimeOutput,
							fullscreenState,
							executionError,
							outputRegion);
					}
					if (executionSucceeded)
						PerformanceMetrics::Increment(PerformanceMetrics::Counter::CustomPassSucceeded);
					{
						HookD3D12::ScopedRenderPassInjection injectionScope;
						ShaderResourceRuntime::RestoreResources(commandList);
					}
				}
			}

			if (mipRuntimeSource)
			{
				const std::string outputId = RenderPass::MipChainOutputResourceId(renderPass);
				RenderPassTexturePool::OverrideInputTexture(
					mipRuntimeSource->resourceId, mipRuntimeSource->temporalView, generatedMipTexture);
				RenderPassTexturePool::OverrideInputTexture(
					outputId, ShaderResource::TemporalView::Current, generatedMipTexture);
				if (executionSucceeded)
				{
					RenderPassTexturePool::PublishGeneratedMipTexture(outputId, generatedMipTexture);
					unavailableRuntimeResources.erase(mipRuntimeSource->resourceId);
					unavailableRuntimeResources.erase(outputId);
				}
				else
				{
					RenderPassTexturePool::PublishGeneratedMipTexture(outputId, {});
					unavailableRuntimeResources.insert(mipRuntimeSource->resourceId);
					unavailableRuntimeResources.insert(outputId);
				}
			}
			for (const RenderPass::LogicalResourceBindingDisk& output : renderPass.outputs)
			{
				if (output.origin != ShaderResource::ResourceOrigin::Runtime || output.resourceId.empty())
					continue;
				if (executionSucceeded)
					unavailableRuntimeResources.erase(output.resourceId);
				else
					unavailableRuntimeResources.insert(output.resourceId);
			}

			RenderPassTexturePool::MarkPassOutputsWritten(renderPass, executionSucceeded);

			if (DebugTextureCapture::IsActive())
			{
				DebugTextureCapture::CaptureRenderPassOutputs(
					commandList, renderPass, executionSucceeded, computePipeline,
					debugRenderTargetsTracked ? state.outputBindings : gNoTrackedOutputBindings, generatedMipTexture,
					(mipRuntimeSource ? RuntimeResourceFollowsActiveRegion(*configuration, mipRuntimeSource->resourceId)
									  : renderPass.textureLayout != RenderPass::TextureLayout::ViewLocal)
						? anchorView.activeRegion
						: RenderPass::ActiveViewRegion{});
			}

			const size_t renderPassIndex = static_cast<size_t>(
				renderPassPointer - configuration->renderPasses.data());
			RuntimeCounters& counters = *configuration->runtimeCounters[renderPassIndex];
			const bool firstTrigger =
				counters.triggerCount.fetch_add(1, std::memory_order_relaxed) == 0;
			const bool firstSuccessfulExecution = executionSucceeded &&
												  counters.executionCount.fetch_add(1, std::memory_order_relaxed) == 0;
			const bool firstFailedExecution = !executionSucceeded && executionAttempted &&
											  counters.executionFailureCount.fetch_add(1, std::memory_order_relaxed) == 0;
			bool executionStateChanged = false;
			if (executionSucceeded || executionAttempted)
			{
				uint8_t resultState = 2;
				if (executionSucceeded)
					resultState = 1;
				executionStateChanged =
					counters.lastExecutionResult.exchange(resultState, std::memory_order_relaxed) != resultState;
			}
			bool captureResourceSnapshot = false;
			const bool resourceSnapshotPending = renderPass.trackResourceBindings &&
												 gResourceTrackingRequired.load(std::memory_order_relaxed);
			if (firstTrigger || executionStateChanged || resourceSnapshotPending)
			{
				std::lock_guard<std::mutex> lock(gDiagnosticsMutex);
				RenderPass::RuntimeDiagnostics& diagnostics = gDiagnosticsByRenderPassId[renderPass.id];
				const bool targetChanged = diagnostics.lastModifiedShaderId != targetIt->second.modifiedShaderId ||
										   diagnostics.lastShaderTargetName != targetIt->second.name;
				if (firstTrigger || targetChanged || executionStateChanged)
				{
					diagnostics.lastTiming = renderPass.timing;
					diagnostics.lastOperation = operationDisplayName;
					diagnostics.lastExecutionError = executionError;
					diagnostics.lastEventType = RenderPass::EventTypeName(renderPass.event.type);
					diagnostics.lastEventId = renderPass.event.id;
					diagnostics.lastModifiedShaderId = resolvedEvent->modifiedShaderId;
					diagnostics.lastShaderTargetName = targetIt->second.name;
					char hashText[32]{};
					sprintf_s(hashText, "%016llX", static_cast<unsigned long long>(targetIt->second.hash));
					diagnostics.lastShaderTargetHash = hashText;
				}

				if (renderPass.trackResourceBindings)
				{
					const auto pendingSnapshotIt = gPendingResourceSnapshotIds.find(renderPass.id);
					if (pendingSnapshotIt != gPendingResourceSnapshotIds.end())
					{
						captureResourceSnapshot = true;
						gPendingResourceSnapshotIds.erase(pendingSnapshotIt);
						gResourceTrackingRequired.store(
							!gPendingResourceSnapshotIds.empty(),
							std::memory_order_release);
						RefreshTrackingModeFlags();
					}
				}
			}

			if (captureResourceSnapshot)
			{
				std::vector<RenderPass::ResourceBindingDiagnostic> resourceSnapshot = BuildResourceSnapshot(
					state,
					computePipeline,
					renderPass.maximumTrackedDescriptors);
				std::lock_guard<std::mutex> lock(gDiagnosticsMutex);
				RenderPass::RuntimeDiagnostics& diagnostics = gDiagnosticsByRenderPassId[renderPass.id];
				diagnostics.resourceBindings = std::move(resourceSnapshot);
				diagnostics.resourceSnapshotCaptured = true;
			}

			if (firstTrigger)
			{
				const char* rootBoundaryName = RenderPass::timingAfter;
				if (boundary == ExecutionBoundary::Before)
					rootBoundaryName = RenderPass::timingBefore;
				ID3D12RootSignature* currentRootSignature = state.graphicsRootSignature;
				if (computePipeline)
					currentRootSignature = state.computeRootSignature;
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
					"RenderPassRuntime->RecordExecutionBoundary: matched pass=%s type=%s event=%s:%s timing=%s rootBoundary=%s operation=%s commandList=%p listType=%u requestedPSO=%p boundPSO=%p rootSignature=%p outputs=%llu pipelineRTVs=%u format0=%u samples=%u/%u compiled=%u mipSource=t%u,space%u",
					renderPass.name.c_str(),
					RenderPass::TypeName(renderPass.type),
					RenderPass::EventTypeName(renderPass.event.type),
					renderPass.event.id.c_str(),
					renderPass.timing.c_str(),
					rootBoundaryName,
					operationDisplayName,
					commandList,
					static_cast<unsigned>(commandList->GetType()),
					state.pipelineState,
					state.boundPipelineState,
					currentRootSignature,
					static_cast<unsigned long long>(state.outputBindings.size()),
					targetIt->second.outputState.renderTargetCount,
					static_cast<UINT>(targetIt->second.outputState.renderTargetFormats[0]),
					targetIt->second.outputState.sampleCount,
					targetIt->second.outputState.sampleQuality,
					static_cast<unsigned>(RenderPass::HasCompiledShaders(renderPass)),
					renderPass.sourceTextureShaderRegister,
					renderPass.sourceTextureRegisterSpace));
			}

			if (firstSuccessfulExecution)
			{
				ShaderInjectorIO::WriteToLogFileSuccess(
					"RenderPassRuntime->RecordExecutionBoundary: first " +
					std::string(RenderPass::TypeName(renderPass.type)) + " execution succeeded for " +
					renderPass.name + " via " + operationDisplayName);
				if (shaderResourceStateBuilt &&
					(renderPass.inheritedGameBindings.shaderResources ||
					 renderPass.inheritedGameBindings.constantBuffers))
				{
					size_t descriptorTableCount = 0;
					size_t constantRootArgumentCount = 0;
					size_t resourceRootArgumentCount = 0;
					for (const RenderPassMipChain::RootArgumentSnapshot& binding : gShaderResourceState.rootBindings)
					{
						if (binding.type == RenderPassMipChain::RootArgumentType::DescriptorTable)
							++descriptorTableCount;
						else if (binding.type == RenderPassMipChain::RootArgumentType::ConstantBufferView ||
								 binding.type == RenderPassMipChain::RootArgumentType::Constants)
							++constantRootArgumentCount;
						else
							++resourceRootArgumentCount;
					}
					ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
						"RenderPassRuntime->RecordExecutionBoundary: inherited bindings pass=%s tables=%llu constantRoots=%llu resourceRoots=%llu inheritResources=%u inheritConstants=%u",
						renderPass.name.c_str(),
						static_cast<unsigned long long>(descriptorTableCount),
						static_cast<unsigned long long>(constantRootArgumentCount),
						static_cast<unsigned long long>(resourceRootArgumentCount),
						static_cast<unsigned>(renderPass.inheritedGameBindings.shaderResources),
						static_cast<unsigned>(renderPass.inheritedGameBindings.constantBuffers)));
				}
				if (mipRuntimeSource)
				{
					ShaderInjectorIO::WriteToLogFileSuccess(StringHelper::Format(
						"RenderPassRuntime->RecordExecutionBoundary: runtime mip chain source=%s output=%s extent=%ux%u mips=%u mode=%s",
						mipRuntimeSource->resourceId.c_str(),
						RenderPass::MipChainOutputResourceId(renderPass).c_str(),
						generatedMipTexture.description.width,
						generatedMipTexture.description.height,
						generatedMipTexture.description.mipLevels,
						RenderPass::ExecutionModeName(RenderPass::ResolveExecutionMode(renderPass))));
				}
			}
			else if (firstFailedExecution)
			{
				ShaderInjectorGUI::WriteToRuntimeLogError(
					"RenderPassRuntime->RecordExecutionBoundary: first render-pass execution failed for " +
					renderPass.name + " via " + operationDisplayName +
					" error=" + executionError);
			}
		}

		if (boundary == ExecutionBoundary::Before)
			RenderPassGPUProfiler::BeginOriginalDraw(commandList, targetIt->second.modifiedShaderId);

		if (state.replacementPassActive)
		{
			if (boundary == ExecutionBoundary::Before)
				shaderResourceBindingBatch.KeepResourcesForOriginalDraw();
			else
			{
				//after-boundary recording has no following target draw, so leave the game state restored now.
				HookD3D12::ScopedRenderPassInjection injectionScope;

				commandList->SetPipelineState(state.boundPipelineState);

				state.replacementPassActive = false;
			}
		}
	}

	void CompleteGraphicsExecutionBoundary(ID3D12GraphicsCommandList* commandList)
	{
		RenderPassGPUProfiler::EndOriginalDraw(commandList);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (state.replacementPassActive)
		{
			HookD3D12::ScopedRenderPassInjection injectionScope;
			commandList->SetPipelineState(state.boundPipelineState);
			RestoreShaderPatchRoot(commandList, state, false);
			ShaderResourceRuntime::RestoreResources(commandList);
			state.replacementPassActive = false;
		}
		if (gPendingMipRestore && gPendingMipRestoreCommandList == commandList)
		{
			PerformanceMetrics::ScopedTimer restoreTimer(
				PerformanceMetrics::Timing::RestoreMipState);
			RenderPassMipChain::RestoreAfterTargetDraw(commandList, gMipChainGraphicsState, false);
			gPendingMipRestore = false;
			gPendingMipRestoreCommandList = nullptr;
		}
	}

	void CompleteComputeExecutionBoundary(ID3D12GraphicsCommandList* commandList)
	{
		RenderPassGPUProfiler::EndOriginalDraw(commandList);

		CommandListRenderState& state = GetCommandListState(commandList);
		if (state.replacementPassActive)
		{
			HookD3D12::ScopedRenderPassInjection injectionScope;
			commandList->SetPipelineState(state.boundPipelineState);
			RestoreShaderPatchRoot(commandList, state, true);
			ShaderResourceRuntime::RestoreResources(commandList);
			state.replacementPassActive = false;
		}
		if (gPendingMipRestore && gPendingMipRestoreCommandList == commandList)
		{
			PerformanceMetrics::ScopedTimer restoreTimer(
				PerformanceMetrics::Timing::RestoreMipState);
			RenderPassMipChain::RestoreAfterTargetDraw(commandList, gMipChainGraphicsState, true);
			gPendingMipRestore = false;
			gPendingMipRestoreCommandList = nullptr;
		}
	}

	//hand recorded resources to queue tracking so they remain alive until GPU completion.
	void NotifyCommandListsSubmitted(
		ID3D12CommandQueue* commandQueue,
		UINT commandListCount,
		ID3D12CommandList* const* commandLists)
	{
		PerformanceMetrics::ScopedTimer submissionTimer(
			PerformanceMetrics::Timing::RetireMipSubmissions,
			16);
		RenderPassMipChain::NotifyCommandListsSubmitted(
			commandQueue,
			commandListCount,
			commandLists);
		RenderPassTexturePool::NotifyCommandListsSubmitted(commandQueue, commandListCount, commandLists);
		ShaderResourceRuntime::NotifyCommandListsSubmitted(
			commandQueue,
			commandListCount,
			commandLists);
		RenderPassGPUProfiler::NotifyCommandListsSubmitted(commandQueue, commandListCount, commandLists);
	}

	//advance temporal resources after the present path finishes the current frame.
	namespace
	{
		template <typename Vector>
		void ReleaseVectorStorage(Vector& values)
		{
			Vector().swap(values);
		}

		void TrimShaderVariants(std::vector<ModifiedShader::ModifiedShaderCompiledVariant>& variants)
		{
			for (ModifiedShader::ModifiedShaderCompiledVariant& variant : variants)
			{
				variant.compiledBlob.Reset();
				variant.compiledShaderAnalysis.Reset();
			}
		}

		//binding maps are freed outright; configuration snapshots keep their RenderPassDisk objects (thread-local
		//caches compare those addresses, so they must never be reused) and drop only the shader blobs.
		void ReleaseRetiredSnapshotsLocked(ULONGLONG now)
		{
			const auto expired = [now](ULONGLONG retiredTick)
			{
				return retiredTick && now - retiredTick >= retiredSnapshotGraceMilliseconds;
			};

			for (OwnedSnapshot<RenderPassConfigurationSnapshot>& owned : gOwnedConfigurationSnapshots)
			{
				if (owned.trimmed || !expired(owned.retiredTick))
					continue;

				for (RenderPass::RenderPassDisk& renderPass : owned.snapshot->renderPasses)
				{
					ReleaseVectorStorage(renderPass.vertexShaderBlob);
					ReleaseVectorStorage(renderPass.fragmentShaderBlob);
					ReleaseVectorStorage(renderPass.upsampleShaderBlob);
					TrimShaderVariants(renderPass.fragmentShaderVariants);
					TrimShaderVariants(renderPass.upsampleShaderVariants);
				}

				owned.trimmed = true;
			}

			const auto releaseBindingSnapshots = [&](auto& owned)
			{
				owned.erase(std::remove_if(owned.begin(), owned.end(), [&](const auto& entry)
				{
					return expired(entry.retiredTick);
				}), owned.end());
			};

			releaseBindingSnapshots(gOwnedShaderTargetBindingSnapshots);
			releaseBindingSnapshots(gOwnedShaderPatchBindingSnapshots);
		}
	} //namespace

	void AdvanceFrame()
	{
		{
			const ULONGLONG now = GetTickCount64();

			if (now - gLastRetiredSnapshotSweepTick >= 1000)
			{
				gLastRetiredSnapshotSweepTick = now;
				std::unique_lock<std::mutex> lock(gConfigurationPublishMutex, std::try_to_lock);

				if (lock.owns_lock())
					ReleaseRetiredSnapshotsLocked(now);
			}
		}

		//publish the standalone shader-target timing boundary for a timing frame and withdraw it after.
		const uint32_t standaloneTimingMask = RenderPassGPUProfiler::IsTimingFrame() ? BoundaryBit(ExecutionBoundary::Before) : 0u;
		if (gStandaloneTargetTimingBoundaryMask.load(std::memory_order_relaxed) != standaloneTimingMask)
		{
			gStandaloneTargetTimingBoundaryMask.store(standaloneTimingMask, std::memory_order_release);
			gExecutionTrackingGeneration.fetch_add(1, std::memory_order_acq_rel);
		}

		const uint64_t graphFrameAdvances = RenderPassTexturePool::TakeGraphFrameAdvances();

		if (graphFrameAdvances)
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::RenderPassFrameAdvanced, graphFrameAdvances);

		if (RenderPassTexturePool::AdvanceFrame())
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::RenderPassFrameAdvanced);
		else if (RenderPassTexturePool::IsPresentedByAnotherThread())
		{
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::PresentFromPacingThread);

			if (!gLoggedPacingThreadPresent)
			{
				gLoggedPacingThreadPresent = true;
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format("RenderPassRuntime->AdvanceFrame: Presents come from another thread (thread=%lu), usually frame generation; render-pass graphs mark new frames instead", GetCurrentThreadId()));
			}
		}
		else
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::PresentWithoutRenderPassWork);
	}

	//summarize execution counts from the active snapshot without changing its graph.
	void LogPerformanceSnapshot()
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return;
		PerformanceSnapshot snapshot;
		snapshot.available = true;
		RenderPassTexturePool::LogPerformanceStatistics();
		ShaderResourceRuntime::LogPerformanceStatistics();
		RenderPassGPUProfiler::LogPerformanceStatistics();
		snapshot.textures = RenderPassTexturePool::GetLastPerformanceStatistics();
		snapshot.shaderResources = ShaderResourceRuntime::GetLastPerformanceStatistics();

		snapshot.registry =
			RenderPassResourceRegistry::GetStatistics();
		ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
			"RenderPassResourceRegistry->Performance: descriptors=%llu descriptorHeaps=%llu retiredDescriptorHeaps=%llu heapDescriptors=%llu fallbackDescriptors=%llu metadataRecords=%llu bufferResources=%llu rootSignatures=%llu descriptorMirrorHeaps=%llu descriptorMirrorCapacity=%llu",
			static_cast<unsigned long long>(snapshot.registry.descriptorCount),
			static_cast<unsigned long long>(snapshot.registry.descriptorHeapCount),
			static_cast<unsigned long long>(snapshot.registry.retiredDescriptorHeapCount),
			static_cast<unsigned long long>(snapshot.registry.heapDescriptorCount),
			static_cast<unsigned long long>(snapshot.registry.fallbackDescriptorCount),
			static_cast<unsigned long long>(snapshot.registry.descriptorMetadataCount),
			static_cast<unsigned long long>(snapshot.registry.bufferResourceCount),
			static_cast<unsigned long long>(snapshot.registry.rootSignatureCount),
			static_cast<unsigned long long>(snapshot.registry.descriptorMirrorHeapCount),
			static_cast<unsigned long long>(snapshot.registry.descriptorMirrorCapacity)));

		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		if (!configuration)
		{
			std::lock_guard<std::mutex> lock(gPerformanceSnapshotMutex);
			gPerformanceSnapshot = std::move(snapshot);
			return;
		}

		std::vector<std::string> activePassLines;

		for (size_t renderPassIndex = 0;
			 renderPassIndex < configuration->renderPasses.size() &&
			 renderPassIndex < configuration->runtimeCounters.size();
			 ++renderPassIndex)
		{
			const RenderPass::RenderPassDisk& renderPass = configuration->renderPasses[renderPassIndex];
			RuntimeCounters& counters = *configuration->runtimeCounters[renderPassIndex];
			const uint64_t triggerCount = counters.triggerCount.load(std::memory_order_relaxed);
			const uint64_t executionCount = counters.executionCount.load(std::memory_order_relaxed);
			const uint64_t failureCount = counters.executionFailureCount.load(std::memory_order_relaxed);
			const uint64_t blockedInputCount = counters.blockedInputCount.load(std::memory_order_relaxed);
			const uint64_t previousTriggers = counters.reportedTriggerCount.exchange(
				triggerCount,
				std::memory_order_relaxed);
			const uint64_t previousExecutions = counters.reportedExecutionCount.exchange(
				executionCount,
				std::memory_order_relaxed);
			const uint64_t previousFailures = counters.reportedFailureCount.exchange(
				failureCount,
				std::memory_order_relaxed);
			const uint64_t triggerDelta = triggerCount - previousTriggers;
			const uint64_t executionDelta = executionCount - previousExecutions;
			const uint64_t failureDelta = failureCount - previousFailures;
			const uint64_t previousBlockedInputs = counters.reportedBlockedInputCount.exchange(blockedInputCount, std::memory_order_relaxed);
			const uint64_t blockedInputDelta = blockedInputCount - previousBlockedInputs;
			PassPerformanceStatistics passStatistics;
			passStatistics.name = renderPass.name;
			passStatistics.type = RenderPass::TypeName(renderPass.type);
			passStatistics.enabled = renderPass.enabled;
			passStatistics.triggers = triggerDelta;
			passStatistics.successes = executionDelta;
			passStatistics.failures = failureDelta;
			passStatistics.blockedInputs = blockedInputDelta;

			//retain zero-activity passes in the UI while keeping the log focused on active work.
			snapshot.passes.push_back(std::move(passStatistics));

			if (!triggerDelta && !executionDelta && !failureDelta && !blockedInputDelta)
				continue;

			activePassLines.push_back(StringHelper::Format(
				"RenderPassRuntime->Performance: pass=%s type=%s enabled=%u triggers=%llu successes=%llu failures=%llu blockedInputs=%llu",
				renderPass.name.c_str(),
				RenderPass::TypeName(renderPass.type),
				static_cast<unsigned>(renderPass.enabled),
				static_cast<unsigned long long>(triggerDelta),
				static_cast<unsigned long long>(executionDelta),
				static_cast<unsigned long long>(failureDelta),
				static_cast<unsigned long long>(blockedInputDelta)));
		}

		ShaderInjectorIO::WriteLinesToLogFile(activePassLines);
		std::lock_guard<std::mutex> lock(gPerformanceSnapshotMutex);
		gPerformanceSnapshot = std::move(snapshot);
	}

	RuntimeStateCounts GetRuntimeStateCounts()
	{
		RuntimeStateCounts counts{};
		{
			std::lock_guard<std::mutex> lock(gCommandListRegistryMutex);
			counts.commandListStates = gCommandListStates.size();
		}
		{
			std::lock_guard<std::mutex> lock(gConfigurationPublishMutex);
			counts.configurationSnapshots = gOwnedConfigurationSnapshots.size();
			counts.shaderTargetBindingSnapshots = gOwnedShaderTargetBindingSnapshots.size();
			counts.shaderPatchBindingSnapshots = gOwnedShaderPatchBindingSnapshots.size();
		}
		{
			std::shared_lock<std::shared_mutex> lock(gCommandSignatureMutex);
			counts.commandSignatures = gCommandSignatures.size();
		}
		counts.publishedShaderTargetBindings = gPublishedShaderTargetBindings.load(std::memory_order_acquire)->size();
		counts.publishedShaderPatchBindings = gPublishedShaderPatchBindings.load(std::memory_order_acquire)->size();
		counts.publishedRenderPasses = gPublishedConfiguration.load(std::memory_order_acquire)->renderPasses.size();
		counts.trackingModeFlags = gTrackingModeFlags.load(std::memory_order_relaxed);
		return counts;
	}

	PerformanceSnapshot GetPerformanceSnapshot()
	{
		std::lock_guard<std::mutex> lock(gPerformanceSnapshotMutex);
		return gPerformanceSnapshot;
	}

	RenderPass::RuntimeDiagnostics GetDiagnostics(const std::string& renderPassId)
	{
		RenderPass::RuntimeDiagnostics diagnostics{};
		{
			std::lock_guard<std::mutex> lock(gDiagnosticsMutex);
			const auto diagnosticsIt = gDiagnosticsByRenderPassId.find(renderPassId);
			if (diagnosticsIt != gDiagnosticsByRenderPassId.end())
				diagnostics = diagnosticsIt->second;
		}

		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		const auto renderPassIt = configuration->renderPassIndices.find(renderPassId);
		if (renderPassIt != configuration->renderPassIndices.end() &&
			renderPassIt->second < configuration->runtimeCounters.size())
		{
			const RuntimeCounters& counters = *configuration->runtimeCounters[renderPassIt->second];
			diagnostics.triggerCount = counters.triggerCount.load(std::memory_order_relaxed);
			diagnostics.executionCount = counters.executionCount.load(std::memory_order_relaxed);
			diagnostics.executionFailureCount =
				counters.executionFailureCount.load(std::memory_order_relaxed);
			diagnostics.blockedInputCount = counters.blockedInputCount.load(std::memory_order_relaxed);
		}
		return diagnostics;
	}

	void ClearDiagnostics(const std::string& renderPassId)
	{
		const RenderPassConfigurationSnapshot* configuration =
			gPublishedConfiguration.load(std::memory_order_acquire);
		const ShaderTargetBindingMap* shaderTargetBindings =
			gPublishedShaderTargetBindings.load(std::memory_order_acquire);
		const auto renderPassIt = configuration->renderPassIndices.find(renderPassId);
		if (renderPassIt != configuration->renderPassIndices.end() &&
			renderPassIt->second < configuration->runtimeCounters.size())
		{
			RuntimeCounters& counters = *configuration->runtimeCounters[renderPassIt->second];
			counters.triggerCount.store(0, std::memory_order_relaxed);
			counters.executionCount.store(0, std::memory_order_relaxed);
			counters.executionFailureCount.store(0, std::memory_order_relaxed);
			counters.blockedInputCount.store(0, std::memory_order_relaxed);
			counters.reportedTriggerCount.store(0, std::memory_order_relaxed);
			counters.reportedExecutionCount.store(0, std::memory_order_relaxed);
			counters.reportedFailureCount.store(0, std::memory_order_relaxed);
			counters.reportedBlockedInputCount.store(0, std::memory_order_relaxed);
			counters.lastExecutionResult.store(0, std::memory_order_relaxed);
		}

		std::lock_guard<std::mutex> lock(gDiagnosticsMutex);
		gDiagnosticsByRenderPassId.erase(renderPassId);
		for (const RenderPass::RenderPassDisk& renderPass : configuration->renderPasses)
		{
			if (renderPass.id == renderPassId && renderPass.enabled && renderPass.trackResourceBindings &&
				HasLinkedShaderTargetBinding(*configuration, renderPass, *shaderTargetBindings))
			{
				gPendingResourceSnapshotIds.insert(renderPassId);
				break;
			}
		}
		gResourceTrackingRequired.store(!gPendingResourceSnapshotIds.empty(), std::memory_order_release);
		RefreshTrackingModeFlags();
	}
} //namespace RenderPassRuntime

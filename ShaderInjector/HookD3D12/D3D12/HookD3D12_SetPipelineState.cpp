
#include "HookD3D12RuntimeState.h"
#include "../HookD3D12.h"
#include "../HookD3D12RetiredPSOTracker.h"
#include "Globals.h"
#include "Performance/PerformanceMetrics.h"
#include "RenderPass/RenderPassRuntime.h"

namespace HookD3D12
{
	void STDMETHODCALLTYPE Hook_SetPipelineState(ID3D12GraphicsCommandList* commandList, ID3D12PipelineState* pipelineState)
	{
		Handle_SetPipelineState(commandList, pipelineState);
	}

	void STDMETHODCALLTYPE Handle_SetPipelineState(ID3D12GraphicsCommandList* commandList, ID3D12PipelineState* pipelineState)
	{
		RenderPassRuntime::RecordShaderTargetUse(pipelineState);

		if (IsInsideRenderPassInjection())
		{
			Original_SetPipelineState(commandList, pipelineState);
			return;
		}

		if (!IsInjectorEnabledForCommandList(commandList))
		{
			CommandListPipelineState& commandListState = GetCommandListPipelineState(commandList);
			commandListState.pipelineState.store(pipelineState, std::memory_order_release);
			commandListState.boundPipelineState.store(pipelineState, std::memory_order_release);
			Original_SetPipelineState(commandList, pipelineState);
			return;
		}

		PerformanceMetrics::ScopedTimer setPipelineStateTimer(PerformanceMetrics::Timing::SetPipelineStateHook, 256);
		ID3D12PipelineState* boundPipelineState = pipelineState;
		RenderPassRuntime::TrackPipelineState(commandList, pipelineState);
		CommandListPipelineState& commandListState = GetCommandListPipelineState(commandList);
		commandListState.pipelineState.store(pipelineState, std::memory_order_release);

		if (TryResolvePublishedPipelineState(pipelineState, boundPipelineState))
		{
			RenderPassRuntime::TrackBoundPipelineState(commandList, boundPipelineState);
			commandListState.boundPipelineState.store(boundPipelineState, std::memory_order_release);

			if (boundPipelineState != pipelineState)
				RecordReplacementBinding(boundPipelineState, commandList, commandListState);

			Original_SetPipelineState(commandList, boundPipelineState);
			return;
		}

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::SetPipelineStateSlowPath);

		{
			std::lock_guard<std::mutex> lock(gPipelineMutex);

			//the override map is republished on the present thread (PublishPipelineStateOverridesIfDirty);
			//rebuilding it here stalled every recording thread behind an O(all PSOs) walk.
			if (!IsKnownPipelineStateLocked(pipelineState))
			{
				ID3D12RootSignature* observedGraphicsRootSignature = commandListState.graphicsRootSignature.load(std::memory_order_acquire);
				ID3D12RootSignature* observedComputeRootSignature = commandListState.computeRootSignature.load(std::memory_order_acquire);
				const bool newlyObservedPipelineState = MarkUntrackedBoundPipelineStateLocked(pipelineState);
				bool needsRootSignatureRefresh = false;
				auto uncapturedIndexIt = gUncapturedPipelineStateIndexByPointer.find(pipelineState);

				if (uncapturedIndexIt != gUncapturedPipelineStateIndexByPointer.end() && uncapturedIndexIt->second < gUncapturedPipelineStates.size())
					needsRootSignatureRefresh = gUncapturedPipelineStates[uncapturedIndexIt->second].retryReplacementOnRootSignatureChange;

				if (newlyObservedPipelineState || needsRootSignatureRefresh)
				{
					RecordUncapturedPipelineStateLocked(
						pipelineState,
						observedGraphicsRootSignature,
						observedComputeRootSignature,
						"SetPipelineState bound");
				}
			}

			auto overrideIt = gPipelineStateOverrides.find(pipelineState);

			if (overrideIt != gPipelineStateOverrides.end() && overrideIt->second)
				boundPipelineState = overrideIt->second;
		}

		RenderPassRuntime::TrackBoundPipelineState(commandList, boundPipelineState);
		commandListState.boundPipelineState.store(boundPipelineState, std::memory_order_release);

		if (boundPipelineState != pipelineState)
			RecordReplacementBinding(boundPipelineState, commandList, commandListState);

		Original_SetPipelineState(commandList, boundPipelineState);
	}
} //namespace HookD3D12

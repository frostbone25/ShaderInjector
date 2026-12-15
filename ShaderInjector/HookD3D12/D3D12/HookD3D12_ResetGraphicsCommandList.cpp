
#include "HookD3D12RuntimeState.h"
#include "../HookD3D12RetiredPSOTracker.h"
#include "../HookD3D12.h"
#include "../DeviceRuntimeState.h"
#include "Globals.h"
#include "RenderPass/RenderPassRuntime.h"

namespace HookD3D12
{
	HRESULT STDMETHODCALLTYPE Hook_ResetGraphicsCommandList(ID3D12GraphicsCommandList* commandList, ID3D12CommandAllocator* allocator, ID3D12PipelineState* initialState)
	{
		return Handle_ResetGraphicsCommandList(commandList, allocator, initialState);
	}

	HRESULT STDMETHODCALLTYPE Handle_ResetGraphicsCommandList(ID3D12GraphicsCommandList* commandList, ID3D12CommandAllocator* allocator, ID3D12PipelineState* initialState)
	{
		CommandListPipelineState& commandListState = GetCommandListPipelineState(commandList);
		commandListState.injectorEnabledForRecording = Globals::gShaderInjectorEnabled.load(std::memory_order_acquire);
		const bool injectorEnabledForRecording = IsInjectorEnabledForCommandList(commandList);

		RenderPassRuntime::ResetCommandList(commandList, initialState);

		const auto resetCommandList = [&](ID3D12PipelineState* pipelineState)
		{
			const HRESULT result = Original_ResetGraphicsCommandList(commandList, allocator, pipelineState);

			//the initial pipeline can be used for a draw without another SetPipelineState call.
			if (SUCCEEDED(result) && injectorEnabledForRecording)
				RenderPassRuntime::RecordShaderTargetUse(initialState);

			if (SUCCEEDED(result) && commandListState.deviceRuntimeState &&
				FAILED(commandListState.deviceRuntimeState->removalReason.load(std::memory_order_acquire)))
			{
				commandListState.deviceRuntimeState = nullptr;
			}

			RenderPassRuntime::CompleteCommandListReset(commandList, SUCCEEDED(result));

			return result;
		};

		commandListState.graphicsRootSignature.store(nullptr, std::memory_order_release);
		commandListState.computeRootSignature.store(nullptr, std::memory_order_release);
		commandListState.boundPipelineState.store(nullptr, std::memory_order_release);

		commandListState.recordingGeneration.fetch_add(1, std::memory_order_acq_rel);

		if (!injectorEnabledForRecording)
		{
			commandListState.pipelineState.store(initialState, std::memory_order_release);
			commandListState.boundPipelineState.store(initialState, std::memory_order_release);
			return resetCommandList(initialState);
		}

		ID3D12PipelineState* boundState = initialState;
		commandListState.pipelineState.store(initialState, std::memory_order_release);

		if (TryResolvePublishedPipelineState(initialState, boundState))
		{
			RenderPassRuntime::TrackBoundPipelineState(commandList, boundState);
			commandListState.boundPipelineState.store(boundState, std::memory_order_release);

			if (boundState != initialState)
				RecordReplacementBinding(boundState, commandList, commandListState);

			return resetCommandList(boundState);
		}

		{
			std::lock_guard<std::mutex> lock(gPipelineMutex);

			//the override map is republished on the present thread (PublishPipelineStateOverridesIfDirty);
			//rebuilding it here stalled every recording thread behind an O(all PSOs) walk.
			if (!IsKnownPipelineStateLocked(initialState))
			{
				const bool newlyObservedPipelineState = MarkUntrackedBoundPipelineStateLocked(initialState);
				bool needsRootSignatureRefresh = false;
				auto uncapturedIndexIt = gUncapturedPipelineStateIndexByPointer.find(initialState);

				if (uncapturedIndexIt != gUncapturedPipelineStateIndexByPointer.end() && uncapturedIndexIt->second < gUncapturedPipelineStates.size())
					needsRootSignatureRefresh = gUncapturedPipelineStates[uncapturedIndexIt->second].retryReplacementOnRootSignatureChange;

				if (newlyObservedPipelineState || needsRootSignatureRefresh)
					RecordUncapturedPipelineStateLocked(initialState, nullptr, nullptr, "CommandList Reset bound initial");
			}

			auto overrideIt = gPipelineStateOverrides.find(initialState);

			if (overrideIt != gPipelineStateOverrides.end() && overrideIt->second)
				boundState = overrideIt->second;
		}

		RenderPassRuntime::TrackBoundPipelineState(commandList, boundState);
		commandListState.boundPipelineState.store(boundState, std::memory_order_release);

		if (boundState != initialState)
			RecordReplacementBinding(boundState, commandList, commandListState);

		return resetCommandList(boundState);
	}
} //namespace HookD3D12

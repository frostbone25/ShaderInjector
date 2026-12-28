#pragma once

#include <array>
#include <atomic>
#include <cstdint>

#include <d3d12.h>

#include "../Globals.h"

namespace HookD3D12
{
	struct DeviceRuntimeState;

	//latched per recording, so one list never mixes injected and original state.
	bool IsInjectorEnabledForNewRecordings();

	struct CommandListPipelineState
	{
		bool injectorEnabledForRecording = IsInjectorEnabledForNewRecordings();
		DeviceRuntimeState* deviceRuntimeState = nullptr;
		std::atomic<ID3D12RootSignature*> graphicsRootSignature = nullptr;
		std::atomic<ID3D12RootSignature*> computeRootSignature = nullptr;
		std::atomic<ID3D12PipelineState*> pipelineState = nullptr;
		std::atomic<ID3D12PipelineState*> boundPipelineState = nullptr;
		std::atomic<uint64_t> recordingGeneration = 0;

		//replacement PSOs already reported to the retire tracker during this recording. Only the recording
		//thread touches these (D3D12 forbids recording one list from two threads), so no lock is needed;
		//a filter hit skips the tracker's global mutex for every later bind of the same PSO.
		uint64_t recordedReplacementGeneration = UINT64_MAX;
		std::array<ID3D12PipelineState*, 64> recordedReplacementFilter{};
	};
} //namespace HookD3D12

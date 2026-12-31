#pragma once

#include <string>

#include <d3d12.h>

#include "Performance/GPUTimingToken.h"
#include "Performance/GPUPerformanceSnapshot.h"

namespace RenderPassGPUProfiler
{
	//sample a whole execution chain occasionally; this never delays or skips a render pass.
	class ScopedExecutionSample
	{
		ID3D12GraphicsCommandList* previousCommandList = nullptr;
		ID3D12GraphicsCommandList* sampledCommandList = nullptr;
		//the whole injection boundary (all passes, barriers, heap switches and the state restore), so it can be
		//compared with the sum of its passes to expose overhead between them.
		GPUTimingToken boundaryToken;

	public:
		ScopedExecutionSample(ID3D12GraphicsCommandList* commandList, const std::string& modifiedShaderID, bool afterBoundary = false);
		~ScopedExecutionSample();

		//start the whole-boundary timer; called after construction because BeginTiming takes the profiler lock.
		void BeginBoundary(const std::string& modifiedShaderID, bool afterBoundary);

		ScopedExecutionSample(const ScopedExecutionSample&) = delete;
		ScopedExecutionSample& operator=(const ScopedExecutionSample&) = delete;
	};

	class ScopedPassTiming
	{
		ID3D12GraphicsCommandList* commandList = nullptr;
		GPUTimingToken token;

	public:
		ScopedPassTiming(ID3D12GraphicsCommandList* commandList, const std::string& passName);
		~ScopedPassTiming();

		ScopedPassTiming(const ScopedPassTiming&) = delete;
		ScopedPassTiming& operator=(const ScopedPassTiming&) = delete;
	};

	//replacement setup is not a draw; time the actual original draw/dispatch separately.
	void BeginOriginalDraw(ID3D12GraphicsCommandList* commandList, const std::string& modifiedShaderID);
	void EndOriginalDraw(ID3D12GraphicsCommandList* commandList);
	//time a shader-target draw/dispatch that has no render-pass graph around it (every replacement shader that
	//only swaps the game's shader). In a timing frame its draws are counted, and all of a few or
	//an even selection of many are timed. EndOriginalDraw closes it.
	void BeginStandaloneTargetDraw(ID3D12GraphicsCommandList* commandList, const std::string& shaderTargetName);

	//call once per present: picks the one frame in 31 whose passes and target draws are timed.
	void AdvanceFrame();
	bool IsTimingFrame();
	bool HasRecordedCommandListWork();
	void ResetCommandList(ID3D12GraphicsCommandList* commandList);
	void NotifyCommandListsSubmitted(ID3D12CommandQueue* commandQueue, UINT commandListCount, ID3D12CommandList* const* commandLists);

	//read only completed submissions; an unfinished sample is left alone, never waited on.
	void LogPerformanceStatistics();
	PerformanceSnapshot GetSnapshot();
	void ReleaseResources();
}

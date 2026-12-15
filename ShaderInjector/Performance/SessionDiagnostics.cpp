#include "Performance/SessionDiagnostics.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdio>
#include <mutex>
#include <sstream>

#include <Windows.h>
#include <Psapi.h>

#include "GUI/ShaderInjectorGUI.h"
#include "HookD3D12/HookD3D12.h"
#include "HookD3D12/HookD3D12RetiredPSOTracker.h"
#include "IO/ShaderInjectorIO.h"
#include "Performance/PerformanceMetrics.h"
#include "Performance/VideoMemoryMonitor.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderPass/RenderPassRuntime.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "ShaderResource/Runtime/ShaderResourceRuntime.h"
#include "StringHelper.h"

namespace SessionDiagnostics
{
	namespace
	{
		constexpr size_t frameWindowSize = 1024;

		//a frame counts as a hitch when it is this many times the recent median and above a floor
		//that keeps ordinary variance at very high frame rates from being reported.
		constexpr double hitchMedianMultiplier = 2.5;
		constexpr double hitchMinimumMilliseconds = 25.0;
		constexpr ULONGLONG hitchLogIntervalMilliseconds = 1000;

		std::mutex gFrameMutex;
		std::array<float, frameWindowSize> gFrameMilliseconds{};
		size_t gFrameWriteIndex = 0;
		size_t gFrameCount = 0;
		uint64_t gFramesObserved = 0;
		uint64_t gLastPresentTicks = 0;
		uint64_t gFirstPresentTicks = 0;
		uint64_t gHitchCount = 0;
		double gLastHitchMilliseconds = 0.0;
		double gRunningMedianMilliseconds = 0.0;
		ULONGLONG gLastHitchLogTick = 0;
		uint64_t gSuppressedHitchLogs = 0;

		uint64_t QueryTicks()
		{
			LARGE_INTEGER counter{};
			QueryPerformanceCounter(&counter);
			return static_cast<uint64_t>(counter.QuadPart);
		}

		double TicksPerMillisecond()
		{
			static const double value = []
			{
				LARGE_INTEGER frequency{};
				QueryPerformanceFrequency(&frequency);
				return static_cast<double>(frequency.QuadPart) / 1000.0;
			}();
			return value;
		}

		double Percentile(std::vector<float>& sorted, double fraction)
		{
			if (sorted.empty())
				return 0.0;

			const size_t index = (std::min)(sorted.size() - 1, static_cast<size_t>(fraction * static_cast<double>(sorted.size() - 1) + 0.5));
			return sorted[index];
		}

		void AddGauge(std::vector<Gauge>& gauges, const char* name, double value, bool available = true)
		{
			gauges.push_back({name, value, available});
		}
	} //namespace

	void RecordPresent()
	{
		const uint64_t now = QueryTicks();
		bool logHitch = false;
		double hitchMilliseconds = 0.0;
		double medianMilliseconds = 0.0;
		uint64_t suppressedLogs = 0;

		{
			std::lock_guard<std::mutex> lock(gFrameMutex);
			++gFramesObserved;

			if (!gFirstPresentTicks)
				gFirstPresentTicks = now;

			if (gLastPresentTicks)
			{
				const double frameMilliseconds = static_cast<double>(now - gLastPresentTicks) / TicksPerMillisecond();

				//an approximate running median (step toward each sample) is enough for a hitch threshold
				//and costs nothing per frame; the exact median is computed only when statistics are read.
				//the step is proportional so a multi-second loading frame cannot pin the estimate high for
				//thousands of frames (a fixed 0.05 ms step did, which hid every later hitch).
				if (gRunningMedianMilliseconds <= 0.0)
					gRunningMedianMilliseconds = frameMilliseconds;
				else
				{
					const double step = (std::max)(0.02, gRunningMedianMilliseconds * 0.02);
					gRunningMedianMilliseconds += frameMilliseconds > gRunningMedianMilliseconds ? step : -step;
				}

				if (gFrameCount >= 64 &&
					frameMilliseconds > hitchMinimumMilliseconds &&
					frameMilliseconds > gRunningMedianMilliseconds * hitchMedianMultiplier)
				{
					++gHitchCount;
					gLastHitchMilliseconds = frameMilliseconds;
					PerformanceMetrics::Increment(PerformanceMetrics::Counter::FrameHitch);

					const ULONGLONG tick = GetTickCount64();

					if (tick - gLastHitchLogTick >= hitchLogIntervalMilliseconds)
					{
						gLastHitchLogTick = tick;
						logHitch = true;
						hitchMilliseconds = frameMilliseconds;
						medianMilliseconds = gRunningMedianMilliseconds;
						suppressedLogs = gSuppressedHitchLogs;
						gSuppressedHitchLogs = 0;
					}
					else
					{
						++gSuppressedHitchLogs;
					}
				}

				gFrameMilliseconds[gFrameWriteIndex] = static_cast<float>(frameMilliseconds);
				gFrameWriteIndex = (gFrameWriteIndex + 1) % frameWindowSize;
				gFrameCount = (std::min)(gFrameCount + 1, frameWindowSize);
			}

			gLastPresentTicks = now;
		}

		//logged outside the frame lock; at most once per second so a hitch storm cannot make itself worse.
		if (logHitch)
		{
			ShaderInjectorIO::WriteToLogFileWarning(StringHelper::Format(
				"SessionDiagnostics->Hitch: frameMs=%.2f medianMs=%.2f totalHitches=%llu suppressedSinceLastLog=%llu",
				hitchMilliseconds,
				medianMilliseconds,
				static_cast<unsigned long long>(gHitchCount),
				static_cast<unsigned long long>(suppressedLogs)));
		}
	}

	FrameStatistics GetFrameStatistics()
	{
		std::vector<float> samples;
		FrameStatistics statistics{};

		{
			std::lock_guard<std::mutex> lock(gFrameMutex);
			statistics.framesObserved = gFramesObserved;
			statistics.hitchCount = gHitchCount;
			statistics.lastHitchMilliseconds = gLastHitchMilliseconds;

			if (gFirstPresentTicks && gLastPresentTicks)
				statistics.secondsSinceStart = static_cast<double>(gLastPresentTicks - gFirstPresentTicks) / TicksPerMillisecond() / 1000.0;

			samples.reserve(gFrameCount);

			for (size_t index = 0; index < gFrameCount; ++index)
				samples.push_back(gFrameMilliseconds[index]);
		}

		statistics.windowFrames = samples.size();

		if (samples.empty())
			return statistics;

		double total = 0.0;

		for (float sample : samples)
			total += sample;

		std::sort(samples.begin(), samples.end());
		statistics.averageMilliseconds = total / static_cast<double>(samples.size());
		statistics.medianMilliseconds = Percentile(samples, 0.50);
		statistics.p95Milliseconds = Percentile(samples, 0.95);
		statistics.p99Milliseconds = Percentile(samples, 0.99);
		statistics.maximumMilliseconds = samples.back();

		if (statistics.averageMilliseconds > 0.0)
			statistics.averageFramesPerSecond = 1000.0 / statistics.averageMilliseconds;

		return statistics;
	}

	std::vector<Gauge> CollectGauges()
	{
		std::vector<Gauge> gauges;
		gauges.reserve(48);

		HookD3D12::HookRuntimeCounts hook{};
		const bool pipelineCounts = HookD3D12::GetHookRuntimeCounts(hook);
		AddGauge(gauges, "hook.graphicsPipelines", static_cast<double>(hook.graphicsPipelines), pipelineCounts);
		AddGauge(gauges, "hook.streamPipelines", static_cast<double>(hook.streamPipelines), pipelineCounts);
		AddGauge(gauges, "hook.computePipelines", static_cast<double>(hook.computePipelines), pipelineCounts);
		AddGauge(gauges, "hook.uncapturedPipelines", static_cast<double>(hook.uncapturedPipelines), pipelineCounts);
		AddGauge(gauges, "hook.pendingRebuilds", static_cast<double>(hook.pendingRebuilds), pipelineCounts);
		AddGauge(gauges, "hook.loadedShaderTargets", static_cast<double>(hook.loadedShaderTargets), pipelineCounts);
		AddGauge(gauges, "hook.activeReplacementPipelines", static_cast<double>(hook.activeReplacementPipelines), pipelineCounts);
		AddGauge(gauges, "hook.retiredOverrideSnapshots", static_cast<double>(hook.retiredOverrideSnapshots), pipelineCounts);
		AddGauge(gauges, "hook.publishedOverrides", static_cast<double>(hook.publishedOverrides));
		AddGauge(gauges, "hook.commandListStates", static_cast<double>(hook.commandListStates));
		AddGauge(gauges, "hook.knownPipelineStates", static_cast<double>(hook.knownPipelineStates));
		AddGauge(gauges, "hook.untrackedBoundPipelineStates", static_cast<double>(hook.untrackedBoundPipelineStates));
		AddGauge(gauges, "hook.overridesDirty", hook.overridesDirty ? 1.0 : 0.0);
		AddGauge(gauges, "hook.shaderTargetApplyPending", hook.shaderTargetApplyPending ? 1.0 : 0.0);
		AddGauge(gauges, "hook.releasedCapturedPipelines", static_cast<double>(HookD3D12::GetReclaimedCapturedPipelineCount()));
		AddGauge(gauges, "hook.releasingCapturedPipelines", static_cast<double>(HookD3D12::GetReclaimingCapturedPipelineCount()));

		const HookD3D12::RetiredPSODiagnostics retired = HookD3D12::GetRetiredPSODiagnostics();
		AddGauge(gauges, "retiredPSO.pending", static_cast<double>(retired.pendingCount));
		AddGauge(gauges, "retiredPSO.oldestPendingAgeMs", static_cast<double>(retired.oldestPendingAgeMilliseconds));
		AddGauge(gauges, "retiredPSO.retiredTotal", static_cast<double>(retired.retiredTotal));
		AddGauge(gauges, "retiredPSO.releasedTotal", static_cast<double>(retired.releasedTotal));

		const RenderPassRuntime::RuntimeStateCounts runtime = RenderPassRuntime::GetRuntimeStateCounts();
		AddGauge(gauges, "renderPass.commandListStates", static_cast<double>(runtime.commandListStates));
		AddGauge(gauges, "renderPass.configurationSnapshots", static_cast<double>(runtime.configurationSnapshots));
		AddGauge(gauges, "renderPass.shaderTargetBindingSnapshots", static_cast<double>(runtime.shaderTargetBindingSnapshots));
		AddGauge(gauges, "renderPass.shaderPatchBindingSnapshots", static_cast<double>(runtime.shaderPatchBindingSnapshots));
		AddGauge(gauges, "renderPass.publishedShaderTargetBindings", static_cast<double>(runtime.publishedShaderTargetBindings));
		AddGauge(gauges, "renderPass.publishedShaderPatchBindings", static_cast<double>(runtime.publishedShaderPatchBindings));
		AddGauge(gauges, "renderPass.publishedRenderPasses", static_cast<double>(runtime.publishedRenderPasses));
		AddGauge(gauges, "renderPass.commandSignatures", static_cast<double>(runtime.commandSignatures));
		AddGauge(gauges, "renderPass.trackingModeFlags", static_cast<double>(runtime.trackingModeFlags));

		const RenderPassResourceRegistry::RegistryStatistics registry = RenderPassResourceRegistry::GetStatistics();
		AddGauge(gauges, "registry.descriptors", static_cast<double>(registry.descriptorCount));
		AddGauge(gauges, "registry.descriptorHeaps", static_cast<double>(registry.descriptorHeapCount));
		AddGauge(gauges, "registry.fallbackDescriptors", static_cast<double>(registry.fallbackDescriptorCount));
		AddGauge(gauges, "registry.descriptorMetadataRecords", static_cast<double>(registry.descriptorMetadataCount));
		AddGauge(gauges, "registry.descriptorMetadataReclaimed", static_cast<double>(RenderPassResourceRegistry::GetReclaimedDescriptorMetadataCount()));
		AddGauge(gauges, "registry.bufferResources", static_cast<double>(registry.bufferResourceCount));
		AddGauge(gauges, "registry.rootSignatures", static_cast<double>(registry.rootSignatureCount));
		AddGauge(gauges, "registry.descriptorMirrorHeaps", static_cast<double>(registry.descriptorMirrorHeapCount));
		AddGauge(gauges, "registry.descriptorMirrorCapacity", static_cast<double>(registry.descriptorMirrorCapacity));
		AddGauge(gauges, "registry.destroyedHeapsReleased", static_cast<double>(registry.releasedDestroyedDescriptorHeapCount));

		const RenderPassTexturePool::PerformanceStatistics textures = RenderPassTexturePool::GetLastPerformanceStatistics();
		AddGauge(gauges, "texturePool.liveTextures", static_cast<double>(textures.liveTextures));
		AddGauge(gauges, "texturePool.liveMB", static_cast<double>(textures.liveBytes) / (1024.0 * 1024.0));
		AddGauge(gauges, "texturePool.retiredTextures", static_cast<double>(textures.retiredTextures));

		const VideoMemoryMonitor::Snapshot videoMemory = VideoMemoryMonitor::GetSnapshot();
		constexpr double bytesPerMegabyte = 1024.0 * 1024.0;
		AddGauge(gauges, "vram.localBudgetMB", static_cast<double>(videoMemory.localBudgetBytes) / bytesPerMegabyte, videoMemory.available);
		AddGauge(gauges, "vram.localUsageMB", static_cast<double>(videoMemory.localUsageBytes) / bytesPerMegabyte, videoMemory.available);
		AddGauge(gauges, "vram.overBudget", videoMemory.overBudget ? 1.0 : 0.0, videoMemory.available);
		AddGauge(gauges, "vram.nonLocalUsageMB", static_cast<double>(videoMemory.nonLocalUsageBytes) / bytesPerMegabyte, videoMemory.available);
		AddGauge(gauges, "vram.injectorMB", static_cast<double>(videoMemory.injectorBytes) / bytesPerMegabyte);
		AddGauge(gauges, "vram.injectorTexturePoolMB", static_cast<double>(videoMemory.texturePoolBytes) / bytesPerMegabyte);
		AddGauge(gauges, "vram.injectorMipChainMB", static_cast<double>(videoMemory.mipChainBytes) / bytesPerMegabyte);
		AddGauge(gauges, "vram.injectorMipChainSlotMB", static_cast<double>(videoMemory.mipChainSlotBytes) / bytesPerMegabyte);
		AddGauge(gauges, "vram.injectorMipChainRetiredMB", static_cast<double>(videoMemory.mipChainRetiredBytes) / bytesPerMegabyte);
		AddGauge(gauges, "vram.injectorDDSTexturesMB", static_cast<double>(videoMemory.shaderResourceTextureBytes) / bytesPerMegabyte);
		AddGauge(gauges, "memory.systemCommitMB", static_cast<double>(videoMemory.systemCommitBytes) / bytesPerMegabyte, videoMemory.systemMemoryAvailable);
		AddGauge(gauges, "memory.commitLimitMB", static_cast<double>(videoMemory.systemCommitLimitBytes) / bytesPerMegabyte, videoMemory.systemMemoryAvailable);
		AddGauge(gauges, "memory.availablePhysicalMB", static_cast<double>(videoMemory.availablePhysicalBytes) / bytesPerMegabyte, videoMemory.systemMemoryAvailable);
		AddGauge(gauges, "memory.processPrivateGrowthMBPerMinute", videoMemory.processPrivateGrowthMBPerMinute, videoMemory.systemMemoryAvailable);

		const ShaderResourceRuntime::PerformanceStatistics shaderResources = ShaderResourceRuntime::GetLastPerformanceStatistics();
		AddGauge(gauges, "shaderResources.commandLists", static_cast<double>(shaderResources.commandLists));
		AddGauge(gauges, "shaderResources.executionSlots", static_cast<double>(shaderResources.executionSlots));
		AddGauge(gauges, "shaderResources.heapPages", static_cast<double>(shaderResources.heapPages));
		AddGauge(gauges, "shaderResources.descriptorCapacity", static_cast<double>(shaderResources.descriptorCapacity));

		const ShaderInjectorIO::LogStatistics log = ShaderInjectorIO::GetLogStatistics();
		AddGauge(gauges, "log.linesWritten", static_cast<double>(log.linesWritten));
		AddGauge(gauges, "log.errors", static_cast<double>(log.errors));
		AddGauge(gauges, "log.warnings", static_cast<double>(log.warnings));

		PROCESS_MEMORY_COUNTERS_EX memory{};
		memory.cb = sizeof(memory);

		if (GetProcessMemoryInfo(GetCurrentProcess(), reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&memory), sizeof(memory)))
		{
			AddGauge(gauges, "process.privateMB", static_cast<double>(memory.PrivateUsage) / (1024.0 * 1024.0));
			AddGauge(gauges, "process.workingSetMB", static_cast<double>(memory.WorkingSetSize) / (1024.0 * 1024.0));
		}

		DWORD handleCount = 0;

		if (GetProcessHandleCount(GetCurrentProcess(), &handleCount))
			AddGauge(gauges, "process.handles", static_cast<double>(handleCount));

		return gauges;
	}

	std::string FormatGauges(const std::vector<Gauge>& gauges)
	{
		std::ostringstream line;
		line.setf(std::ios::fixed);
		line.precision(0);

		for (const Gauge& gauge : gauges)
		{
			if (!gauge.available)
				continue;

			if (line.tellp() > 0)
				line << ' ';

			//sizes are integers; only the MB gauges need a fractional part.
			if (gauge.value != static_cast<double>(static_cast<uint64_t>(gauge.value)))
			{
				line.precision(1);
				line << gauge.name << '=' << gauge.value;
				line.precision(0);
			}
			else
			{
				line << gauge.name << '=' << gauge.value;
			}
		}

		return line.str();
	}

	void LogReport()
	{
		const FrameStatistics frames = GetFrameStatistics();

		ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
			"SessionDiagnostics->Frames: sessionSeconds=%.0f frames=%llu window=%zu avgMs=%.2f medianMs=%.2f p95Ms=%.2f p99Ms=%.2f maxMs=%.2f avgFPS=%.1f hitches=%llu",
			frames.secondsSinceStart,
			static_cast<unsigned long long>(frames.framesObserved),
			frames.windowFrames,
			frames.averageMilliseconds,
			frames.medianMilliseconds,
			frames.p95Milliseconds,
			frames.p99Milliseconds,
			frames.maximumMilliseconds,
			frames.averageFramesPerSecond,
			static_cast<unsigned long long>(frames.hitchCount)));

		ShaderInjectorIO::WriteToLogFile("SessionDiagnostics->Gauges: " + FormatGauges(CollectGauges()));
	}
} //namespace SessionDiagnostics

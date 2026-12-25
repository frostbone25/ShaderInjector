#include "PerformanceMetrics.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <iomanip>
#include <memory>
#include <mutex>
#include <sstream>
#include <vector>

#include <Windows.h>

#include "Globals.h"
#include "IO/ShaderInjectorIO.h"
#include "Performance/ThreadMetrics.h"
#include "Performance/TimingSnapshot.h"

namespace PerformanceMetrics
{
	constexpr size_t counterCount = static_cast<size_t>(Counter::Count);
	constexpr size_t timingCount = static_cast<size_t>(Timing::Count);
	constexpr double reportIntervalSeconds = 5.0;
	std::mutex gSnapshotMutex;
	PerformanceSnapshot gSnapshot;

	//the registry outlives worker threads so their telemetry stays available for the final report.
	std::mutex& ThreadRegistryMutex()
	{
		static auto* mutex = new std::mutex();
		return *mutex;
	}

	std::vector<std::unique_ptr<ThreadMetrics>>& ThreadRegistry()
	{
		static auto* registry = new std::vector<std::unique_ptr<ThreadMetrics>>();
		return *registry;
	}

	ThreadMetrics& CurrentThreadMetrics()
	{
		thread_local ThreadMetrics* threadMetrics = nullptr;
		if (threadMetrics)
			return *threadMetrics;

		auto ownedMetrics = std::make_unique<ThreadMetrics>();
		threadMetrics = ownedMetrics.get();
		std::lock_guard<std::mutex> lock(ThreadRegistryMutex());
		ThreadRegistry().push_back(std::move(ownedMetrics));
		return *threadMetrics;
	}

	uint64_t QueryCounter()
	{
		LARGE_INTEGER counter{};
		QueryPerformanceCounter(&counter);
		return static_cast<uint64_t>(counter.QuadPart);
	}

	uint64_t QueryFrequency()
	{
		static const uint64_t frequency = []
		{
			LARGE_INTEGER value{};
			QueryPerformanceFrequency(&value);
			return static_cast<uint64_t>(value.QuadPart);
		}();
		return frequency;
	}

	const char* CounterName(Counter counter)
	{
		static constexpr const char* names[] =
		{
			"present",
			"drawInstanced",
			"drawIndexedInstanced",
			"dispatch",
			"executeIndirect",
			"boundaryCandidate",
			"boundaryRecorded",
			"descriptorCopy",
			"descriptorCopySimple",
			"descriptorCopyRegistryHit",
			"descriptorCopySkippedWhilePaused",
			"mipPassAttempted",
			"mipPassSucceeded",
			"mipPassFailed",
			"mipLevelDraw",
			"mipTexels",
			"mipResourceCreated",
			"mipResourceReused",
			"customPassAttempted",
			"customPassSucceeded",
			"replacementPassAttempted",
			"replacementPassSucceeded",
			"shaderResourceBindAttempted",
			"shaderResourceBindSucceeded",
			"descriptorMetadataChanged",
			"descriptorMetadataUnchanged",
			"shaderResourceTableDescriptorsCopied",
			"shaderResourceOverridesCopied",
			"shaderResourceCopyBatches",
			"shaderResourceTableCopySourceMissing",
			"descriptorMirrorCreated",
			"descriptorMirrorCreationFailed",
			"descriptorMirrorDescriptorsWritten",
			"descriptorMirrorSourceMissing",
			"descriptorCopyBatched",
			"descriptorCopyBatchedDescriptors",
			"descriptorCopyContiguousRangesBatched",
			"shaderResourceHeapBind",
			"shaderResourceHeapBindAvoided",
			"shaderResourceHeapRestore",
			"shaderResourceRestoreDeferred",
			"shaderResourceTablesReused",
			"shaderResourceTableDescriptorsReused",
			"shaderResourceRootTableBindAvoided",
			"setPipelineStateSlowPath",
			"pipelineOverrideMapRebuild",
			"replacementBindingRecorded",
			"replacementBindingDeduplicated",
			"frameHitch",
			"renderPassFrameAdvanced",
			"presentWithoutRenderPassWork",
		};

		//keep telemetry labels aligned when a new counter is added to the enum.
		static_assert(sizeof(names) / sizeof(names[0]) == counterCount);

		return names[static_cast<size_t>(counter)];
	}

	const char* TimingName(Timing timing)
	{
		static constexpr const char* names[] =
		{
			"descriptorCopyPropagation",
			"descriptorCopySimplePropagation",
			"descriptorRegistryTrackedPropagation",
			"registerShaderResourceView",
			"setPipelineStateHook",
			"executionHookLookup",
			"presentShaderMaintenance",
			"trackPipelineState",
			"trackDescriptorHeaps",
			"trackRootDescriptorTable",
			"trackGraphicsState",
			"recordExecutionBoundary",
			"buildMipGraphicsState",
			"prepareMipChains",
			"resolveMipPass",
			"ensureMipResources",
			"recordMipGeneration",
			"bindMipDescriptors",
			"restoreMipState",
			"bindShaderResources",
			"restoreShaderResources",
			"executeCustomPass",
			"resolveReplacementPipeline",
			"retireMipSubmissions",
			"cloneShaderResourceTables",
			"applyShaderResourceOverrides",
			"updateDescriptorMirrors",
			"resolveDescriptorMirrorTables",
			"prepareDescriptorCopyBatch",
			"copyDescriptorBatchMetadata",
			"shaderTargetsUI",
			"shaderTargetPSOListUI",
			"rebuildPipelineOverrideMap",
			"applyShaderTargetPSOs",
			"processPendingRebuilds",
			"processRetiredPSOReleases",
			"overlayRender",
			"presentHookTotal",
			"collectDescriptorMetadata",
		};

		static_assert(sizeof(names) / sizeof(names[0]) == timingCount);

		return names[static_cast<size_t>(timing)];
	}

	//only replace the maximum when this sample exceeds the value another thread recorded.
	void UpdateMaximum(std::atomic<uint64_t>& maximumTicks, uint64_t elapsedTicks)
	{
		uint64_t currentMaximum = maximumTicks.load(std::memory_order_relaxed);
		while (currentMaximum < elapsedTicks)
		{
			if (maximumTicks.compare_exchange_weak(currentMaximum, elapsedTicks, std::memory_order_relaxed, std::memory_order_relaxed))
				return;
		}
	}

	void LogSnapshot(uint64_t elapsedTicks)
	{
		std::array<uint64_t, counterCount> counters{};
		std::array<TimingSnapshot, timingCount> timings{};
		size_t metricThreadCount = 0;
		{
			std::lock_guard<std::mutex> lock(ThreadRegistryMutex());
			metricThreadCount = ThreadRegistry().size();

			for (const auto& thread : ThreadRegistry())
			{
				for (size_t counterIndex = 0; counterIndex < counterCount; ++counterIndex)
				{
					//each counter only grows on its owning thread. unsigned subtraction also handles wraparound.
					const uint64_t current = thread->counters[counterIndex].load(std::memory_order_relaxed);
					counters[counterIndex] += current - thread->reportedCounters[counterIndex];
					thread->reportedCounters[counterIndex] = current;
				}

				for (size_t timingIndex = 0; timingIndex < timingCount; ++timingIndex)
				{
					TimingAccumulator& source = thread->timings[timingIndex];
					TimingSnapshot& destination = timings[timingIndex];
					const uint64_t currentInvocations = source.invocations.load(std::memory_order_relaxed);
					destination.invocations += currentInvocations - thread->reportedInvocations[timingIndex];
					thread->reportedInvocations[timingIndex] = currentInvocations;
					destination.samples += source.samples.exchange(0, std::memory_order_relaxed);
					destination.totalTicks += source.totalTicks.exchange(0, std::memory_order_relaxed);
					destination.maximumTicks = (std::max)(destination.maximumTicks, source.maximumTicks.exchange(0, std::memory_order_relaxed));
				}
			}
		}

		const double frequency = static_cast<double>(QueryFrequency());
		const double elapsedSeconds = static_cast<double>(elapsedTicks) / frequency;
		const uint64_t presents = counters[static_cast<size_t>(Counter::Present)];
		double framesPerSecond = 0.0;

		if (elapsedSeconds > 0.0)
			framesPerSecond = static_cast<double>(presents) / elapsedSeconds;

		PerformanceSnapshot snapshot;
		snapshot.available = true;
		snapshot.intervalMilliseconds = elapsedSeconds * 1000.0;
		snapshot.framesPerSecond = framesPerSecond;
		snapshot.presents = presents;
		snapshot.metricThreadCount = metricThreadCount;
		snapshot.counters = counters;
		snapshot.timings = timings;
		snapshot.ticksPerSecond = QueryFrequency();
		{
			std::lock_guard<std::mutex> lock(gSnapshotMutex);
			gSnapshot = snapshot;
		}

		std::ostringstream summary;
		summary << std::fixed << std::setprecision(2)
				<< "PerformanceMetrics->Summary: intervalMs=" << elapsedSeconds * 1000.0
				<< " presents=" << presents
				<< " observedFPS=" << framesPerSecond
				<< " metricThreads=" << metricThreadCount;

		ShaderInjectorIO::WriteToLogFile(summary.str());

		std::ostringstream counterLine;
		counterLine << "PerformanceMetrics->Counters:";

		for (size_t counterIndex = 0; counterIndex < counterCount; ++counterIndex)
		{
			if (!counters[counterIndex] || counterIndex == static_cast<size_t>(Counter::Present))
				continue;

			counterLine << ' ' << CounterName(static_cast<Counter>(counterIndex)) << '=' << counters[counterIndex];
		}

		ShaderInjectorIO::WriteToLogFile(counterLine.str());

		for (size_t timingIndex = 0; timingIndex < timingCount; ++timingIndex)
		{
			const TimingSnapshot& timing = timings[timingIndex];

			if (!timing.invocations)
				continue;

			double averageTicks = 0.0;

			if (timing.samples > 0)
				averageTicks = static_cast<double>(timing.totalTicks) / timing.samples;

			const double averageMicroseconds = averageTicks * 1000000.0 / frequency;
			const double maximumMicroseconds = static_cast<double>(timing.maximumTicks) * 1000000.0 / frequency;
			const double estimatedTotalMilliseconds = averageTicks * timing.invocations * 1000.0 / frequency;
			double oneThreadPercent = 0.0;

			if (elapsedSeconds > 0.0)
				oneThreadPercent = estimatedTotalMilliseconds / (elapsedSeconds * 1000.0) * 100.0;

			std::ostringstream timingLine;
			timingLine << std::fixed << std::setprecision(2)
					   << "PerformanceMetrics->Timing: name=" << TimingName(static_cast<Timing>(timingIndex))
					   << " calls=" << timing.invocations
					   << " samples=" << timing.samples
					   << " estimatedTotalMs=" << estimatedTotalMilliseconds
					   << " averageUs=" << averageMicroseconds
					   << " maximumUs=" << maximumMicroseconds
					   << " oneThreadPercent=" << oneThreadPercent;

			ShaderInjectorIO::WriteToLogFile(timingLine.str());
		}
	}

	void Increment(Counter counter, uint64_t amount)
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return;

		auto& value = CurrentThreadMetrics().counters[static_cast<size_t>(counter)];
		//only this thread writes the counter; reporters read its cumulative value.
		value.store(value.load(std::memory_order_relaxed) + amount, std::memory_order_relaxed);
	}

	PerformanceSnapshot GetSnapshot()
	{
		std::lock_guard<std::mutex> lock(gSnapshotMutex);
		return gSnapshot;
	}

	ScopedTimer::ScopedTimer(Timing timing, uint32_t sampleEvery)
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return;

		TimingAccumulator& accumulator = CurrentThreadMetrics().timings[static_cast<size_t>(timing)];
		timingAccumulator = &accumulator;
		const uint64_t sequence = accumulator.invocations.load(std::memory_order_relaxed);
		accumulator.invocations.store(sequence + 1, std::memory_order_relaxed);

		if (sampleEvery <= 1)
			sampled = true;
		else if ((sampleEvery & (sampleEvery - 1)) == 0)
			sampled = (sequence & (sampleEvery - 1)) == 0;
		else
			sampled = sequence % sampleEvery == 0;

		if (sampled)
			startTicks = QueryCounter();
	}

	ScopedTimer::~ScopedTimer()
	{
		if (!sampled || !timingAccumulator)
			return;

		const uint64_t elapsedTicks = QueryCounter() - startTicks;
		TimingAccumulator& accumulator = *timingAccumulator;
		accumulator.samples.fetch_add(1, std::memory_order_relaxed);
		accumulator.totalTicks.fetch_add(elapsedTicks, std::memory_order_relaxed);
		UpdateMaximum(accumulator.maximumTicks, elapsedTicks);
	}

	bool RecordPresentAndMaybeLog()
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return false;

		Increment(Counter::Present);
		static std::atomic<uint64_t> lastReportTicks = 0;
		static std::mutex reportMutex;

		const uint64_t now = QueryCounter();
		uint64_t last = lastReportTicks.load(std::memory_order_relaxed);

		if (!last)
		{
			lastReportTicks.compare_exchange_strong(
				last,
				now,
				std::memory_order_relaxed,
				std::memory_order_relaxed);
			return false;
		}

		const uint64_t intervalTicks = static_cast<uint64_t>(reportIntervalSeconds * static_cast<double>(QueryFrequency()));

		if (now - last < intervalTicks || !reportMutex.try_lock())
			return false;

		std::lock_guard<std::mutex> reportLock(reportMutex, std::adopt_lock);
		last = lastReportTicks.load(std::memory_order_relaxed);

		if (now - last < intervalTicks)
			return false;

		lastReportTicks.store(now, std::memory_order_relaxed);
		LogSnapshot(now - last);
		return true;
	}
} //namespace PerformanceMetrics

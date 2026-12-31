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

	//the hooks below make about 100,000 telemetry calls a frame, which cost 0.3 ms of frame time when every one was
	//recorded. They are recorded for one frame in this many and the report scales them up. The interval is odd so
	//frame generation, which presents twice per rendered frame, cannot line up with it.
	constexpr uint64_t hotCallFrameInterval = 7;
	std::atomic<bool> gRecordHotCalls = true;
	std::atomic<uint64_t> gReportFrames = 0;
	std::atomic<uint64_t> gReportHotCallFrames = 0;

	//counters that fire for every draw, pipeline bind or descriptor copy. Everything else is counted exactly.
	constexpr bool IsHotCounter(Counter counter)
	{
		switch (counter)
		{
			case Counter::DrawInstanced:
			case Counter::DrawIndexedInstanced:
			case Counter::Dispatch:
			case Counter::ExecuteIndirect:
			case Counter::ExecutionBoundaryCandidate:
			case Counter::ExecutionBoundaryRecorded:
			case Counter::DescriptorCopy:
			case Counter::DescriptorCopySimple:
			case Counter::DescriptorCopyRegistryHit:
			case Counter::DescriptorCopySkippedWhilePaused:
			case Counter::BufferViewNotRecorded:
			case Counter::DescriptorMetadataChanged:
			case Counter::DescriptorMetadataUnchanged:
			case Counter::DescriptorMirrorDescriptorsWritten:
			case Counter::DescriptorCopyBatched:
			case Counter::DescriptorCopyBatchedDescriptors:
			case Counter::DescriptorCopyContiguousRangesBatched:
			case Counter::ReplacementBindingRecorded:
			case Counter::ReplacementBindingDeduplicated:
				return true;
			default:
				return false;
		}
	}

	//the timers of the same hooks.
	constexpr bool IsHotTiming(Timing timing)
	{
		switch (timing)
		{
			case Timing::DescriptorCopyPropagation:
			case Timing::DescriptorCopySimplePropagation:
			case Timing::DescriptorRegistryTrackedPropagation:
			case Timing::RegisterShaderResourceView:
			case Timing::UpdateDescriptorMirrors:
			case Timing::SetPipelineStateHook:
			case Timing::ExecutionHookLookup:
			case Timing::TrackPipelineState:
			case Timing::TrackDescriptorHeaps:
			case Timing::TrackRootDescriptorTable:
			case Timing::TrackGraphicsState:
			case Timing::RecordExecutionBoundary:
				return true;
			default:
				return false;
		}
	}

	//each present ends one frame of hook calls and decides whether the next one is recorded.
	void AdvanceHotCallFrame()
	{
		static std::atomic<uint64_t> frameCount = 0;
		gReportFrames.fetch_add(1, std::memory_order_relaxed);

		if (gRecordHotCalls.load(std::memory_order_relaxed))
			gReportHotCallFrames.fetch_add(1, std::memory_order_relaxed);

		const uint64_t frame = frameCount.fetch_add(1, std::memory_order_relaxed) + 1;
		gRecordHotCalls.store(frame % hotCallFrameInterval == 0, std::memory_order_relaxed);
	}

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
			"bufferViewNotRecorded",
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
			"presentFromPacingThread",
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

		//turn the recorded frames of hot calls into totals for the whole window.
		const uint64_t reportFrames = gReportFrames.exchange(0, std::memory_order_relaxed);
		const uint64_t reportHotCallFrames = gReportHotCallFrames.exchange(0, std::memory_order_relaxed);

		if (reportHotCallFrames && reportFrames > reportHotCallFrames)
		{
			for (size_t counterIndex = 0; counterIndex < counterCount; ++counterIndex)
				if (IsHotCounter(static_cast<Counter>(counterIndex)))
					counters[counterIndex] = counters[counterIndex] * reportFrames / reportHotCallFrames;

			for (size_t timingIndex = 0; timingIndex < timingCount; ++timingIndex)
				if (IsHotTiming(static_cast<Timing>(timingIndex)))
					timings[timingIndex].invocations = timings[timingIndex].invocations * reportFrames / reportHotCallFrames;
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
				<< " metricThreads=" << metricThreadCount
				<< " hotCallFrames=" << reportHotCallFrames;

		//this runs on the present thread, so the whole report goes out as one write instead of one per line.
		std::vector<std::string> lines;
		lines.reserve(timingCount + 2);
		lines.push_back(summary.str());

		std::ostringstream counterLine;
		counterLine << "PerformanceMetrics->Counters:";

		for (size_t counterIndex = 0; counterIndex < counterCount; ++counterIndex)
		{
			if (!counters[counterIndex] || counterIndex == static_cast<size_t>(Counter::Present))
				continue;

			counterLine << ' ' << CounterName(static_cast<Counter>(counterIndex)) << '=' << counters[counterIndex];
		}

		lines.push_back(counterLine.str());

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

			lines.push_back(timingLine.str());
		}

		ShaderInjectorIO::WriteLinesToLogFile(lines);
	}

	//the recording halves stay out of line so the checks in front of them inline into the hooks; a skipped call
	//then costs well under a nanosecond.
	__declspec(noinline) void RecordIncrement(Counter counter, uint64_t amount)
	{
		auto& value = CurrentThreadMetrics().counters[static_cast<size_t>(counter)];
		//only this thread writes the counter; reporters read its cumulative value.
		value.store(value.load(std::memory_order_relaxed) + amount, std::memory_order_relaxed);
	}

	void Increment(Counter counter, uint64_t amount)
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return;

		if (IsHotCounter(counter) && !gRecordHotCalls.load(std::memory_order_relaxed))
			return;

		RecordIncrement(counter, amount);
	}

	PerformanceSnapshot GetSnapshot()
	{
		std::lock_guard<std::mutex> lock(gSnapshotMutex);
		return gSnapshot;
	}

	//count this call and return the accumulator when it should also be timed.
	__declspec(noinline) TimingAccumulator* CountTimedCall(Timing timing, uint32_t sampleEvery, uint64_t& startTicks)
	{
		TimingAccumulator& accumulator = CurrentThreadMetrics().timings[static_cast<size_t>(timing)];
		const uint64_t sequence = accumulator.invocations.load(std::memory_order_relaxed);
		accumulator.invocations.store(sequence + 1, std::memory_order_relaxed);

		if (sampleEvery > 1 && sequence % sampleEvery != 0)
			return nullptr;

		startTicks = QueryCounter();

		return &accumulator;
	}

	__declspec(noinline) void RecordTimedCall(TimingAccumulator& accumulator, uint64_t startTicks)
	{
		const uint64_t elapsedTicks = QueryCounter() - startTicks;
		accumulator.samples.fetch_add(1, std::memory_order_relaxed);
		accumulator.totalTicks.fetch_add(elapsedTicks, std::memory_order_relaxed);
		UpdateMaximum(accumulator.maximumTicks, elapsedTicks);
	}

	ScopedTimer::ScopedTimer(Timing timing, uint32_t sampleEvery)
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return;

		if (IsHotTiming(timing) && !gRecordHotCalls.load(std::memory_order_relaxed))
			return;

		timingAccumulator = CountTimedCall(timing, sampleEvery, startTicks);
	}

	ScopedTimer::~ScopedTimer()
	{
		if (timingAccumulator)
			RecordTimedCall(*timingAccumulator, startTicks);
	}

	bool RecordPresentAndMaybeLog()
	{
		if (!Globals::gPerformanceTelemetryEnabled)
			return false;

		Increment(Counter::Present);
		AdvanceHotCallFrame();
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

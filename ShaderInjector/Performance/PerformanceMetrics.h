#pragma once
#include "Enum/PerformanceMetricsCounter.h"
#include "Enum/PerformanceMetricsTiming.h"
#include "Performance/TimingAccumulator.h"
#include "Performance/PerformanceSnapshot.h"

#include <cstdint>

namespace PerformanceMetrics
{
	//counters and timers of the per-draw, per-bind and per-descriptor-copy hooks record one frame in seven, and the
	//report scales them to the full window: read those as estimates. All others are exact.
	void Increment(Counter counter, uint64_t amount = 1);
	PerformanceSnapshot GetSnapshot();
	const char* CounterName(Counter counter);
	const char* TimingName(Timing timing);

	//hot paths count every call, but only sampled calls read the clock twice.
	class ScopedTimer
	{
		//set only when this call is being timed.
		TimingAccumulator* timingAccumulator = nullptr;
		uint64_t startTicks = 0;

	  public:
		explicit ScopedTimer(Timing timing, uint32_t sampleEvery = 1);
		~ScopedTimer();

		ScopedTimer(const ScopedTimer&) = delete;
		ScopedTimer& operator=(const ScopedTimer&) = delete;
	};

	//the present hook records a frame and writes a combined report every five seconds.
	bool RecordPresentAndMaybeLog();
} //namespace PerformanceMetrics

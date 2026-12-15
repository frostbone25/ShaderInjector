#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

//Session-level diagnostics: present-to-present frame timing (always on, a few nanoseconds per frame),
//hitch detection, and "gauges" - the current size of every container that can grow while the game
//runs. Gauges are what separate a constant per-frame cost from a cost that scales with session length.
namespace SessionDiagnostics
{
	struct Gauge
	{
		std::string name;
		double value = 0.0;
		//false when the value could not be read without blocking (it is then omitted from logs).
		bool available = true;
	};

	struct FrameStatistics
	{
		uint64_t framesObserved = 0;
		size_t windowFrames = 0;
		double averageMilliseconds = 0.0;
		double medianMilliseconds = 0.0;
		double p95Milliseconds = 0.0;
		double p99Milliseconds = 0.0;
		double maximumMilliseconds = 0.0;
		double averageFramesPerSecond = 0.0;
		uint64_t hitchCount = 0;
		double lastHitchMilliseconds = 0.0;
		double secondsSinceStart = 0.0;
	};

	//call once per Present (before the original Present); records the CPU frame interval.
	void RecordPresent();

	//statistics over the most recent frames (up to 1024).
	FrameStatistics GetFrameStatistics();

	//sizes of long-lived containers and process memory. Never blocks on a contended lock.
	std::vector<Gauge> CollectGauges();

	//writes frame statistics and gauges to the log; called with the five-second telemetry report.
	void LogReport();

	//a one-line, log-friendly rendering of the current gauges.
	std::string FormatGauges(const std::vector<Gauge>& gauges);
} //namespace SessionDiagnostics

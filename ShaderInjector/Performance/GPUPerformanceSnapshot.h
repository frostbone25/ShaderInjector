#pragma once

#include <cstdint>
#include <vector>

#include "Performance/PassTimingSnapshot.h"

namespace RenderPassGPUProfiler
{
	struct PerformanceSnapshot
	{
		bool available = false;
		uint64_t timingFrameInterval = 0;
		std::vector<PassTimingSnapshot> passes;
	};
}

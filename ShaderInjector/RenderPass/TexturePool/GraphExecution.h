#pragma once

#include <cstdint>

namespace RenderPassTexturePool
{
	//the last run of one render-pass graph anchor, to recognize when the same graph starts the next rendered frame.
	struct GraphExecution
	{
		uint64_t frameIndex = 0;
		uint64_t submissionCount = 0;
	};
} //namespace RenderPassTexturePool

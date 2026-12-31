#pragma once

#include <atomic>
#include <cstdint>

#include "RenderPass/ActiveViewRegion.h"

namespace RenderPassRuntime
{
	//the last reference size an execution anchor's relative runtime textures followed: the game's scene-buffer size
	//when the anchor's render target or u0 output is readable, otherwise the largest view extent seen so far. that
	//maximum is only right while the view changes inside one buffer: the game also reallocates its buffers, smaller
	//too, when the resolution setting changes. records live for the whole session (plans hold raw pointers) and are
	//only zeroed when the swap chain resizes.
	struct AnchorExtentRecord
	{
		std::atomic<uint32_t> width = 0;
		std::atomic<uint32_t> height = 0;
	};

	//the full-resolution extent of one anchor execution and the part of it the game renders this time.
	struct AnchorView
	{
		uint32_t referenceWidth = 0;
		uint32_t referenceHeight = 0;
		RenderPass::ActiveViewRegion activeRegion;
	};
} //namespace RenderPassRuntime

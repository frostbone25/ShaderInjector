#pragma once

#include <atomic>
#include <cstdint>

namespace RenderPassRuntime
{
	//the last reference size an execution anchor's relative runtime textures followed: the game's scene-buffer size
	//when the anchor's render target or u0 output is readable, otherwise the largest view extent seen so far (dynamic
	//resolution keeps the buffer at full size and only shrinks the view, so that maximum converges on it). records
	//live for the whole session (plans hold raw pointers) and are only zeroed when the swap chain resizes.
	struct AnchorExtentRecord
	{
		std::atomic<uint32_t> width = 0;
		std::atomic<uint32_t> height = 0;
	};
} //namespace RenderPassRuntime

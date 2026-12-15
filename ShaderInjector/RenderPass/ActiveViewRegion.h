#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace RenderPass
{
	//the part of a full-size runtime texture that the game's view covers this frame. dynamic resolution shrinks this
	//fraction while the texture keeps its reference size, so passes limit their dispatch or viewport to it.
	struct ActiveViewRegion
	{
		float fractionX = 1.0f;
		float fractionY = 1.0f;

		bool IsFull() const
		{
			return fractionX >= 1.0f && fractionY >= 1.0f;
		}
	};

	//scale a texture extent to the active region. round up and keep one guard texel so odd downscale factors and
	//bilinear footprints at the view edge never miss the last covered row or column.
	inline uint32_t ScaleExtentToActiveRegion(uint32_t extent, float fraction)
	{
		if (!extent || !(fraction < 1.0f))
			return extent;
		const double scaled = std::ceil(static_cast<double>(extent) * (std::max)(0.0f, fraction)) + 1.0;
		return (std::min)(extent, (std::max)(1u, static_cast<uint32_t>(scaled)));
	}
} //namespace RenderPass

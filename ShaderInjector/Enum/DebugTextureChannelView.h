#pragma once

#include <cstdint>

namespace DebugTextureCapture
{
	//applied through the preview SRV's component mapping, so switching never touches the captured texels.
	enum class ChannelView : uint32_t
	{
		RGBA,
		RGB,
		Red,
		Green,
		Blue,
		Alpha,
	};
} //namespace DebugTextureCapture

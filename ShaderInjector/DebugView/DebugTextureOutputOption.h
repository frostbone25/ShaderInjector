#pragma once

#include <cstdint>
#include <string>

namespace DebugTextureCapture
{
	//one selectable output of a render pass, in the order the capture hook resolves Selection::outputIndex.
	struct OutputOption
	{
		std::string label;
		//runtime texture id, or empty for a bound game render target.
		std::string resourceId;
		bool mipChainOutput = false;
		bool gameRenderTarget = false;
		uint32_t renderTargetSlot = 0;
	};
} //namespace DebugTextureCapture

#pragma once

#include <cstdint>
#include <string>

#include "Enum/DebugTextureSourceKind.h"

namespace DebugTextureCapture
{
	//the source the Debug section asked for; published to render threads as an immutable request.
	struct Selection
	{
		SourceKind kind = SourceKind::None;
		//shader target name, render pass id, or runtime texture id.
		std::string id;
		//shader target: render target slot. render pass: entry from GetRenderPassOutputs.
		uint32_t outputIndex = 0;
		//which execution of the source within a frame is copied (0 = first).
		uint32_t occurrence = 0;
		//copy every execution so the preview shows the frame's last one; costs one copy per execution.
		bool everyOccurrence = false;
		//false keeps the last captured image without recording more copies.
		bool live = true;
	};
} //namespace DebugTextureCapture

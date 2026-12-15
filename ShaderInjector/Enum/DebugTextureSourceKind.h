#pragma once

#include <cstdint>

namespace DebugTextureCapture
{
	//what the Debug section previews; None stops every capture hook.
	enum class SourceKind : uint32_t
	{
		None,
		ShaderTarget,
		RenderPass,
		RenderTexture,
	};
} //namespace DebugTextureCapture

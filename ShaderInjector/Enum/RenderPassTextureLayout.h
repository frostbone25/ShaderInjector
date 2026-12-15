#pragma once

#include "JsonHelper.h"

namespace RenderPass
{
	//how a pass's relative runtime textures map to the screen under dynamic resolution.
	enum class TextureLayout
	{
		//Unreal's scene-buffer layout: the texture spans the full-size scene buffer and only the view rectangle holds
		//this frame. the pass dispatches/shades only that active region (cost follows the rendered resolution).
		SceneBuffer,
		//the whole texture maps to the view (texel / size is a view UV) and is written whole every frame. resolution
		//independent: the cost stays fixed while dynamic resolution moves, and temporal reprojection needs no view rectangle.
		ViewLocal,
	};

	NLOHMANN_JSON_SERIALIZE_ENUM(TextureLayout,
								 {
									 {TextureLayout::SceneBuffer, "SceneBuffer"},
									 {TextureLayout::ViewLocal, "ViewLocal"},
								 })
} //namespace RenderPass

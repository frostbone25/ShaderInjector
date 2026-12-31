#pragma once

#include <cstddef>
#include <cstdint>

#include <d3d12.h>

namespace RenderPassTexturePool
{
	//restore the previous input overrides when one graph execution scope ends.
	class ScopedInputTextureOverrides
	{
		size_t previousCount = 0;
		ID3D12GraphicsCommandList* previousCommandList = nullptr;

	  public:
		//graphKey names the anchor that runs the graph (0 = none); a repeated key can start a new rendered frame.
		explicit ScopedInputTextureOverrides(ID3D12GraphicsCommandList* commandList = nullptr, uint64_t graphKey = 0);
		~ScopedInputTextureOverrides();
		ScopedInputTextureOverrides(const ScopedInputTextureOverrides&) = delete;
		ScopedInputTextureOverrides& operator=(const ScopedInputTextureOverrides&) = delete;
	};
} //namespace RenderPassTexturePool

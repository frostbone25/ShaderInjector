#pragma once

#include <d3d12.h>

namespace HookD3D12
{
	//what the overlay needs for each back buffer of the swap chain.
	struct FrameContext
	{
		ID3D12Resource* renderTargetResource = nullptr;
		D3D12_CPU_DESCRIPTOR_HANDLE renderTargetViewHandle = {};
	};

	//what one drawing of the overlay uses until the GPU has finished it. There are more of these than back buffers:
	//the GPU can be several frames behind, and a menu that waits for its back buffer's last drawing would flicker.
	struct OverlayDrawSlot
	{
		ID3D12CommandAllocator* commandAllocator = nullptr;
		UINT64 fenceValue = 0;
	};

	constexpr UINT overlayDrawSlotCount = 16;
} //namespace HookD3D12

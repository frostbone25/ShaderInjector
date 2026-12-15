#pragma once

#include <cstdint>

#include <d3d12.h>

//Video-memory budget tracking. When a process's local (VRAM) usage exceeds the budget the OS gives it,
//the video memory manager demotes allocations to system memory and the GPU reads them over PCIe: frame
//times rise by an order of magnitude and stay there (the "fine on boot, 5 FPS later" pattern in large
//levels). The monitor makes that state visible (gauges, log warning, overlay) and reports how much of the
//usage is the injector's own textures.
namespace VideoMemoryMonitor
{
	struct Snapshot
	{
		bool available = false;
		//DXGI_MEMORY_SEGMENT_GROUP_LOCAL (dedicated VRAM on a discrete GPU).
		uint64_t localBudgetBytes = 0;
		uint64_t localUsageBytes = 0;
		//DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL (system memory the GPU can use).
		uint64_t nonLocalBudgetBytes = 0;
		uint64_t nonLocalUsageBytes = 0;
		//injector-owned VRAM, by owner.
		uint64_t texturePoolBytes = 0;
		uint64_t mipChainBytes = 0;
		uint64_t mipChainSlotBytes = 0;
		uint64_t mipChainRetiredBytes = 0;
		uint64_t shaderResourceTextureBytes = 0;
		uint64_t injectorBytes = 0;
		bool overBudget = false;

		//system memory (refreshed every few seconds). Commit is what Windows must back with RAM + pagefile; a
		//system-managed pagefile grows on disk when commit approaches the limit, and the limit grows with it.
		bool systemMemoryAvailable = false;
		uint64_t processPrivateBytes = 0;
		uint64_t systemCommitBytes = 0;
		uint64_t systemCommitLimitBytes = 0;
		uint64_t availablePhysicalBytes = 0;
		//process private bytes growth over the last logged minute (signed, MB per minute).
		double processPrivateGrowthMBPerMinute = 0.0;
	};

	//Present thread: refreshes the snapshot at most twice per second and logs budget transitions.
	void Update(ID3D12Device* device);

	//latest snapshot (cheap copy under a small lock).
	Snapshot GetSnapshot();
} //namespace VideoMemoryMonitor

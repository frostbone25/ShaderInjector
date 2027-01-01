//SwapChainVTableBindings.cpp
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <wrl/client.h>

//custom
#include "SwapChainVTableBindings.h"
#include "../VTableIndex.h"

namespace HookD3D12
{
	//the last method the injector itself needs to find in a swap chain's table.
	static constexpr size_t gRequiredMethodCount = VTableIndex::indexPresent1 + 1;

	//returns how many bytes can be read from this address, up to the requested amount.
	static size_t GetReadableByteCount(const void* address, size_t requestedByteCount)
	{
		constexpr DWORD readableProtection =
			PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
			PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;

		const uintptr_t begin = reinterpret_cast<uintptr_t>(address);
		const uintptr_t end = begin + requestedByteCount;
		uintptr_t current = begin;

		while (current < end)
		{
			MEMORY_BASIC_INFORMATION region = {};

			if (VirtualQuery(reinterpret_cast<const void*>(current), &region, sizeof(region)) == 0)
				break;

			if (region.State != MEM_COMMIT || (region.Protect & readableProtection) == 0 || (region.Protect & PAGE_GUARD) != 0)
				break;

			current = reinterpret_cast<uintptr_t>(region.BaseAddress) + region.RegionSize;
		}

		return static_cast<size_t>((std::min)(current, end) - begin);
	}

	bool SwapChainVTableBindings::MirrorVTable(void** source, Binding& binding)
	{
		if (!source)
			return false;

		//nothing in the object states how long its table is, so copy a fixed span that is much larger than
		//any swap-chain class. extra entries are never called and simply match what the original memory holds.
		const size_t methodCount = GetReadableByteCount(source, mirroredMethodCount * sizeof(void*)) / sizeof(void*);

		if (methodCount < gRequiredMethodCount)
			return false;

		size_t prefixCount = mirroredPrefixCount;

		while (prefixCount > 0 && GetReadableByteCount(source - prefixCount, prefixCount * sizeof(void*)) < prefixCount * sizeof(void*))
			--prefixCount;

		//unreadable entries stay null instead of holding leftover heap contents.
		binding.storage = std::make_unique<void*[]>(mirroredPrefixCount + mirroredMethodCount);
		binding.mirroredVTable = binding.storage.get() + mirroredPrefixCount;
		std::memcpy(binding.mirroredVTable - prefixCount, source - prefixCount, (prefixCount + methodCount) * sizeof(void*));

		return true;
	}

	SwapChainVTableBindings::InstallResult SwapChainVTableBindings::Install(IDXGISwapChain3* swapChain, const SwapChainMethodTargets& hooks, SwapChainMethodTargets& outOriginals)
	{
		if (!swapChain)
			return InstallResult::Failed;

		//releasing a swap chain can wait for its presenter thread, which may need the lock to finish its
		//last call. this reference is declared first so that it is released after the lock.
		Microsoft::WRL::ComPtr<IDXGISwapChain3> previousSwapChain;
		std::lock_guard<std::mutex> lock(mutex);

		if (active && active->swapChain == swapChain && *reinterpret_cast<void***>(swapChain) == active->mirroredVTable)
		{
			outOriginals = active->originals;
			return InstallResult::AlreadyInstalled;
		}

		previousSwapChain.Attach(DetachActiveLocked());

		std::unique_ptr<Binding> binding = std::make_unique<Binding>();
		binding->swapChain = swapChain;
		binding->originalVTable = *reinterpret_cast<void***>(swapChain);

		if (!MirrorVTable(binding->originalVTable, *binding))
			return InstallResult::Failed;

		binding->originals.present = binding->originalVTable[VTableIndex::indexPresent];
		binding->originals.present1 = binding->originalVTable[VTableIndex::indexPresent1];
		binding->originals.resizeBuffers = binding->originalVTable[VTableIndex::indexResizeBuffers];

		binding->mirroredVTable[VTableIndex::indexPresent] = hooks.present;
		binding->mirroredVTable[VTableIndex::indexPresent1] = hooks.present1;
		binding->mirroredVTable[VTableIndex::indexResizeBuffers] = hooks.resizeBuffers;

		//publish the binding before making the private table visible
		//to other threads that may already be presenting this swap chain.
		swapChain->AddRef();
		outOriginals = binding->originals;
		active = binding.get();
		bindings.push_back(std::move(binding));

		InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(swapChain), active->mirroredVTable);

		return InstallResult::Installed;
	}

	void SwapChainVTableBindings::RestoreActive()
	{
		Microsoft::WRL::ComPtr<IDXGISwapChain3> previousSwapChain;
		std::lock_guard<std::mutex> lock(mutex);
		previousSwapChain.Attach(DetachActiveLocked());
	}

	IDXGISwapChain3* SwapChainVTableBindings::DetachActiveLocked()
	{
		if (!active)
			return nullptr;

		//another overlay may have replaced our table after installation. only
		//restore the pointer when this object still owns the active table.
		InterlockedCompareExchangePointer(reinterpret_cast<PVOID volatile*>(active->swapChain), active->originalVTable, active->mirroredVTable);

		IDXGISwapChain3* swapChain = active->swapChain;
		active = nullptr;
		return swapChain;
	}

	bool SwapChainVTableBindings::FindOriginals(IDXGISwapChain3* swapChain, SwapChainMethodTargets& outOriginals, bool& isActive) const
	{
		std::lock_guard<std::mutex> lock(mutex);

		//search newest first: a new swap chain can be created at the address of one that is gone.
		for (auto binding = bindings.rbegin(); binding != bindings.rend(); ++binding)
		{
			if ((*binding)->swapChain != swapChain)
				continue;

			outOriginals = (*binding)->originals;
			isActive = binding->get() == active;
			return true;
		}

		return false;
	}
} //namespace HookD3D12

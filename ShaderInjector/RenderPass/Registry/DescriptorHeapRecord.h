#pragma once

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>

#include <d3d12.h>
#include <wrl/client.h>

#include "RenderPass/Registry/DescriptorPage.h"

namespace RenderPassResourceRegistry
{
	//index a game's descriptor heap and own the metadata pages attached to it.
	struct DescriptorHeapRecord
	{
		ID3D12DescriptorHeap* identity = nullptr;
		SIZE_T start = 0;
		SIZE_T end = 0;
		UINT descriptorCount = 0;
		UINT descriptorIncrementSize = 0;
		//log2 of descriptorIncrementSize when it is a power of two (every shipping driver), else UINT32_MAX:
		//descriptor-copy hooks turn handles into slot indices thousands of times per frame.
		uint32_t descriptorIncrementShift = UINT32_MAX;
		uint64_t heapGeneration = 0;
		//changes outside a mirrored page write; those bump DescriptorPage::contentRevision, which no other thread shares.
		std::atomic<uint64_t> contentRevision{0};
		D3D12_DESCRIPTOR_HEAP_TYPE type = D3D12_DESCRIPTOR_HEAP_TYPE_NUM_TYPES;
		bool shaderVisible = false;
		//only a heap captured at creation can prove that unwritten slots were originally empty.
		bool descriptorContentsObservedFromCreation = false;
		//this CPU-only heap mirrors descriptor contents, not the textures or buffers they reference.
		Microsoft::WRL::ComPtr<ID3D12DescriptorHeap> descriptorMirror;
		D3D12_CPU_DESCRIPTOR_HANDLE mirrorStart{};
		std::unique_ptr<std::atomic<DescriptorPage*>[]> pages;
		size_t pageCount = 0;
		std::atomic<size_t> trackedDescriptorCount{0};
		//sticky once any page holds a deferred source.
		std::atomic<bool> containsDeferredSources{false};
		std::atomic<bool> active{true};
		//a copy into this shader-visible heap was skipped while the injector was disabled: its mirror and
		//metadata are untrusted (readers refuse the heap) until the present thread invalidates every slot.
		std::atomic<bool> untrackedWritesPending{false};
		//sticky once any write went unobserved: pages created later cannot assume empty-from-creation slots.
		std::atomic<bool> untrackedWritesObserved{false};

		~DescriptorHeapRecord()
		{
			if (!pages)
				return;
			for (size_t pageIndex = 0; pageIndex < pageCount; ++pageIndex)
				delete pages[pageIndex].load(std::memory_order_relaxed);
		}
	};
} //namespace RenderPassResourceRegistry

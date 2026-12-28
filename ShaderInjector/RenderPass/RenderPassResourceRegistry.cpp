#include "RenderPassResourceRegistry.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <iterator>
#include <functional>
#include <limits>
#include <map>
#include <memory>
#include <mutex>
#include <shared_mutex>
#include <tuple>
#include <unordered_map>
#include <utility>
#include <vector>

#include "Performance/PerformanceMetrics.h"
#include "RenderPass/Registry/DescriptorCopyBatch.h"
#include "RenderPass/Registry/DescriptorCopySegment.h"
#include "RenderPass/Registry/DescriptorHeapLookupCache.h"
#include "RenderPass/Registry/DescriptorHeapRecord.h"
#include "RenderPass/Registry/DescriptorPage.h"
#include "RenderPass/Registry/DescriptorRangeLayout.h"
#include "RenderPass/Registry/RootParameterLayout.h"
#include "RenderPass/Registry/RootSignatureLayout.h"
#include "RenderPass/Registry/ScopedDescriptorMirrorOperation.h"

namespace RenderPassResourceRegistry
{
	thread_local bool descriptorMirrorOperationActive = false;

	//once a mirror exists, keep it live across UI toggles without forcing diagnostic metadata to stay active.
	std::atomic<bool> descriptorMirroringActive{false};

	ScopedDescriptorMirrorOperation::ScopedDescriptorMirrorOperation()
	{
		previousState = descriptorMirrorOperationActive;

		descriptorMirrorOperationActive = true;
	}

	ScopedDescriptorMirrorOperation::~ScopedDescriptorMirrorOperation()
	{
		descriptorMirrorOperationActive = previousState;
	}

	bool IsInsideDescriptorMirrorOperation()
	{
		return descriptorMirrorOperationActive;
	}

	bool IsDescriptorMirroringActive()
	{
		return descriptorMirroringActive.load(std::memory_order_relaxed);
	}

	//written only by the present thread; see SetShaderVisibleDescriptorTrackingPaused.
	std::atomic<bool> gShaderVisibleDescriptorTrackingPaused{false};
	//any heap has untrackedWritesPending set; lets the present thread skip the heap walk on normal frames.
	std::atomic<bool> gUntrackedDescriptorHeapsPending{false};

	bool IsShaderVisibleDescriptorTrackingPaused()
	{
		return gShaderVisibleDescriptorTrackingPaused.load(std::memory_order_relaxed);
	}

	std::shared_mutex gDescriptorMutex;
	std::shared_mutex gDescriptorHeapMutex;
	std::shared_mutex gResourceMutex;
	std::shared_mutex gRootSignatureMutex;
	//fixed metadata pages let recording threads copy descriptors without sharing one large array.
	constexpr UINT maximumExactDescriptorRangeScan = 16;
	//Declared before every shared owner so the counter remains alive while
	//descriptor records are released during DLL shutdown.
	std::atomic<size_t> gLiveDescriptorMetadataCount{0};
	std::map<SIZE_T, std::shared_ptr<DescriptorHeapRecord>> gDescriptorHeaps;
	std::atomic<uint64_t> gDescriptorHeapGeneration{1};
	std::atomic<size_t> gFallbackTrackedDescriptorCount{0};
	//Descriptors created before the heap hook was installed remain supported here.
	//Once heaps are registered, normal gameplay traffic uses the indexed pages above.
	std::map<SIZE_T, DescriptorRecord> gDescriptors;
	std::map<uint64_t, RenderPass::ResourceBindingDiagnostic> gResourcesByGpuAddress;
	std::unordered_map<ID3D12RootSignature*, RootSignatureLayout> gRootSignatures;
	constexpr size_t descriptorBloomWordCount = 1u << 14;
	constexpr UINT maximumBloomRangeScan = 64;
	std::array<std::atomic<uint64_t>, descriptorBloomWordCount> gDescriptorBloom{};
	void IncrementDescriptorContentRevision(DescriptorHeapRecord& heap)
	{
		heap.contentRevision.fetch_add(1, std::memory_order_release);
	}

	void NormalizeDescriptorMetadata(RenderPass::ResourceBindingDiagnostic& binding)
	{
		//Handles and table locations belong to the descriptor slot, not the
		//immutable view metadata. Excluding them allows identical views copied to
		//millions of slots to share one stable record.
		binding.cpuDescriptorHandle = 0;
		binding.gpuDescriptorHandle = 0;
		binding.descriptorIndex = UINT32_MAX;
	}

	bool DescriptorMetadataMatches(
		const RenderPass::ResourceBindingDiagnostic& left,
		const RenderPass::ResourceBindingDiagnostic& right)
	{
		return std::tie(
				   left.pipeline,
				   left.bindingType,
				   left.rootParameterIndex,
				   left.gpuAddress,
				   left.descriptorHeapType,
				   left.descriptorCount,
				   left.descriptorViewDimension,
				   left.descriptorMostDetailedMip,
				   left.descriptorMipLevels,
				   left.descriptorShader4ComponentMapping,
				   left.descriptorPlaneSlice,
				   left.descriptorResourceMinLodClamp,
				   left.shaderRegister,
				   left.registerSpace,
				   left.destinationOffset,
				   left.resourcePointer,
				   left.resourceName,
				   left.resourceDimension,
				   left.resourceWidth,
				   left.resourceHeight,
				   left.resourceDepthOrArraySize,
				   left.resourceMipLevels,
				   left.resourceFormat,
				   left.resourceSampleCount,
				   left.resourceSampleQuality,
				   left.bufferOffset,
				   left.bufferSize,
				   left.firstElement,
				   left.elementCount,
				   left.structureByteStride,
				   left.rootConstants) ==
			   std::tie(
				   right.pipeline,
				   right.bindingType,
				   right.rootParameterIndex,
				   right.gpuAddress,
				   right.descriptorHeapType,
				   right.descriptorCount,
				   right.descriptorViewDimension,
				   right.descriptorMostDetailedMip,
				   right.descriptorMipLevels,
				   right.descriptorShader4ComponentMapping,
				   right.descriptorPlaneSlice,
				   right.descriptorResourceMinLodClamp,
				   right.shaderRegister,
				   right.registerSpace,
				   right.destinationOffset,
				   right.resourcePointer,
				   right.resourceName,
				   right.resourceDimension,
				   right.resourceWidth,
				   right.resourceHeight,
				   right.resourceDepthOrArraySize,
				   right.resourceMipLevels,
				   right.resourceFormat,
				   right.resourceSampleCount,
				   right.resourceSampleQuality,
				   right.bufferOffset,
				   right.bufferSize,
				   right.firstElement,
				   right.elementCount,
				   right.structureByteStride,
				   right.rootConstants);
	}

	//metadata collector state. Writers only read gMetadataEpoch and push new records; everything else
	//belongs to the present thread (CollectDescriptorMetadata).
	std::atomic<uint32_t> gMetadataEpoch{2};
	std::atomic<DescriptorMetadataRecord*> gCreatedMetadataRecords{nullptr};
	std::vector<DescriptorMetadataRecord*> gOwnedMetadataRecords;
	std::vector<DescriptorMetadataRecord*> gDoomedMetadataRecords;
	std::atomic<uint64_t> gReclaimedMetadataRecordCount{0};

	DescriptorMetadataRecord* AsMetadataRecord(const RenderPass::ResourceBindingDiagnostic* metadata)
	{
		//every slot pointer originates from CreateDescriptorMetadata, so the downcast is exact.
		return static_cast<DescriptorMetadataRecord*>(const_cast<RenderPass::ResourceBindingDiagnostic*>(metadata));
	}

	//a writer storing a record into a slot marks it used in this epoch; a read-only check first keeps the
	//record's cache line shared when it was already stamped, which is the common case.
	void TouchDescriptorMetadata(const RenderPass::ResourceBindingDiagnostic* metadata)
	{
		if (!metadata)
			return;

		DescriptorMetadataRecord* record = AsMetadataRecord(metadata);
		const uint32_t epoch = gMetadataEpoch.load(std::memory_order_relaxed);

		if (record->useEpoch.load(std::memory_order_relaxed) != epoch)
			record->useEpoch.store(epoch, std::memory_order_relaxed);
	}

	DescriptorRecord CreateDescriptorMetadata(RenderPass::ResourceBindingDiagnostic binding)
	{
		NormalizeDescriptorMetadata(binding);

		auto* record = new DescriptorMetadataRecord(std::move(binding));
		record->useEpoch.store(gMetadataEpoch.load(std::memory_order_relaxed), std::memory_order_relaxed);

		//lock-free push; the collector drains this list when it sweeps.
		DescriptorMetadataRecord* head = gCreatedMetadataRecords.load(std::memory_order_relaxed);

		do
			record->nextCreated = head;
		while (!gCreatedMetadataRecords.compare_exchange_weak(head, record, std::memory_order_release, std::memory_order_relaxed));

		gLiveDescriptorMetadataCount.fetch_add(1, std::memory_order_relaxed);
		return DescriptorRecord(record);
	}

	uint64_t MixDescriptorHandle(uint64_t value)
	{
		value ^= value >> 30;
		value *= 0xbf58476d1ce4e5b9ULL;
		value ^= value >> 27;
		value *= 0x94d049bb133111ebULL;
		return value ^ (value >> 31);
	}

	void MarkDescriptorPossiblyTracked(SIZE_T descriptor)
	{
		const uint64_t hash = MixDescriptorHandle(static_cast<uint64_t>(descriptor) >> 4);
		const size_t firstWord = static_cast<size_t>(hash) & (descriptorBloomWordCount - 1);
		const size_t secondWord = static_cast<size_t>(hash >> 32) & (descriptorBloomWordCount - 1);
		const uint64_t firstBit = 1ULL << ((hash >> 18) & 63);
		const uint64_t secondBit = 1ULL << ((hash >> 50) & 63);
		gDescriptorBloom[firstWord].fetch_or(firstBit, std::memory_order_release);
		gDescriptorBloom[secondWord].fetch_or(secondBit, std::memory_order_release);
	}

	bool DescriptorPossiblyTracked(SIZE_T descriptor)
	{
		const uint64_t hash = MixDescriptorHandle(static_cast<uint64_t>(descriptor) >> 4);
		const size_t firstWord = static_cast<size_t>(hash) & (descriptorBloomWordCount - 1);
		const size_t secondWord = static_cast<size_t>(hash >> 32) & (descriptorBloomWordCount - 1);
		const uint64_t firstBit = 1ULL << ((hash >> 18) & 63);
		const uint64_t secondBit = 1ULL << ((hash >> 50) & 63);
		return (gDescriptorBloom[firstWord].load(std::memory_order_acquire) & firstBit) != 0 &&
			   (gDescriptorBloom[secondWord].load(std::memory_order_acquire) & secondBit) != 0;
	}

	bool DescriptorRangePossiblyTracked(
		SIZE_T start,
		UINT descriptorCount,
		UINT descriptorIncrementSize)
	{
		if (!descriptorCount)
			return false;
		//Large copies are uncommon and cheap to inspect with the ordered map. Avoid
		//turning a conservative prefilter into a long linear scan.
		if (descriptorCount > maximumBloomRangeScan)
			return true;
		for (UINT descriptorIndex = 0; descriptorIndex < descriptorCount; ++descriptorIndex)
		{
			if (DescriptorPossiblyTracked(
					start + static_cast<SIZE_T>(descriptorIndex) * descriptorIncrementSize))
			{
				return true;
			}
		}
		return false;
	}

	bool DescriptorHeapRangeFits(
		const DescriptorHeapRecord& heap,
		SIZE_T start,
		UINT descriptorCount,
		UINT descriptorIncrementSize)
	{
		if (!descriptorCount || !heap.active.load(std::memory_order_acquire) ||
			!heap.descriptorIncrementSize || start < heap.start || start >= heap.end)
		{
			return false;
		}

		const SIZE_T byteOffset = start - heap.start;
		if (byteOffset % heap.descriptorIncrementSize != 0 ||
			(descriptorIncrementSize && descriptorIncrementSize != heap.descriptorIncrementSize))
		{
			return false;
		}

		const SIZE_T firstDescriptor = byteOffset / heap.descriptorIncrementSize;
		return firstDescriptor < heap.descriptorCount &&
			   descriptorCount <= heap.descriptorCount - firstDescriptor;
	}

	//heap records removed from gDescriptorHeaps stay alive here for a grace period, which lets every lookup
	//hand out raw pointers: no reference-count traffic on records that every recording thread shares.
	constexpr ULONGLONG retiredDescriptorHeapGraceMilliseconds = 5000;
	std::mutex gRetiredDescriptorHeapMutex;
	std::vector<std::pair<ULONGLONG, std::shared_ptr<DescriptorHeapRecord>>> gRetiredDescriptorHeaps;

	void RetireDescriptorHeapRecord(std::shared_ptr<DescriptorHeapRecord> heap)
	{
		if (!heap)
			return;

		std::lock_guard<std::mutex> lock(gRetiredDescriptorHeapMutex);
		gRetiredDescriptorHeaps.emplace_back(GetTickCount64(), std::move(heap));
	}

	void ReleaseExpiredDescriptorHeapRecords()
	{
		std::vector<std::shared_ptr<DescriptorHeapRecord>> expired;
		{
			std::lock_guard<std::mutex> lock(gRetiredDescriptorHeapMutex);
			const ULONGLONG now = GetTickCount64();
			size_t keptCount = 0;

			for (auto& retired : gRetiredDescriptorHeaps)
			{
				if (now - retired.first >= retiredDescriptorHeapGraceMilliseconds)
					expired.push_back(std::move(retired.second));
				else
					gRetiredDescriptorHeaps[keptCount++] = std::move(retired);
			}

			gRetiredDescriptorHeaps.resize(keptCount);
		}
		//records (and their pages) are destroyed here, outside the lock.
	}

	//a heap the game destroys was previously only dropped when a later heap reused its CPU-handle range, so
	//its record, metadata pages and full-size mirror heap stayed allocated for the rest of the session. A
	//finalizer stored as private data fires inside the heap's destruction and queues the heap for removal.
	struct DestroyedDescriptorHeap
	{
		const ID3D12DescriptorHeap* identity = nullptr;
		//records registered at or before this generation describe the destroyed object; a new heap that
		//reuses the same address registers later and gets a higher generation.
		uint64_t destroyedAtGeneration = 0;
	};

	std::mutex gDestroyedDescriptorHeapMutex;
	std::vector<DestroyedDescriptorHeap> gDestroyedDescriptorHeaps;
	std::atomic<uint64_t> gReleasedDestroyedDescriptorHeapCount{0};

	class DescriptorHeapFinalizer final : public IUnknown
	{
	public:
		explicit DescriptorHeapFinalizer(const ID3D12DescriptorHeap* descriptorHeap) : m_descriptorHeap(descriptorHeap) {}

		HRESULT STDMETHODCALLTYPE QueryInterface(REFIID interfaceId, void** interfaceOut) override
		{
			if (!interfaceOut)
				return E_POINTER;

			if (interfaceId == __uuidof(IUnknown))
			{
				*interfaceOut = static_cast<IUnknown*>(this);
				AddRef();
				return S_OK;
			}

			*interfaceOut = nullptr;
			return E_NOINTERFACE;
		}

		ULONG STDMETHODCALLTYPE AddRef() override
		{
			return ++m_referenceCount;
		}

		ULONG STDMETHODCALLTYPE Release() override
		{
			const ULONG remaining = --m_referenceCount;

			if (remaining == 0)
			{
				//runs on whichever thread released the heap: queue only, the collector thread does the removal.
				if (m_descriptorHeap)
				{
					std::lock_guard<std::mutex> lock(gDestroyedDescriptorHeapMutex);
					gDestroyedDescriptorHeaps.push_back({m_descriptorHeap, gDescriptorHeapGeneration.load(std::memory_order_acquire)});
				}

				delete this;
			}

			return remaining;
		}

		void Disarm()
		{
			m_descriptorHeap = nullptr;
		}

	private:
		~DescriptorHeapFinalizer() = default;

		std::atomic<ULONG> m_referenceCount{1};
		const ID3D12DescriptorHeap* m_descriptorHeap = nullptr;
	};

	void AttachDescriptorHeapFinalizer(ID3D12DescriptorHeap* descriptorHeap)
	{
		static const GUID finalizerGuid = {0x3c8e51a2, 0x6b47, 0x4d19, {0x9f, 0x2e, 0x81, 0x4a, 0xd7, 0x63, 0x0b, 0x95}};

		//replacing existing private data would release (and fire) the earlier finalizer.
		UINT existingSize = 0;
		if (SUCCEEDED(descriptorHeap->GetPrivateData(finalizerGuid, &existingSize, nullptr)) && existingSize)
			return;

		DescriptorHeapFinalizer* finalizer = new (std::nothrow) DescriptorHeapFinalizer(descriptorHeap);
		if (!finalizer)
			return;

		if (FAILED(descriptorHeap->SetPrivateDataInterface(finalizerGuid, finalizer)))
			finalizer->Disarm();

		//SetPrivateDataInterface holds its own reference; the heap's destruction drops it.
		finalizer->Release();
	}

	void DeactivateDescriptorHeap(const std::shared_ptr<DescriptorHeapRecord>& heap);

	//collector thread: removes records whose heap the game has destroyed.
	void ReleaseDestroyedDescriptorHeapRecords()
	{
		std::vector<DestroyedDescriptorHeap> destroyed;
		{
			std::lock_guard<std::mutex> lock(gDestroyedDescriptorHeapMutex);
			destroyed.swap(gDestroyedDescriptorHeaps);
		}

		if (destroyed.empty())
			return;

		std::unique_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
		size_t removedCount = 0;

		for (auto heapIt = gDescriptorHeaps.begin(); heapIt != gDescriptorHeaps.end();)
		{
			const std::shared_ptr<DescriptorHeapRecord>& heap = heapIt->second;
			const bool heapDestroyed = heap && std::any_of(destroyed.begin(), destroyed.end(), [&](const DestroyedDescriptorHeap& entry)
			{
				return entry.identity == heap->identity && heap->heapGeneration <= entry.destroyedAtGeneration;
			});

			if (!heapDestroyed)
			{
				++heapIt;
				continue;
			}

			DeactivateDescriptorHeap(heap);
			//lookups hand out raw pointers, so the record must outlive any in-flight hook call.
			RetireDescriptorHeapRecord(heap);
			heapIt = gDescriptorHeaps.erase(heapIt);
			++removedCount;
		}

		if (removedCount)
		{
			gDescriptorHeapGeneration.fetch_add(1, std::memory_order_acq_rel);
			gReleasedDestroyedDescriptorHeapCount.fetch_add(removedCount, std::memory_order_relaxed);
		}
	}

	//returns a borrowed record: valid for the duration of a hook call even if the heap is replaced meanwhile.
	DescriptorHeapRecord* FindDescriptorHeap(
		SIZE_T start,
		UINT descriptorCount = 1,
		UINT descriptorIncrementSize = 0)
	{
		thread_local DescriptorHeapLookupCache cache;
		const uint64_t generation = gDescriptorHeapGeneration.load(std::memory_order_acquire);
		if (cache.generation != generation)
		{
			cache.entries = {};
			cache.nextEntry = 0;
			cache.generation = generation;
		}

		for (DescriptorHeapRecord* cachedHeap : cache.entries)
		{
			if (cachedHeap && DescriptorHeapRangeFits(
								  *cachedHeap,
								  start,
								  descriptorCount,
								  descriptorIncrementSize))
			{
				return cachedHeap;
			}
		}

		DescriptorHeapRecord* heap = nullptr;
		{
			std::shared_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
			auto heapIt = gDescriptorHeaps.upper_bound(start);
			if (heapIt != gDescriptorHeaps.begin())
			{
				--heapIt;
				if (heapIt->second && DescriptorHeapRangeFits(
										  *heapIt->second,
										  start,
										  descriptorCount,
										  descriptorIncrementSize))
				{
					heap = heapIt->second.get();
					cache.entries[cache.nextEntry] = heap;
					cache.nextEntry = (cache.nextEntry + 1) % cache.entries.size();
				}
			}
		}
		return heap;
	}

	void IncrementUnmirroredDescriptorContentRevision(D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		const auto heap = FindDescriptorHeap(destination.ptr);

		if (heap && heap->active.load(std::memory_order_acquire) && !heap->descriptorMirror)
			IncrementDescriptorContentRevision(*heap);
	}

	void IncrementUnmirroredDescriptorContentRevision(const DescriptorCopySegment& segment)
	{
		if (!segment.destinationHeap || segment.destinationHeap->descriptorMirror ||
			!segment.destinationHeap->active.load(std::memory_order_acquire) ||
			(segment.sourceHeap == segment.destinationHeap &&
			 segment.sourceFirstDescriptor == segment.destinationFirstDescriptor))
		{
			return;
		}

		IncrementDescriptorContentRevision(*segment.destinationHeap);
	}

	DescriptorPage* GetDescriptorPage(
		DescriptorHeapRecord& heap,
		size_t pageIndex,
		bool create)
	{
		if (pageIndex >= heap.pageCount)
			return nullptr;
		DescriptorPage* page = heap.pages[pageIndex].load(std::memory_order_acquire);
		if (page || !create)
			return page;

		std::unique_ptr<DescriptorPage> newPage = std::make_unique<DescriptorPage>();

		if (!heap.descriptorContentsObservedFromCreation)
			newPage->mirrorDescriptorsUnobserved.fill(descriptorContentsUnknown);
		else if (heap.untrackedWritesObserved.load(std::memory_order_acquire))
			newPage->mirrorDescriptorsUnobserved.fill(descriptorSkippedWhilePaused);

		DescriptorPage* expected = nullptr;
		if (heap.pages[pageIndex].compare_exchange_strong(
				expected,
				newPage.get(),
				std::memory_order_release,
				std::memory_order_acquire))
		{
			return newPage.release();
		}
		return expected;
	}

	DescriptorRecord ReadPageDescriptor(
		const DescriptorPage& page,
		size_t pageOffset)
	{
		return DescriptorRecord(page.descriptorIdentities[pageOffset].load(std::memory_order_acquire));
	}

	const RenderPass::ResourceBindingDiagnostic* ReadPageDescriptorIdentity(
		const DescriptorPage& page,
		size_t pageOffset)
	{
		return page.descriptorIdentities[pageOffset].load(std::memory_order_acquire);
	}

	bool SetPageDescriptorLocked(
		DescriptorHeapRecord& heap,
		DescriptorPage& page,
		size_t pageOffset,
		DescriptorRecord record)
	{
		//lock-free: the slot pointer is the only state, and the collector (not the slot) owns the record.
		//the name is kept from the locked design; callers no longer need any page lock.
		const RenderPass::ResourceBindingDiagnostic* newIdentity = record.get();
		std::atomic<const RenderPass::ResourceBindingDiagnostic*>& slot = page.descriptorIdentities[pageOffset];

		if (slot.load(std::memory_order_relaxed) == newIdentity)
			return false;

		//stamp before publishing so a collector scan that misses this slot still sees the record as in use.
		TouchDescriptorMetadata(newIdentity);
		const RenderPass::ResourceBindingDiagnostic* previous = slot.exchange(newIdentity, std::memory_order_acq_rel);

		if (previous == newIdentity)
			return false;

		const bool wasTracked = previous != nullptr;

		const bool isTracked = newIdentity != nullptr;
		if (wasTracked != isTracked)
		{
			if (isTracked)
			{
				page.trackedDescriptorCount.fetch_add(1, std::memory_order_relaxed);
				heap.trackedDescriptorCount.fetch_add(1, std::memory_order_relaxed);
			}
			else
			{
				page.trackedDescriptorCount.fetch_sub(1, std::memory_order_relaxed);
				heap.trackedDescriptorCount.fetch_sub(1, std::memory_order_relaxed);
			}
		}

		return true;
	}

	void SetPageDescriptor(DescriptorHeapRecord& heap, DescriptorPage& page, size_t pageOffset, DescriptorRecord record)
	{
		SetPageDescriptorLocked(heap, page, pageOffset, std::move(record));
	}

	void SetHeapDescriptor(
		DescriptorHeapRecord* heap,
		SIZE_T descriptor,
		DescriptorRecord record)
	{
		if (!heap)
			return;
		const SIZE_T descriptorIndex = (descriptor - heap->start) / heap->descriptorIncrementSize;
		const size_t pageIndex = static_cast<size_t>(descriptorIndex / descriptorPageSize);
		const size_t pageOffset = static_cast<size_t>(descriptorIndex % descriptorPageSize);
		DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, static_cast<bool>(record));
		if (!page)
			return;
		if (heap->active.load(std::memory_order_relaxed))
			SetPageDescriptor(*heap, *page, pageOffset, std::move(record));
	}

	void DeactivateDescriptorHeap(const std::shared_ptr<DescriptorHeapRecord>& heap)
	{
		if (!heap)
			return;
		if (!heap->active.exchange(false, std::memory_order_acq_rel))
			return;
	}

	DescriptorRecord ReadDescriptorRecord(SIZE_T descriptor)
	{
		DescriptorHeapRecord* const heap = FindDescriptorHeap(descriptor);
		if (heap)
		{
			const SIZE_T descriptorIndex = (descriptor - heap->start) / heap->descriptorIncrementSize;
			const size_t pageIndex = static_cast<size_t>(descriptorIndex / descriptorPageSize);
			const size_t pageOffset = static_cast<size_t>(descriptorIndex % descriptorPageSize);
			DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, false);
			if (!page)
				return {};
			if (!heap->active.load(std::memory_order_relaxed))
				return {};
			//slots written while tracking was paused may hold metadata for a view that is no longer there.
			if (heap->untrackedWritesPending.load(std::memory_order_acquire))
				return {};
			return ReadPageDescriptor(*page, pageOffset);
		}

		std::shared_lock<std::shared_mutex> lock(gDescriptorMutex);
		const auto descriptorIt = gDescriptors.find(descriptor);
		if (descriptorIt != gDescriptors.end())
			return descriptorIt->second;
		return DescriptorRecord{};
	}

	const char* DescriptorRangeTypeName(D3D12_DESCRIPTOR_RANGE_TYPE type)
	{
		switch (type)
		{
		case D3D12_DESCRIPTOR_RANGE_TYPE_SRV:
			return "SRV";
		case D3D12_DESCRIPTOR_RANGE_TYPE_UAV:
			return "UAV";
		case D3D12_DESCRIPTOR_RANGE_TYPE_CBV:
			return "CBV";
		case D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER:
			return "Sampler";
		default:
			return "Descriptor";
		}
	}

	void FillResourceMetadata(
		ID3D12Resource* resource,
		RenderPass::ResourceBindingDiagnostic& binding)
	{
		if (!resource)
			return;

		const D3D12_RESOURCE_DESC description = resource->GetDesc();
		binding.resourcePointer = reinterpret_cast<uint64_t>(resource);
		binding.resourceDimension = static_cast<uint32_t>(description.Dimension);
		binding.resourceWidth = description.Width;
		binding.resourceHeight = description.Height;
		binding.resourceDepthOrArraySize = description.DepthOrArraySize;
		binding.resourceMipLevels = description.MipLevels;
		binding.resourceFormat = static_cast<uint32_t>(description.Format);
		binding.resourceSampleCount = description.SampleDesc.Count;
		binding.resourceSampleQuality = description.SampleDesc.Quality;
		if (description.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER)
		{
			binding.gpuAddress = resource->GetGPUVirtualAddress();
			binding.bufferSize = description.Width;
		}
	}

	bool ResolveGpuVirtualAddressLocked(
		D3D12_GPU_VIRTUAL_ADDRESS gpuAddress,
		RenderPass::ResourceBindingDiagnostic& outBinding)
	{
		if (!gpuAddress || gResourcesByGpuAddress.empty())
			return false;

		auto resourceIt = gResourcesByGpuAddress.upper_bound(gpuAddress);
		if (resourceIt == gResourcesByGpuAddress.begin())
			return false;
		--resourceIt;

		const uint64_t resourceStart = resourceIt->first;
		const uint64_t resourceSize = resourceIt->second.bufferSize;
		if (!resourceSize || gpuAddress < resourceStart || gpuAddress - resourceStart >= resourceSize)
			return false;

		outBinding = resourceIt->second;
		outBinding.gpuAddress = gpuAddress;
		outBinding.bufferOffset = gpuAddress - resourceStart;
		outBinding.bufferSize = resourceSize - outBinding.bufferOffset;
		return true;
	}

	void StoreDescriptor(
		D3D12_CPU_DESCRIPTOR_HANDLE destination,
		RenderPass::ResourceBindingDiagnostic binding)
	{
		NormalizeDescriptorMetadata(binding);
		const DescriptorRecord existingRecord = ReadDescriptorRecord(destination.ptr);
		if (existingRecord && DescriptorMetadataMatches(*existingRecord, binding))
			return;

		DescriptorRecord record = CreateDescriptorMetadata(std::move(binding));
		DescriptorHeapRecord* const heap = FindDescriptorHeap(destination.ptr);
		if (heap)
		{
			SetHeapDescriptor(heap, destination.ptr, std::move(record));
			return;
		}

		MarkDescriptorPossiblyTracked(destination.ptr);
		std::unique_lock<std::shared_mutex> lock(gDescriptorMutex);
		const bool inserted = gDescriptors.insert_or_assign(
											  destination.ptr,
											  record)
								  .second;
		if (inserted)
			gFallbackTrackedDescriptorCount.fetch_add(1, std::memory_order_relaxed);
	}

	template <typename DescriptorCreation>
	void WriteDescriptorMirror(D3D12_CPU_DESCRIPTOR_HANDLE destination, DescriptorCreation&& createDescriptor)
	{
		const auto heap = FindDescriptorHeap(destination.ptr);

		if (!heap || !heap->descriptorMirror)
			return;

		const SIZE_T byteOffset = destination.ptr - heap->start;

		const size_t pageIndex = byteOffset / heap->descriptorIncrementSize / descriptorPageSize;

		DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, true);

		std::unique_lock<std::shared_mutex> mirrorLock(page->mirrorMutex);

		if (!heap->active.load(std::memory_order_acquire))
			return;

		ScopedDescriptorMirrorOperation mirrorOperation;

		IncrementDescriptorContentRevision(*heap);

		createDescriptor(D3D12_CPU_DESCRIPTOR_HANDLE{heap->mirrorStart.ptr + byteOffset});

		page->mirrorDescriptorsWritten[(byteOffset / heap->descriptorIncrementSize) % descriptorPageSize] = true;

		page->mirrorDescriptorsUnobserved[(byteOffset / heap->descriptorIncrementSize) % descriptorPageSize] = false;

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorDescriptorsWritten);
	}

	void MirrorConstantBufferView(ID3D12Device* device, const D3D12_CONSTANT_BUFFER_VIEW_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		WriteDescriptorMirror(destination, [&](D3D12_CPU_DESCRIPTOR_HANDLE mirrorDestination)
		{
			device->CreateConstantBufferView(description, mirrorDestination);
		});
	}

	void MirrorShaderResourceView(ID3D12Device* device, ID3D12Resource* resource, const D3D12_SHADER_RESOURCE_VIEW_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		WriteDescriptorMirror(destination, [&](D3D12_CPU_DESCRIPTOR_HANDLE mirrorDestination)
		{
			device->CreateShaderResourceView(resource, description, mirrorDestination);
		});
	}

	void MirrorUnorderedAccessView(ID3D12Device* device, ID3D12Resource* resource, ID3D12Resource* counterResource, const D3D12_UNORDERED_ACCESS_VIEW_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		WriteDescriptorMirror(destination, [&](D3D12_CPU_DESCRIPTOR_HANDLE mirrorDestination)
		{
			device->CreateUnorderedAccessView(resource, counterResource, description, mirrorDestination);
		});
	}

	void MirrorSampler(ID3D12Device* device, const D3D12_SAMPLER_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		WriteDescriptorMirror(destination, [&](D3D12_CPU_DESCRIPTOR_HANDLE mirrorDestination)
		{
			device->CreateSampler(description, mirrorDestination);
		});
	}

	bool CopyDescriptorTables(ID3D12Device* device, D3D12_CPU_DESCRIPTOR_HANDLE destination, UINT destinationDescriptorCount, UINT sourceRangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* originalSources, const UINT* sourceSizes, D3D12_DESCRIPTOR_HEAP_TYPE heapType)
	{
		thread_local std::vector<D3D12_CPU_DESCRIPTOR_HANDLE> copySources;

		thread_local std::vector<DescriptorHeapRecord*> sourceOwners;

		thread_local std::vector<DescriptorPage*> sourcePages;

		//reuse lock storage too; no read lock may survive this immediate CPU copy.
		thread_local std::vector<std::shared_lock<std::shared_mutex>> sourceLocks;

		//destination slots whose source the game has not written since tracking resumed.
		thread_local std::vector<UINT> skippedDestinationSlots;

		sourceLocks.clear();

		skippedDestinationSlots.clear();

		copySources.clear();

		sourceOwners.clear();

		sourcePages.clear();

		{
			PerformanceMetrics::ScopedTimer resolveTimer(PerformanceMetrics::Timing::ResolveDescriptorMirrorTables);

			for (UINT rangeIndex = 0; rangeIndex < sourceRangeCount; ++rangeIndex)
			{
				UINT descriptorCount = 1;

				if (sourceSizes)
					descriptorCount = sourceSizes[rangeIndex];

				const auto heap = FindDescriptorHeap(originalSources[rangeIndex].ptr, descriptorCount);

				if (!heap || heap->type != heapType || (heap->shaderVisible && !heap->descriptorMirror) ||
					heap->untrackedWritesPending.load(std::memory_order_acquire))
				{
					sourceOwners.clear();

					return false;
				}

				const SIZE_T byteOffset = originalSources[rangeIndex].ptr - heap->start;

				D3D12_CPU_DESCRIPTOR_HANDLE copySource = originalSources[rangeIndex];

				if (heap->descriptorMirror)
				{
					copySource.ptr = heap->mirrorStart.ptr + byteOffset;

					const SIZE_T firstDescriptor = byteOffset / heap->descriptorIncrementSize;

					const size_t firstPage = firstDescriptor / descriptorPageSize;

					const size_t lastPage = (firstDescriptor + descriptorCount - 1) / descriptorPageSize;

					for (size_t pageIndex = firstPage; pageIndex <= lastPage; ++pageIndex)
						sourcePages.push_back(GetDescriptorPage(*heap, pageIndex, true));
				}

				copySources.push_back(copySource);

				sourceOwners.push_back(heap);
			}

			//a table can alias another table's page; lock each page only once and in a consistent order.
			std::sort(sourcePages.begin(), sourcePages.end(), std::less<DescriptorPage*>{});

			sourcePages.erase(std::unique(sourcePages.begin(), sourcePages.end()), sourcePages.end());

			sourceLocks.reserve(sourcePages.size());

			for (DescriptorPage* page : sourcePages)
				sourceLocks.emplace_back(page->mirrorMutex);

			for (const auto& heap : sourceOwners)
			{
				if (!heap->active.load(std::memory_order_acquire))
				{
					sourceLocks.clear();

					sourceOwners.clear();

					return false;
				}
			}

			UINT nextDestinationSlot = 0;

			//metadata migrated from an early capture is not proof that its native view was mirrored.
			for (UINT rangeIndex = 0; rangeIndex < sourceRangeCount; ++rangeIndex)
			{
				const auto& heap = sourceOwners[rangeIndex];

				UINT descriptorCount = 1;

				if (sourceSizes)
					descriptorCount = sourceSizes[rangeIndex];

				const UINT firstDestinationSlot = nextDestinationSlot;

				nextDestinationSlot += descriptorCount;

				if (!heap->descriptorMirror)
					continue;

				const SIZE_T firstDescriptor = (originalSources[rangeIndex].ptr - heap->start) / heap->descriptorIncrementSize;

				bool containsObservedDescriptor = false;

				UINT inspectedDescriptors = 0;

				while (inspectedDescriptors < descriptorCount)
				{
					const SIZE_T descriptorIndex = firstDescriptor + inspectedDescriptors;

					DescriptorPage* page = GetDescriptorPage(*heap, descriptorIndex / descriptorPageSize, false);

					const size_t pageOffset = descriptorIndex % descriptorPageSize;

					const UINT descriptorsOnPage = (std::min)(descriptorCount - inspectedDescriptors, static_cast<UINT>(descriptorPageSize - pageOffset));

					//resolve the page once for the whole range instead of doing an atomic lookup for every slot.
					for (UINT pageDescriptor = 0; pageDescriptor < descriptorsOnPage; ++pageDescriptor)
					{
						const size_t currentOffset = pageOffset + pageDescriptor;

						const uint8_t unobservedState = page->mirrorDescriptorsUnobserved[currentOffset];

						const UINT rangeDescriptor = inspectedDescriptors + pageDescriptor;

						containsObservedDescriptor |= page->mirrorDescriptorsWritten[currentOffset];

						//the game writes only the slots its shader uses, from the start of the table, while the root
						//signature declares many more. After a resume that tail stays unwritten until the game's
						//descriptor ring wraps (about a second), so refusing it kept every pass off that long.
						//A table whose first slot is unwritten was built before the resume and is still refused.
						if (unobservedState == descriptorSkippedWhilePaused && rangeDescriptor != 0)
						{
							skippedDestinationSlots.push_back(firstDestinationSlot + rangeDescriptor);

							continue;
						}

						//an unused slot in a newly captured heap is harmless; unknown older contents are not.
						if (unobservedState != descriptorObserved || (!page->mirrorDescriptorsWritten[currentOffset] && ReadPageDescriptorIdentity(*page, currentOffset)))
						{
							sourceLocks.clear();

							sourceOwners.clear();

							PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorSourceMissing);

							return false;
						}
					}

					inspectedDescriptors += descriptorsOnPage;
				}

				//a completely unseen table cannot be recovered from its GPU-only heap; wait for a real descriptor write.
				if (!containsObservedDescriptor)
				{
					sourceLocks.clear();

					sourceOwners.clear();

					PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorSourceMissing);

					return false;
				}
			}
		}

		ScopedDescriptorMirrorOperation mirrorOperation;

		device->CopyDescriptors(1, &destination, &destinationDescriptorCount, sourceRangeCount, copySources.data(), sourceSizes, heapType);

		sourceLocks.clear();

		sourceOwners.clear();

		if (!skippedDestinationSlots.empty())
		{
			//the mirror still holds what these slots had before the pause; that view may be long gone.
			//only CBV/SRV/UAV heaps are ever paused, so a null SRV always fits.
			D3D12_SHADER_RESOURCE_VIEW_DESC nullDescription{};
			nullDescription.Format = DXGI_FORMAT_R32G32B32A32_FLOAT;
			nullDescription.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
			nullDescription.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
			nullDescription.Texture2D.MipLevels = 1;

			const UINT descriptorIncrement = device->GetDescriptorHandleIncrementSize(heapType);

			for (const UINT destinationSlot : skippedDestinationSlots)
			{
				D3D12_CPU_DESCRIPTOR_HANDLE skippedDestination = destination;

				skippedDestination.ptr += static_cast<SIZE_T>(destinationSlot) * descriptorIncrement;

				device->CreateShaderResourceView(nullptr, &nullDescription, skippedDestination);
			}
		}

		return true;
	}

	bool GetDescriptorContentVersion(
		D3D12_CPU_DESCRIPTOR_HANDLE source,
		UINT descriptorCount,
		DescriptorContentVersion& outVersion)
	{
		outVersion = {};

		if (!source.ptr || !descriptorCount)
			return false;

		const auto heap = FindDescriptorHeap(source.ptr, descriptorCount);

		//paused writes do not bump the revision, so a cached table copy would look current.
		if (!heap || !heap->active.load(std::memory_order_acquire) ||
			heap->untrackedWritesPending.load(std::memory_order_acquire))
			return false;

		const uint64_t revisionBefore = heap->contentRevision.load(std::memory_order_acquire);
		const uint64_t heapGeneration = heap->heapGeneration;
		const uint64_t revisionAfter = heap->contentRevision.load(std::memory_order_acquire);

		if (!heapGeneration || revisionBefore != revisionAfter ||
			!heap->active.load(std::memory_order_acquire))
		{
			return false;
		}

		outVersion.heapGeneration = heapGeneration;
		outVersion.revision = revisionAfter;
		return true;
	}

	bool SkipPausedShaderVisibleCopy(
		UINT destinationRangeCount,
		const D3D12_CPU_DESCRIPTOR_HANDLE* destinationRangeStarts,
		const UINT* destinationRangeSizes,
		UINT descriptorIncrementSize)
	{
		//the game's per-draw table copies go to one destination range; anything unusual takes the tracked path.
		constexpr UINT maximumSkippedDestinationRanges = 8;

		if (!destinationRangeStarts || !destinationRangeCount || destinationRangeCount > maximumSkippedDestinationRanges)
			return false;

		std::array<DescriptorHeapRecord*, maximumSkippedDestinationRanges> heaps{};

		for (UINT rangeIndex = 0; rangeIndex < destinationRangeCount; ++rangeIndex)
		{
			const UINT descriptorCount = destinationRangeSizes ? destinationRangeSizes[rangeIndex] : 1;

			if (!descriptorCount)
				continue;

			DescriptorHeapRecord* heap = FindDescriptorHeap(destinationRangeStarts[rangeIndex].ptr, descriptorCount, descriptorIncrementSize);

			//CPU staging heaps hold load-time views that are never rewritten, so their metadata must stay exact.
			if (!heap || !heap->shaderVisible || heap->type != D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV)
				return false;

			heaps[rangeIndex] = heap;
		}

		for (UINT rangeIndex = 0; rangeIndex < destinationRangeCount; ++rangeIndex)
		{
			DescriptorHeapRecord* heap = heaps[rangeIndex];

			//load first: after the first skip every later one is a read of a shared, unmodified cache line.
			if (!heap || heap->untrackedWritesPending.load(std::memory_order_relaxed))
				continue;

			heap->untrackedWritesObserved.store(true, std::memory_order_release);
			heap->untrackedWritesPending.store(true, std::memory_order_release);

			if (!gUntrackedDescriptorHeapsPending.load(std::memory_order_relaxed))
				gUntrackedDescriptorHeapsPending.store(true, std::memory_order_release);
		}

		return true;
	}

	void InvalidateUntrackedDescriptorHeap(DescriptorHeapRecord& heap)
	{
		for (size_t pageIndex = 0; pageIndex < heap.pageCount; ++pageIndex)
		{
			DescriptorPage* page = heap.pages[pageIndex].load(std::memory_order_acquire);

			if (!page)
				continue;

			{
				std::unique_lock<std::shared_mutex> lock(page->mirrorMutex);

				page->mirrorDescriptorsWritten.fill(false);

				for (uint8_t& unobservedState : page->mirrorDescriptorsUnobserved)
				{
					if (unobservedState != descriptorContentsUnknown)
						unobservedState = descriptorSkippedWhilePaused;
				}
			}

			if (!page->trackedDescriptorCount.load(std::memory_order_relaxed))
				continue;

			//SetPageDescriptorLocked adjusts both counters for every slot. The game's ring heaps hold about a
			//million slots and this runs on the Present thread, so the counters are settled once per page.
			uint32_t clearedDescriptorCount = 0;

			for (auto& slot : page->descriptorIdentities)
			{
				if (slot.load(std::memory_order_relaxed) && slot.exchange(nullptr, std::memory_order_acq_rel))
					++clearedDescriptorCount;
			}

			page->trackedDescriptorCount.fetch_sub(clearedDescriptorCount, std::memory_order_relaxed);

			heap.trackedDescriptorCount.fetch_sub(clearedDescriptorCount, std::memory_order_relaxed);
		}

		IncrementDescriptorContentRevision(heap);
	}

	size_t SetShaderVisibleDescriptorTrackingPaused(bool paused)
	{
		if (paused)
		{
			gShaderVisibleDescriptorTrackingPaused.store(true, std::memory_order_release);

			return 0;
		}

		gShaderVisibleDescriptorTrackingPaused.store(false, std::memory_order_release);

		//a copy that read the paused flag just before it cleared can still mark a heap; the next present catches it.
		if (!gUntrackedDescriptorHeapsPending.load(std::memory_order_acquire) ||
			!gUntrackedDescriptorHeapsPending.exchange(false, std::memory_order_acq_rel))
		{
			return 0;
		}

		std::vector<std::shared_ptr<DescriptorHeapRecord>> untrackedHeaps;
		{
			std::shared_lock<std::shared_mutex> lock(gDescriptorHeapMutex);

			for (const auto& heapEntry : gDescriptorHeaps)
			{
				if (heapEntry.second && heapEntry.second->untrackedWritesPending.load(std::memory_order_acquire))
					untrackedHeaps.push_back(heapEntry.second);
			}
		}

		for (const auto& heap : untrackedHeaps)
		{
			InvalidateUntrackedDescriptorHeap(*heap);

			//cleared last so readers keep refusing the heap until every slot reads as unobserved.
			heap->untrackedWritesPending.store(false, std::memory_order_release);
		}

		return untrackedHeaps.size();
	}

	void EraseDescriptorIfTracked(D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		DescriptorHeapRecord* const heap = FindDescriptorHeap(destination.ptr);
		if (heap)
		{
			SetHeapDescriptor(heap, destination.ptr, {});
			return;
		}

		{
			std::shared_lock<std::shared_mutex> lock(gDescriptorMutex);
			if (gDescriptors.find(destination.ptr) == gDescriptors.end())
				return;
		}

		std::unique_lock<std::shared_mutex> lock(gDescriptorMutex);
		if (gDescriptors.erase(destination.ptr))
			gFallbackTrackedDescriptorCount.fetch_sub(1, std::memory_order_relaxed);
	}

	void FillShaderResourceViewMetadata(
		const D3D12_SHADER_RESOURCE_VIEW_DESC* description,
		RenderPass::ResourceBindingDiagnostic& binding)
	{
		if (!description)
			return;

		binding.resourceFormat = static_cast<uint32_t>(description->Format);
		binding.descriptorViewDimension = static_cast<uint32_t>(description->ViewDimension);
		binding.descriptorShader4ComponentMapping = description->Shader4ComponentMapping;
		switch (description->ViewDimension)
		{
		case D3D12_SRV_DIMENSION_TEXTURE1D:
			binding.descriptorMostDetailedMip = description->Texture1D.MostDetailedMip;
			binding.descriptorMipLevels = description->Texture1D.MipLevels;
			break;
		case D3D12_SRV_DIMENSION_TEXTURE1DARRAY:
			binding.descriptorMostDetailedMip = description->Texture1DArray.MostDetailedMip;
			binding.descriptorMipLevels = description->Texture1DArray.MipLevels;
			break;
		case D3D12_SRV_DIMENSION_TEXTURE2D:
			binding.descriptorMostDetailedMip = description->Texture2D.MostDetailedMip;
			binding.descriptorMipLevels = description->Texture2D.MipLevels;
			binding.descriptorPlaneSlice = description->Texture2D.PlaneSlice;
			binding.descriptorResourceMinLodClamp = description->Texture2D.ResourceMinLODClamp;
			break;
		case D3D12_SRV_DIMENSION_TEXTURE2DARRAY:
			binding.descriptorMostDetailedMip = description->Texture2DArray.MostDetailedMip;
			binding.descriptorMipLevels = description->Texture2DArray.MipLevels;
			break;
		case D3D12_SRV_DIMENSION_TEXTURE3D:
			binding.descriptorMostDetailedMip = description->Texture3D.MostDetailedMip;
			binding.descriptorMipLevels = description->Texture3D.MipLevels;
			break;
		case D3D12_SRV_DIMENSION_TEXTURECUBE:
			binding.descriptorMostDetailedMip = description->TextureCube.MostDetailedMip;
			binding.descriptorMipLevels = description->TextureCube.MipLevels;
			break;
		case D3D12_SRV_DIMENSION_TEXTURECUBEARRAY:
			binding.descriptorMostDetailedMip = description->TextureCubeArray.MostDetailedMip;
			binding.descriptorMipLevels = description->TextureCubeArray.MipLevels;
			break;
		default:
			break;
		}
		if (description->ViewDimension == D3D12_SRV_DIMENSION_BUFFER)
		{
			binding.firstElement = description->Buffer.FirstElement;
			binding.elementCount = description->Buffer.NumElements;
			binding.structureByteStride = description->Buffer.StructureByteStride;
		}
	}

	void FillUnorderedAccessViewMetadata(
		const D3D12_UNORDERED_ACCESS_VIEW_DESC* description,
		RenderPass::ResourceBindingDiagnostic& binding)
	{
		if (!description)
			return;

		binding.resourceFormat = static_cast<uint32_t>(description->Format);
		if (description->ViewDimension == D3D12_UAV_DIMENSION_BUFFER)
		{
			binding.firstElement = description->Buffer.FirstElement;
			binding.elementCount = description->Buffer.NumElements;
			binding.structureByteStride = description->Buffer.StructureByteStride;
		}
	}

	SIZE_T DescriptorRangeEnd(
		SIZE_T rangeStart,
		UINT descriptorCount,
		UINT descriptorIncrementSize)
	{
		const SIZE_T maximumValue = (std::numeric_limits<SIZE_T>::max)();
		if (descriptorCount > (maximumValue - rangeStart) / descriptorIncrementSize)
			return maximumValue;
		return rangeStart + static_cast<SIZE_T>(descriptorCount) * descriptorIncrementSize;
	}

	void ResolveDescriptorCopySegment(
		DescriptorCopySegment& segment,
		UINT descriptorIncrementSize)
	{
		segment.sourceHeap = FindDescriptorHeap(
			segment.sourceStart,
			segment.descriptorCount,
			descriptorIncrementSize);
		if (segment.sourceHeap)
		{
			segment.sourceFirstDescriptor =
				(segment.sourceStart - segment.sourceHeap->start) /
				segment.sourceHeap->descriptorIncrementSize;
		}

		segment.destinationHeap = FindDescriptorHeap(
			segment.destinationStart,
			segment.descriptorCount,
			descriptorIncrementSize);
		if (segment.destinationHeap)
		{
			segment.destinationFirstDescriptor =
				(segment.destinationStart - segment.destinationHeap->start) /
				segment.destinationHeap->descriptorIncrementSize;
		}
	}

	void MirrorDescriptorCopy(ID3D12Device* device, const DescriptorCopySegment& segment)
	{
		if (!device || !segment.destinationHeap || !segment.destinationHeap->descriptorMirror)
			return;

		const bool sourceMirrorMissing = segment.sourceHeap && segment.sourceHeap->shaderVisible && !segment.sourceHeap->descriptorMirror;

		if (sourceMirrorMissing)
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorSourceMissing);

		PerformanceMetrics::ScopedTimer mirrorTimer(PerformanceMetrics::Timing::UpdateDescriptorMirrors, 256);

		ScopedDescriptorMirrorOperation mirrorOperation;

		UINT copiedDescriptors = 0;

		while (copiedDescriptors < segment.descriptorCount)
		{
			const SIZE_T destinationIndex = segment.destinationFirstDescriptor + copiedDescriptors;

			const size_t destinationPageOffset = destinationIndex % descriptorPageSize;

			DescriptorPage* destinationPage = GetDescriptorPage(*segment.destinationHeap, destinationIndex / descriptorPageSize, true);

			UINT copyCount = (std::min)(segment.descriptorCount - copiedDescriptors, static_cast<UINT>(descriptorPageSize - destinationPageOffset));

			D3D12_CPU_DESCRIPTOR_HANDLE source{segment.sourceStart + static_cast<SIZE_T>(copiedDescriptors) * segment.destinationHeap->descriptorIncrementSize};

			DescriptorPage* sourcePage = nullptr;

			size_t sourcePageOffset = 0;

			if (segment.sourceHeap && segment.sourceHeap->descriptorMirror)
			{
				const SIZE_T sourceIndex = segment.sourceFirstDescriptor + copiedDescriptors;

				sourcePageOffset = sourceIndex % descriptorPageSize;

				copyCount = (std::min)(copyCount, static_cast<UINT>(descriptorPageSize - sourceIndex % descriptorPageSize));

				source.ptr = segment.sourceHeap->mirrorStart.ptr + sourceIndex * segment.sourceHeap->descriptorIncrementSize;

				sourcePage = GetDescriptorPage(*segment.sourceHeap, sourceIndex / descriptorPageSize, true);
			}

			const D3D12_CPU_DESCRIPTOR_HANDLE destination{segment.destinationHeap->mirrorStart.ptr + destinationIndex * segment.destinationHeap->descriptorIncrementSize};

			const auto copyLockedPages = [&]
			{
				if (segment.destinationHeap->active.load(std::memory_order_acquire) && (!segment.sourceHeap || segment.sourceHeap->active.load(std::memory_order_acquire)))
				{
					if (sourceMirrorMissing)
					{
						//invalidate the previous mirror too, otherwise a failed update would restore stale bindings.
						IncrementDescriptorContentRevision(*segment.destinationHeap);

						std::fill_n(destinationPage->mirrorDescriptorsWritten.begin() + destinationPageOffset, copyCount, false);

						std::fill_n(destinationPage->mirrorDescriptorsUnobserved.begin() + destinationPageOffset, copyCount, true);

						return;
					}

					IncrementDescriptorContentRevision(*segment.destinationHeap);

					device->CopyDescriptorsSimple(copyCount, destination, source, segment.destinationHeap->type);

					if (sourcePage)
					{
						std::copy_n(sourcePage->mirrorDescriptorsWritten.begin() + sourcePageOffset, copyCount, destinationPage->mirrorDescriptorsWritten.begin() + destinationPageOffset);

						std::copy_n(sourcePage->mirrorDescriptorsUnobserved.begin() + sourcePageOffset, copyCount, destinationPage->mirrorDescriptorsUnobserved.begin() + destinationPageOffset);
					}
					else
					{
						std::fill_n(destinationPage->mirrorDescriptorsWritten.begin() + destinationPageOffset, copyCount, true);

						std::fill_n(destinationPage->mirrorDescriptorsUnobserved.begin() + destinationPageOffset, copyCount, false);
					}
				}
			};

			if (!sourcePage || sourcePage == destinationPage)
			{
				std::unique_lock<std::shared_mutex> destinationLock(destinationPage->mirrorMutex);

				if (source.ptr != destination.ptr)
					copyLockedPages();
			}
			else
			{
				std::shared_lock<std::shared_mutex> sourceLock(sourcePage->mirrorMutex, std::defer_lock);

				std::unique_lock<std::shared_mutex> destinationLock(destinationPage->mirrorMutex, std::defer_lock);

				std::lock(sourceLock, destinationLock);

				copyLockedPages();
			}

			copiedDescriptors += copyCount;
		}

		if (!sourceMirrorMissing)
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorDescriptorsWritten, copiedDescriptors);
	}

	bool DescriptorRangeMayContainTracked(
		SIZE_T start,
		UINT descriptorCount,
		UINT descriptorIncrementSize,
		DescriptorHeapRecord* heap,
		SIZE_T firstDescriptor)
	{
		if (heap)
		{
			if (!heap->active.load(std::memory_order_relaxed) ||
				!heap->trackedDescriptorCount.load(std::memory_order_relaxed))
				return false;

			//Most D3D12 descriptor traffic consists of one-slot copies. A page-level
			//test produces a false positive for every other slot on a populated page,
			//forcing shared_ptr exchanges hundreds of thousands of times per frame.
			//Small ranges are cheap enough to test exactly and can bypass propagation
			//unless the source or destination slot genuinely carries metadata.
			if (descriptorCount <= maximumExactDescriptorRangeScan)
			{
				for (UINT descriptorOffset = 0; descriptorOffset < descriptorCount; ++descriptorOffset)
				{
					const SIZE_T descriptorIndex = firstDescriptor + descriptorOffset;
					const size_t pageIndex = static_cast<size_t>(descriptorIndex / descriptorPageSize);
					const size_t pageOffset = static_cast<size_t>(descriptorIndex % descriptorPageSize);
					DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, false);
					if (page && ReadPageDescriptorIdentity(*page, pageOffset))
						return true;
				}
				return false;
			}

			const SIZE_T lastDescriptor = firstDescriptor + descriptorCount - 1;
			const size_t firstPage = static_cast<size_t>(firstDescriptor / descriptorPageSize);
			const size_t lastPage = static_cast<size_t>(lastDescriptor / descriptorPageSize);
			for (size_t pageIndex = firstPage; pageIndex <= lastPage; ++pageIndex)
			{
				DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, false);
				if (page && page->trackedDescriptorCount.load(std::memory_order_relaxed))
					return true;
			}
			return false;
		}
		if (!gFallbackTrackedDescriptorCount.load(std::memory_order_relaxed))
			return false;
		return DescriptorRangePossiblyTracked(start, descriptorCount, descriptorIncrementSize);
	}

	void AppendDescriptorRange(
		SIZE_T start,
		UINT descriptorCount,
		UINT descriptorIncrementSize,
		DescriptorHeapRecord* heap,
		SIZE_T firstDescriptor,
		std::vector<DescriptorRecord>& records)
	{
		const size_t outputOffset = records.size();
		records.resize(outputOffset + descriptorCount);
		if (heap)
		{
			if (!heap->active.load(std::memory_order_relaxed) ||
				!heap->trackedDescriptorCount.load(std::memory_order_relaxed))
				return;
			UINT copiedDescriptorCount = 0;
			while (copiedDescriptorCount < descriptorCount)
			{
				const SIZE_T descriptorIndex = firstDescriptor + copiedDescriptorCount;
				const size_t pageIndex = static_cast<size_t>(descriptorIndex / descriptorPageSize);
				const size_t pageOffset = static_cast<size_t>(descriptorIndex % descriptorPageSize);
				const UINT descriptorsOnPage = (std::min)(
					descriptorCount - copiedDescriptorCount,
					static_cast<UINT>(descriptorPageSize - pageOffset));
				DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, false);
				if (page && page->trackedDescriptorCount.load(std::memory_order_relaxed))
				{
					if (!heap->active.load(std::memory_order_relaxed))
						return;

					for (UINT pageDescriptorIndex = 0;
						 pageDescriptorIndex < descriptorsOnPage;
						 ++pageDescriptorIndex)
					{
						records[outputOffset + copiedDescriptorCount + pageDescriptorIndex] =
							ReadPageDescriptor(*page, pageOffset + pageDescriptorIndex);
					}
				}
				copiedDescriptorCount += descriptorsOnPage;
			}
			return;
		}

		const SIZE_T rangeEnd = DescriptorRangeEnd(start, descriptorCount, descriptorIncrementSize);
		std::shared_lock<std::shared_mutex> lock(gDescriptorMutex);
		for (auto descriptorIt = gDescriptors.lower_bound(start);
			 descriptorIt != gDescriptors.end() && descriptorIt->first < rangeEnd;
			 ++descriptorIt)
		{
			const SIZE_T byteOffset = descriptorIt->first - start;
			if (byteOffset % descriptorIncrementSize != 0)
				continue;
			const SIZE_T descriptorIndex = byteOffset / descriptorIncrementSize;
			if (descriptorIndex < descriptorCount)
				records[outputOffset + descriptorIndex] = descriptorIt->second;
		}
	}

	void WriteDescriptorRange(
		SIZE_T start,
		UINT descriptorCount,
		UINT descriptorIncrementSize,
		DescriptorHeapRecord* heap,
		SIZE_T firstDescriptor,
		const std::vector<DescriptorRecord>& records,
		size_t inputOffset)
	{
		if (heap)
		{
			if (!heap->active.load(std::memory_order_relaxed))
				return;
			UINT writtenDescriptorCount = 0;
			while (writtenDescriptorCount < descriptorCount)
			{
				const SIZE_T descriptorIndex = firstDescriptor + writtenDescriptorCount;
				const size_t pageIndex = static_cast<size_t>(descriptorIndex / descriptorPageSize);
				const size_t pageOffset = static_cast<size_t>(descriptorIndex % descriptorPageSize);
				const UINT descriptorsOnPage = (std::min)(
					descriptorCount - writtenDescriptorCount,
					static_cast<UINT>(descriptorPageSize - pageOffset));
				bool pageNeedsCreation = false;
				for (UINT pageDescriptorIndex = 0;
					 pageDescriptorIndex < descriptorsOnPage && !pageNeedsCreation;
					 ++pageDescriptorIndex)
				{
					pageNeedsCreation = static_cast<bool>(
						records[inputOffset + writtenDescriptorCount + pageDescriptorIndex]);
				}

				DescriptorPage* page = GetDescriptorPage(*heap, pageIndex, pageNeedsCreation);
				if (page)
				{
					if (!heap->active.load(std::memory_order_relaxed))
						return;

					for (UINT pageDescriptorIndex = 0;
						 pageDescriptorIndex < descriptorsOnPage;
						 ++pageDescriptorIndex)
					{
						SetPageDescriptorLocked(
							*heap,
							*page,
							pageOffset + pageDescriptorIndex,
							records[inputOffset + writtenDescriptorCount + pageDescriptorIndex]);
					}
				}
				writtenDescriptorCount += descriptorsOnPage;
			}
			return;
		}

		const SIZE_T rangeEnd = DescriptorRangeEnd(start, descriptorCount, descriptorIncrementSize);
		std::unique_lock<std::shared_mutex> lock(gDescriptorMutex);
		auto destinationIt = gDescriptors.lower_bound(start);
		size_t erasedDescriptorCount = 0;
		while (destinationIt != gDescriptors.end() && destinationIt->first < rangeEnd)
		{
			destinationIt = gDescriptors.erase(destinationIt);
			++erasedDescriptorCount;
		}
		if (erasedDescriptorCount)
			gFallbackTrackedDescriptorCount.fetch_sub(erasedDescriptorCount, std::memory_order_relaxed);
		size_t insertedDescriptorCount = 0;
		for (UINT descriptorIndex = 0; descriptorIndex < descriptorCount; ++descriptorIndex)
		{
			const DescriptorRecord& record = records[inputOffset + descriptorIndex];
			if (!record)
				continue;
			const SIZE_T destination = start +
									   static_cast<SIZE_T>(descriptorIndex) * descriptorIncrementSize;
			MarkDescriptorPossiblyTracked(destination);
			TouchDescriptorMetadata(record.get());
			gDescriptors[destination] = record;
			++insertedDescriptorCount;
		}
		if (insertedDescriptorCount)
			gFallbackTrackedDescriptorCount.fetch_add(insertedDescriptorCount, std::memory_order_relaxed);
	}

	uint64_t CopyHeapDescriptorRange(const DescriptorCopySegment& segment)
	{
		if (!segment.sourceHeap || !segment.destinationHeap || !segment.descriptorCount)
			return 0;
		if (segment.sourceHeap == segment.destinationHeap &&
			segment.sourceFirstDescriptor == segment.destinationFirstDescriptor)
		{
			return 0;
		}

		UINT copiedDescriptorCount = 0;

		uint64_t changedDescriptorCount = 0;

		while (copiedDescriptorCount < segment.descriptorCount)
		{
			const SIZE_T sourceDescriptorIndex =
				segment.sourceFirstDescriptor + copiedDescriptorCount;
			const SIZE_T destinationDescriptorIndex =
				segment.destinationFirstDescriptor + copiedDescriptorCount;
			const size_t sourcePageIndex =
				static_cast<size_t>(sourceDescriptorIndex / descriptorPageSize);
			const size_t destinationPageIndex =
				static_cast<size_t>(destinationDescriptorIndex / descriptorPageSize);
			const size_t sourcePageOffset =
				static_cast<size_t>(sourceDescriptorIndex % descriptorPageSize);
			const size_t destinationPageOffset =
				static_cast<size_t>(destinationDescriptorIndex % descriptorPageSize);
			const UINT descriptorsOnPages = (std::min)({segment.descriptorCount - copiedDescriptorCount,
														static_cast<UINT>(descriptorPageSize - sourcePageOffset),
														static_cast<UINT>(descriptorPageSize - destinationPageOffset)});

			DescriptorPage* sourcePage = GetDescriptorPage(
				*segment.sourceHeap,
				sourcePageIndex,
				false);
			const bool sourcePageHasDescriptors = sourcePage &&
												  sourcePage->trackedDescriptorCount.load(std::memory_order_relaxed) != 0;
			DescriptorPage* destinationPage = GetDescriptorPage(
				*segment.destinationHeap,
				destinationPageIndex,
				sourcePageHasDescriptors);
			if (!destinationPage)
			{
				copiedDescriptorCount += descriptorsOnPages;
				continue;
			}

			if (!segment.sourceHeap->active.load(std::memory_order_relaxed) ||
				!segment.destinationHeap->active.load(std::memory_order_relaxed))
			{
				return changedDescriptorCount;
			}

			bool metadataChanged = false;

			//the common repeated-copy case can bypass both page locks and shared-owner updates.
			for (UINT descriptorIndex = 0; descriptorIndex < descriptorsOnPages; ++descriptorIndex)
			{
				const RenderPass::ResourceBindingDiagnostic* sourceIdentity = nullptr;

				if (sourcePageHasDescriptors)
					sourceIdentity = ReadPageDescriptorIdentity(*sourcePage, sourcePageOffset + descriptorIndex);

				if (ReadPageDescriptorIdentity(*destinationPage, destinationPageOffset + descriptorIndex) != sourceIdentity)
				{
					metadataChanged = true;

					break;
				}
			}

			if (!metadataChanged)
			{
				copiedDescriptorCount += descriptorsOnPages;

				continue;
			}

			const bool rangesOverlap = sourcePage == destinationPage && sourcePageOffset < destinationPageOffset + descriptorsOnPages && destinationPageOffset < sourcePageOffset + descriptorsOnPages;

			if (rangesOverlap)
			{
				//overlap is invalid in D3D12, but a snapshot keeps metadata predictable for the existing fallback.
				thread_local std::vector<DescriptorRecord> samePageDescriptors;

				samePageDescriptors.clear();

				for (UINT descriptorIndex = 0; descriptorIndex < descriptorsOnPages; ++descriptorIndex)
					samePageDescriptors.push_back(ReadPageDescriptor(*sourcePage, sourcePageOffset + descriptorIndex));

				for (UINT descriptorIndex = 0; descriptorIndex < descriptorsOnPages; ++descriptorIndex)
					changedDescriptorCount += SetPageDescriptorLocked(*segment.destinationHeap, *destinationPage, destinationPageOffset + descriptorIndex, samePageDescriptors[descriptorIndex]);
			}
			else
			{
				//no page locks: each slot is an atomic pointer to collector-owned metadata.
				for (UINT descriptorIndex = 0; descriptorIndex < descriptorsOnPages; ++descriptorIndex)
				{
					DescriptorRecord sourceRecord;

					if (sourcePage)
						sourceRecord = ReadPageDescriptor(*sourcePage, sourcePageOffset + descriptorIndex);

					//a missing source record deliberately clears stale destination metadata.
					changedDescriptorCount += SetPageDescriptorLocked(*segment.destinationHeap, *destinationPage, destinationPageOffset + descriptorIndex, sourceRecord);
				}
			}

			copiedDescriptorCount += descriptorsOnPages;
		}

		return changedDescriptorCount;
	}

	void RegisterDescriptorHeap(
		ID3D12DescriptorHeap* descriptorHeap,
		UINT descriptorIncrementSize,
		bool newlyCreated)
	{
		if (!descriptorHeap || IsInsideDescriptorMirrorOperation())
			return;

		const D3D12_DESCRIPTOR_HEAP_DESC description = descriptorHeap->GetDesc();
		if (!description.NumDescriptors || description.Type >= D3D12_DESCRIPTOR_HEAP_TYPE_NUM_TYPES)
			return;

		if (!descriptorIncrementSize)
		{
			ID3D12Device* device = nullptr;
			if (SUCCEEDED(descriptorHeap->GetDevice(IID_PPV_ARGS(&device))) && device)
			{
				descriptorIncrementSize = device->GetDescriptorHandleIncrementSize(description.Type);
				device->Release();
			}
		}
		if (!descriptorIncrementSize)
			return;

		const SIZE_T start = descriptorHeap->GetCPUDescriptorHandleForHeapStart().ptr;
		const SIZE_T end = DescriptorRangeEnd(
			start,
			description.NumDescriptors,
			descriptorIncrementSize);
		if (!start || end <= start)
			return;

		if (!newlyCreated)
		{
			std::shared_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
			const auto existingIt = gDescriptorHeaps.find(start);
			if (existingIt != gDescriptorHeaps.end() && existingIt->second &&
				existingIt->second->identity == descriptorHeap &&
				existingIt->second->end == end &&
				existingIt->second->descriptorIncrementSize == descriptorIncrementSize)
			{
				return;
			}
		}

		auto heap = std::make_shared<DescriptorHeapRecord>();
		heap->identity = descriptorHeap;
		heap->start = start;
		heap->end = end;
		heap->descriptorCount = description.NumDescriptors;
		heap->descriptorIncrementSize = descriptorIncrementSize;
		if ((descriptorIncrementSize & (descriptorIncrementSize - 1)) == 0)
		{
			uint32_t shift = 0;
			while ((1u << shift) < descriptorIncrementSize)
				++shift;
			heap->descriptorIncrementShift = shift;
		}
		heap->type = description.Type;

		heap->shaderVisible = (description.Flags & D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE) != 0;

		heap->descriptorContentsObservedFromCreation = newlyCreated;

		if (heap->shaderVisible)
		{
			Microsoft::WRL::ComPtr<ID3D12Device> device;

			D3D12_DESCRIPTOR_HEAP_DESC mirrorDescription = description;

			mirrorDescription.Flags = D3D12_DESCRIPTOR_HEAP_FLAG_NONE;

			ScopedDescriptorMirrorOperation mirrorOperation;

			if (SUCCEEDED(descriptorHeap->GetDevice(IID_PPV_ARGS(&device))) && SUCCEEDED(device->CreateDescriptorHeap(&mirrorDescription, IID_PPV_ARGS(&heap->descriptorMirror))))
			{
				heap->mirrorStart = heap->descriptorMirror->GetCPUDescriptorHandleForHeapStart();

				descriptorMirroringActive.store(true, std::memory_order_relaxed);

				PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorCreated);
			}
			else
				PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorCreationFailed);
		}
		heap->pageCount =
			(static_cast<size_t>(description.NumDescriptors) + descriptorPageSize - 1) /
			descriptorPageSize;
		heap->pages = std::make_unique<std::atomic<DescriptorPage*>[]>(heap->pageCount);
		for (size_t pageIndex = 0; pageIndex < heap->pageCount; ++pageIndex)
			heap->pages[pageIndex].store(nullptr, std::memory_order_relaxed);

		AttachDescriptorHeapFinalizer(descriptorHeap);

		std::unique_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
		const auto duplicateIt = gDescriptorHeaps.find(start);
		if (!newlyCreated && duplicateIt != gDescriptorHeaps.end() && duplicateIt->second &&
			duplicateIt->second->identity == descriptorHeap &&
			duplicateIt->second->end == end &&
			duplicateIt->second->descriptorIncrementSize == descriptorIncrementSize)
		{
			return;
		}

		auto firstOverlappingIt = gDescriptorHeaps.lower_bound(start);
		if (firstOverlappingIt != gDescriptorHeaps.begin())
		{
			auto previousIt = std::prev(firstOverlappingIt);
			if (previousIt->second && previousIt->second->end > start)
				firstOverlappingIt = previousIt;
		}
		while (firstOverlappingIt != gDescriptorHeaps.end() &&
			   firstOverlappingIt->first < end)
		{
			if (firstOverlappingIt->second && firstOverlappingIt->second->end > start)
			{
				DeactivateDescriptorHeap(firstOverlappingIt->second);
				//lookups hand out raw pointers, so the record must outlive any in-flight hook call.
				RetireDescriptorHeapRecord(firstOverlappingIt->second);
				firstOverlappingIt = gDescriptorHeaps.erase(firstOverlappingIt);
			}
			else
			{
				++firstOverlappingIt;
			}
		}

		//A heap first observed through SetDescriptorHeaps may predate the heap hook.
		//Move any metadata captured through the compatibility map into its indexed
		//slots. A genuinely new heap instead discards metadata from a recycled handle
		//range so an old resource can never bleed into the new heap.
		{
			std::unique_lock<std::shared_mutex> fallbackLock(gDescriptorMutex);
			auto descriptorIt = gDescriptors.lower_bound(start);
			size_t removedFallbackDescriptorCount = 0;
			while (descriptorIt != gDescriptors.end() && descriptorIt->first < end)
			{
				if (!newlyCreated)
				{
					const SIZE_T byteOffset = descriptorIt->first - start;
					if (byteOffset % descriptorIncrementSize == 0)
					{
						const SIZE_T descriptorIndex = byteOffset / descriptorIncrementSize;
						if (descriptorIndex < description.NumDescriptors)
						{
							SetHeapDescriptor(
								heap.get(),
								start + descriptorIndex * descriptorIncrementSize,
								descriptorIt->second);
						}
					}
				}
				descriptorIt = gDescriptors.erase(descriptorIt);
				++removedFallbackDescriptorCount;
			}
			if (removedFallbackDescriptorCount)
				gFallbackTrackedDescriptorCount.fetch_sub(
					removedFallbackDescriptorCount,
					std::memory_order_relaxed);
		}

		heap->heapGeneration = gDescriptorHeapGeneration.fetch_add(1, std::memory_order_acq_rel) + 1;
		gDescriptorHeaps[start] = std::move(heap);
	}

	void RegisterRootSignature(
		ID3D12RootSignature* rootSignature,
		const void* serializedRootSignature,
		SIZE_T serializedRootSignatureSize)
	{
		if (!rootSignature || !serializedRootSignature || !serializedRootSignatureSize)
			return;

		{
			std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
			if (gRootSignatures.find(rootSignature) != gRootSignatures.end())
				return;
		}

		ID3D12VersionedRootSignatureDeserializer* deserializer = nullptr;
		if (FAILED(D3D12CreateVersionedRootSignatureDeserializer(
				serializedRootSignature,
				serializedRootSignatureSize,
				IID_PPV_ARGS(&deserializer))) ||
			!deserializer)
		{
			return;
		}

		const D3D12_VERSIONED_ROOT_SIGNATURE_DESC* description =
			deserializer->GetUnconvertedRootSignatureDesc();
		RootSignatureLayout layout{};
		if (description)
		{
			UINT parameterCount = description->Desc_1_1.NumParameters;
			if (description->Version == D3D_ROOT_SIGNATURE_VERSION_1_0)
				parameterCount = description->Desc_1_0.NumParameters;
			layout.parameters.resize(parameterCount);

			for (UINT parameterIndex = 0; parameterIndex < parameterCount; ++parameterIndex)
			{
				RootParameterLayout& parameterLayout = layout.parameters[parameterIndex];
				if (description->Version == D3D_ROOT_SIGNATURE_VERSION_1_0)
				{
					const D3D12_ROOT_PARAMETER& parameter = description->Desc_1_0.pParameters[parameterIndex];
					parameterLayout.type = parameter.ParameterType;
					parameterLayout.shaderVisibility = parameter.ShaderVisibility;
					if (parameter.ParameterType == D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE)
					{
						parameterLayout.canReuseBinding = true;

						UINT appendedOffset = 0;
						for (UINT rangeIndex = 0; rangeIndex < parameter.DescriptorTable.NumDescriptorRanges; ++rangeIndex)
						{
							const D3D12_DESCRIPTOR_RANGE& range = parameter.DescriptorTable.pDescriptorRanges[rangeIndex];
							UINT tableOffset = range.OffsetInDescriptorsFromTableStart;
							if (tableOffset == D3D12_DESCRIPTOR_RANGE_OFFSET_APPEND)
								tableOffset = appendedOffset;
							parameterLayout.ranges.push_back({range.RangeType, range.NumDescriptors, range.BaseShaderRegister, range.RegisterSpace, tableOffset});
							if (range.NumDescriptors != UINT_MAX)
								appendedOffset = tableOffset + range.NumDescriptors;
						}
					}
					else if (parameter.ParameterType != D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS)
					{
						parameterLayout.shaderRegister = parameter.Descriptor.ShaderRegister;
						parameterLayout.registerSpace = parameter.Descriptor.RegisterSpace;
					}
				}
				else
				{
					const D3D12_ROOT_PARAMETER1& parameter = description->Desc_1_1.pParameters[parameterIndex];
					parameterLayout.type = parameter.ParameterType;
					parameterLayout.shaderVisibility = parameter.ShaderVisibility;
					if (parameter.ParameterType == D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE)
					{
						parameterLayout.canReuseBinding = true;

						UINT appendedOffset = 0;
						for (UINT rangeIndex = 0; rangeIndex < parameter.DescriptorTable.NumDescriptorRanges; ++rangeIndex)
						{
							const D3D12_DESCRIPTOR_RANGE1& range = parameter.DescriptorTable.pDescriptorRanges[rangeIndex];
							if (range.RangeType != D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER &&
								(range.Flags & D3D12_DESCRIPTOR_RANGE_FLAG_DATA_VOLATILE) == 0)
							{
								parameterLayout.canReuseBinding = false;
							}

							UINT tableOffset = range.OffsetInDescriptorsFromTableStart;
							if (tableOffset == D3D12_DESCRIPTOR_RANGE_OFFSET_APPEND)
								tableOffset = appendedOffset;
							parameterLayout.ranges.push_back({range.RangeType, range.NumDescriptors, range.BaseShaderRegister, range.RegisterSpace, tableOffset});
							if (range.NumDescriptors != UINT_MAX)
								appendedOffset = tableOffset + range.NumDescriptors;
						}
					}
					else if (parameter.ParameterType != D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS)
					{
						parameterLayout.shaderRegister = parameter.Descriptor.ShaderRegister;
						parameterLayout.registerSpace = parameter.Descriptor.RegisterSpace;
					}
				}
			}
		}

		deserializer->Release();
		std::unique_lock<std::shared_mutex> lock(gRootSignatureMutex);
		gRootSignatures[rootSignature] = std::move(layout);
	}

	void RegisterResource(ID3D12Resource* resource)
	{
		if (!resource)
			return;

		RenderPass::ResourceBindingDiagnostic resourceMetadata{};
		FillResourceMetadata(resource, resourceMetadata);
		if (!resourceMetadata.gpuAddress || !resourceMetadata.bufferSize)
			return;

		std::unique_lock<std::shared_mutex> lock(gResourceMutex);
		const uint64_t resourceStart = resourceMetadata.gpuAddress;
		uint64_t resourceEnd = resourceStart + resourceMetadata.bufferSize;
		if (resourceMetadata.bufferSize > (std::numeric_limits<uint64_t>::max)() - resourceStart)
			resourceEnd = (std::numeric_limits<uint64_t>::max)();

		auto resourceIt = gResourcesByGpuAddress.lower_bound(resourceStart);
		if (resourceIt != gResourcesByGpuAddress.begin())
		{
			auto previousIt = std::prev(resourceIt);
			const uint64_t previousSize = previousIt->second.bufferSize;
			if (previousSize && previousIt->first <= resourceStart &&
				resourceStart - previousIt->first < previousSize)
			{
				resourceIt = gResourcesByGpuAddress.erase(previousIt);
			}
		}
		while (resourceIt != gResourcesByGpuAddress.end() && resourceIt->first < resourceEnd)
			resourceIt = gResourcesByGpuAddress.erase(resourceIt);

		gResourcesByGpuAddress[resourceStart] = std::move(resourceMetadata);
	}

	void RegisterConstantBufferView(
		const D3D12_CONSTANT_BUFFER_VIEW_DESC* description,
		D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "CBV";
		if (description)
		{
			std::shared_lock<std::shared_mutex> lock(gResourceMutex);
			ResolveGpuVirtualAddressLocked(description->BufferLocation, binding);
			binding.bindingType = "CBV";
			binding.gpuAddress = description->BufferLocation;
			binding.bufferSize = description->SizeInBytes;
		}
		StoreDescriptor(destination, std::move(binding));
	}

	void RegisterShaderResourceView(
		ID3D12Resource* resource,
		const D3D12_SHADER_RESOURCE_VIEW_DESC* description,
		D3D12_CPU_DESCRIPTOR_HANDLE destination,
		bool trackAllShaderResourceViews)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "SRV";
		FillResourceMetadata(resource, binding);
		if (!trackAllShaderResourceViews)
		{
			if (!resource)
			{
				EraseDescriptorIfTracked(destination);
				return;
			}

			const bool supportedTexture =
				binding.resourceDimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D &&
				binding.resourceDepthOrArraySize == 1 &&
				binding.resourceSampleCount == 1;
			const bool supportedView = !description ||
									   (description->ViewDimension == D3D12_SRV_DIMENSION_TEXTURE2D &&
										description->Texture2D.PlaneSlice == 0);
			if (!supportedTexture || !supportedView)
			{
				EraseDescriptorIfTracked(destination);
				return;
			}
		}

		FillShaderResourceViewMetadata(description, binding);
		StoreDescriptor(destination, std::move(binding));
	}

	void RegisterUnorderedAccessView(
		ID3D12Resource* resource,
		ID3D12Resource* counterResource,
		const D3D12_UNORDERED_ACCESS_VIEW_DESC* description,
		D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RegisterResource(resource);
		RegisterResource(counterResource);
		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "UAV";
		FillResourceMetadata(resource, binding);
		FillUnorderedAccessViewMetadata(description, binding);
		StoreDescriptor(destination, std::move(binding));
	}

	void RegisterRenderTargetView(
		ID3D12Resource* resource,
		const D3D12_RENDER_TARGET_VIEW_DESC* description,
		D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "RTV";
		FillResourceMetadata(resource, binding);
		if (description)
		{
			binding.resourceFormat = static_cast<uint32_t>(description->Format);
			//the Debug Views preview copies the mip the RTV writes, the only subresource known to be a render target.
			if (description->ViewDimension == D3D12_RTV_DIMENSION_TEXTURE2D)
				binding.descriptorMostDetailedMip = description->Texture2D.MipSlice;
			else if (description->ViewDimension == D3D12_RTV_DIMENSION_TEXTURE2DARRAY)
				binding.descriptorMostDetailedMip = description->Texture2DArray.MipSlice;
		}
		StoreDescriptor(destination, std::move(binding));
	}

	void RegisterDepthStencilView(
		ID3D12Resource* resource,
		const D3D12_DEPTH_STENCIL_VIEW_DESC* description,
		D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "DSV";
		FillResourceMetadata(resource, binding);
		if (description)
			binding.resourceFormat = static_cast<uint32_t>(description->Format);
		StoreDescriptor(destination, std::move(binding));
	}

	void RegisterSampler(D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		IncrementUnmirroredDescriptorContentRevision(destination);

		RenderPass::ResourceBindingDiagnostic binding{};
		binding.bindingType = "Sampler";
		StoreDescriptor(destination, std::move(binding));
	}

	//slot index of a handle already known to lie in this heap; a shift on every shipping driver.
	SIZE_T DescriptorIndexInHeap(const DescriptorHeapRecord& heap, SIZE_T descriptor)
	{
		const SIZE_T byteOffset = descriptor - heap.start;

		if (heap.descriptorIncrementShift != UINT32_MAX)
			return byteOffset >> heap.descriptorIncrementShift;

		return byteOffset / heap.descriptorIncrementSize;
	}

	DescriptorHeapRecord* FindDescriptorCopySourceHeap(DescriptorCopyBatch& batch, SIZE_T sourceStart, UINT descriptorCount, UINT descriptorIncrementSize)
	{
		//game tables commonly gather many individual views from the same CPU heap. The game's native copy
		//already succeeded, so its handles are aligned and typed correctly: a pointer-range test is enough here
		//(DescriptorHeapRangeFits divides twice per source, and a table gathers ~24 sources).
		const SIZE_T sourceEnd = sourceStart + static_cast<SIZE_T>(descriptorCount) * descriptorIncrementSize;

		for (DescriptorHeapRecord* sourceHeap : batch.sourceHeapOwners)
		{
			if (sourceStart >= sourceHeap->start && sourceEnd <= sourceHeap->end && sourceEnd > sourceStart)
				return sourceHeap;
		}

		auto sourceHeap = FindDescriptorHeap(sourceStart, descriptorCount, descriptorIncrementSize);

		if (!sourceHeap || sourceHeap->shaderVisible)
			return nullptr;

		batch.sourceHeapOwners.push_back(sourceHeap);

		return sourceHeap;
	}

	bool PrepareDescriptorCopyBatch(DescriptorCopyBatch& batch, DescriptorHeapRecord& destinationHeap, SIZE_T destinationFirstDescriptor, UINT destinationDescriptorCount, UINT sourceRangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* sourceStarts, const UINT* sourceSizes, UINT descriptorIncrementSize, bool trackMetadata)
	{
		PerformanceMetrics::ScopedTimer preparationTimer(PerformanceMetrics::Timing::PrepareDescriptorCopyBatch, 256);

		const size_t firstDestinationPage = destinationFirstDescriptor / descriptorPageSize;

		const size_t lastDestinationPage = (destinationFirstDescriptor + destinationDescriptorCount - 1) / descriptorPageSize;

		for (size_t pageIndex = firstDestinationPage; pageIndex <= lastDestinationPage; ++pageIndex)
			batch.destinationPages.push_back(GetDescriptorPage(destinationHeap, pageIndex, true));

		UINT copiedDescriptors = 0;

		//mirror-only: the native mirror copy reads the game's own (already validated) sources, so nothing
		//about them needs resolving; only the total must match the destination table.
		if (!trackMetadata)
		{
			for (UINT rangeIndex = 0; rangeIndex < sourceRangeCount; ++rangeIndex)
			{
				const UINT sourceCount = sourceSizes ? sourceSizes[rangeIndex] : 1;

				if (sourceCount > destinationDescriptorCount - copiedDescriptors)
					return false;

				copiedDescriptors += sourceCount;
			}

			//mirror writers lock destination pages; every page locker uses address order.
			std::sort(batch.destinationPages.begin(), batch.destinationPages.end(), std::less<DescriptorPage*>{});

			return copiedDescriptors == destinationDescriptorCount;
		}

		//a scattered table that fits one page can publish every slot with a single count update
		//null sizes mean one descriptor per range, so the common case skips the size scan
		bool singleDescriptorSources = firstDestinationPage == lastDestinationPage;

		if (singleDescriptorSources && sourceSizes)
			singleDescriptorSources = std::none_of(sourceSizes, sourceSizes + sourceRangeCount, [](UINT count) { return count > 1; });

		if (singleDescriptorSources)
		{
			//the destination fits a single page and the count guard below bounds every scratch write
			for (UINT rangeIndex = 0; rangeIndex < sourceRangeCount; ++rangeIndex)
			{
				if (sourceSizes && !sourceSizes[rangeIndex])
					continue;

				if (copiedDescriptors >= destinationDescriptorCount)
					return false;

				DescriptorHeapRecord* sourceHeap = FindDescriptorCopySourceHeap(batch, sourceStarts[rangeIndex].ptr, 1, descriptorIncrementSize);

				if (!sourceHeap || sourceHeap->type != destinationHeap.type)
					return false;

				const SIZE_T sourceIndex = DescriptorIndexInHeap(*sourceHeap, sourceStarts[rangeIndex].ptr);
				DescriptorPage* sourcePage = GetDescriptorPage(*sourceHeap, sourceIndex / descriptorPageSize, false);
				const RenderPass::ResourceBindingDiagnostic* sourceIdentity = nullptr;

				if (sourcePage)
				{
					sourceIdentity = sourcePage->descriptorIdentities[sourceIndex % descriptorPageSize].load(std::memory_order_acquire);
					batch.containsTrackedMetadata |= sourceIdentity != nullptr;
				}

				batch.singlePageSourceIdentities[copiedDescriptors] = sourceIdentity;
				++copiedDescriptors;
			}

			if (copiedDescriptors != destinationDescriptorCount)
				return false;

			batch.containsTrackedMetadata |= batch.destinationPages.front()->trackedDescriptorCount.load(std::memory_order_relaxed) != 0;
			batch.usesSinglePageIdentityCopy = true;
			batch.singlePageDestinationOffset = destinationFirstDescriptor % descriptorPageSize;

			return true;
		}

		for (UINT rangeIndex = 0; rangeIndex < sourceRangeCount; ++rangeIndex)
		{
			UINT sourceCount = 1;

			if (sourceSizes)
				sourceCount = sourceSizes[rangeIndex];

			if (!sourceCount)
				continue;

			if (sourceCount > destinationDescriptorCount - copiedDescriptors)
				return false;

			DescriptorHeapRecord* sourceHeap = FindDescriptorCopySourceHeap(batch, sourceStarts[rangeIndex].ptr, sourceCount, descriptorIncrementSize);

			//unregistered or shader-visible sources keep the existing general copy path.
			if (!sourceHeap || sourceHeap->type != destinationHeap.type)
				return false;

			const SIZE_T sourceFirstDescriptor = DescriptorIndexInHeap(*sourceHeap, sourceStarts[rangeIndex].ptr);

			UINT rangeOffset = 0;

			while (rangeOffset < sourceCount)
			{
				const SIZE_T sourceIndex = sourceFirstDescriptor + rangeOffset;

				const SIZE_T destinationIndex = destinationFirstDescriptor + copiedDescriptors + rangeOffset;

				DescriptorCopyBatchSpan span;

				span.sourcePage = GetDescriptorPage(*sourceHeap, sourceIndex / descriptorPageSize, false);

				span.destinationPage = batch.destinationPages[destinationIndex / descriptorPageSize - firstDestinationPage];

				span.sourceOffset = sourceIndex % descriptorPageSize;

				span.destinationOffset = destinationIndex % descriptorPageSize;

				span.descriptorCount = (std::min)({sourceCount - rangeOffset, static_cast<UINT>(descriptorPageSize - span.sourceOffset), static_cast<UINT>(descriptorPageSize - span.destinationOffset)});

				if (span.sourcePage)
					batch.containsTrackedMetadata |= span.sourcePage->trackedDescriptorCount.load(std::memory_order_relaxed) != 0;

				batch.containsTrackedMetadata |= span.destinationPage->trackedDescriptorCount.load(std::memory_order_relaxed) != 0;

				batch.spans.push_back(span);

				rangeOffset += span.descriptorCount;
			}

			copiedDescriptors += sourceCount;
		}

		if (copiedDescriptors != destinationDescriptorCount)
			return false;

		//all users of these locks use address order, including full inherited-table cloning. Destination pages
		//are consecutive in the heap but their records are separate allocations, so sort after indexing above.
		std::sort(batch.destinationPages.begin(), batch.destinationPages.end(), std::less<DescriptorPage*>{});

		return true;
	}

	bool DescriptorCopyBatchIsActive(const DescriptorCopyBatch& batch, const DescriptorHeapRecord& destinationHeap)
	{
		if (!destinationHeap.active.load(std::memory_order_acquire))
			return false;

		for (const auto& sourceHeap : batch.sourceHeapOwners)
		{
			if (!sourceHeap->active.load(std::memory_order_acquire))
				return false;
		}

		return true;
	}

	void MirrorDescriptorCopyBatch(DescriptorCopyBatch& batch, ID3D12Device* device, DescriptorHeapRecord& destinationHeap, SIZE_T destinationFirstDescriptor, UINT destinationDescriptorCount, UINT sourceRangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* sourceStarts, const UINT* sourceSizes)
	{
		if (!device)
			return;

		PerformanceMetrics::ScopedTimer mirrorTimer(PerformanceMetrics::Timing::UpdateDescriptorMirrors, 256);

		std::unique_lock<std::shared_mutex> singlePageLock;
		const bool singlePage = batch.destinationPages.size() == 1;
		if (singlePage)
			singlePageLock = std::unique_lock<std::shared_mutex>(batch.destinationPages.front()->mirrorMutex);
		else
		{
			batch.destinationLocks.reserve(batch.destinationPages.size());
			for (DescriptorPage* page : batch.destinationPages)
				batch.destinationLocks.emplace_back(page->mirrorMutex);
		}

		if (DescriptorCopyBatchIsActive(batch, destinationHeap))
		{
			const D3D12_CPU_DESCRIPTOR_HANDLE mirrorDestination{destinationHeap.mirrorStart.ptr + destinationFirstDescriptor * destinationHeap.descriptorIncrementSize};

			ScopedDescriptorMirrorOperation mirrorOperation;

			//keep the game's gather operation intact: one native copy replaces a driver call for every input view.
			IncrementDescriptorContentRevision(destinationHeap);
			device->CopyDescriptors(1, &mirrorDestination, &destinationDescriptorCount, sourceRangeCount, sourceStarts, sourceSizes, destinationHeap.type);

			UINT copiedDescriptors = 0;

			//the common table fits one page, so its locked page is already available.
			if (singlePage)
			{
				DescriptorPage& page = *batch.destinationPages.front();
				const size_t pageOffset = destinationFirstDescriptor % descriptorPageSize;
				std::fill_n(page.mirrorDescriptorsWritten.begin() + pageOffset, destinationDescriptorCount, true);
				std::fill_n(page.mirrorDescriptorsUnobserved.begin() + pageOffset, destinationDescriptorCount, false);
				copiedDescriptors = destinationDescriptorCount;
			}

			while (copiedDescriptors < destinationDescriptorCount)
			{
				const SIZE_T destinationIndex = destinationFirstDescriptor + copiedDescriptors;

				DescriptorPage* page = GetDescriptorPage(destinationHeap, destinationIndex / descriptorPageSize, false);

				const size_t pageOffset = destinationIndex % descriptorPageSize;

				const UINT pageDescriptorCount = (std::min)(destinationDescriptorCount - copiedDescriptors, static_cast<UINT>(descriptorPageSize - pageOffset));

				std::fill_n(page->mirrorDescriptorsWritten.begin() + pageOffset, pageDescriptorCount, true);

				std::fill_n(page->mirrorDescriptorsUnobserved.begin() + pageOffset, pageDescriptorCount, false);

				copiedDescriptors += pageDescriptorCount;
			}

			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMirrorDescriptorsWritten, copiedDescriptors);
		}

		batch.destinationLocks.clear();
	}

	bool CopyDescriptorBatchMetadata(DescriptorCopyBatch& batch, DescriptorHeapRecord& destinationHeap, UINT destinationDescriptorCount)
	{
		if (!batch.containsTrackedMetadata)
			return false;

		PerformanceMetrics::ScopedTimer metadataTimer(PerformanceMetrics::Timing::CopyDescriptorBatchMetadata, 256);

		uint64_t changedDescriptors = 0;

		//one pass. A compare-only pre-pass used to run first, but in-game ~98% of ring-heap slots change on
		//every copy, so it read every slot twice. No page locks or reference counts either: the slot pointer is
		//the whole state, and concurrent writes to one slot are already undefined in D3D12, so a plain store
		//replaces the locked exchange (a full barrier per descriptor).
		if (DescriptorCopyBatchIsActive(batch, destinationHeap))
		{
			const uint32_t epoch = gMetadataEpoch.load(std::memory_order_relaxed);
			int64_t trackedDelta = 0;

			//both gather paths must stamp metadata before publishing it to the collector
			const auto publishRange = [&](DescriptorPage& destinationPage, size_t firstSlot, UINT count, auto readIdentity)
			{
				int64_t pageTrackedDelta = 0;

				for (UINT descriptorIndex = 0; descriptorIndex < count; ++descriptorIndex)
				{
					const RenderPass::ResourceBindingDiagnostic* sourceIdentity = readIdentity(descriptorIndex);
					auto& slot = destinationPage.descriptorIdentities[firstSlot + descriptorIndex];

					const RenderPass::ResourceBindingDiagnostic* previous = slot.load(std::memory_order_relaxed);

					if (previous == sourceIdentity)
						continue;

					//stamp before publishing so a collector scan that misses this slot still sees the record as in use.
					if (sourceIdentity)
					{
						DescriptorMetadataRecord* record = AsMetadataRecord(sourceIdentity);

						if (record->useEpoch.load(std::memory_order_relaxed) != epoch)
							record->useEpoch.store(epoch, std::memory_order_relaxed);
					}

					slot.store(sourceIdentity, std::memory_order_release);

					pageTrackedDelta += static_cast<int64_t>(sourceIdentity != nullptr) - static_cast<int64_t>(previous != nullptr);

					++changedDescriptors;
				}

				//counts change only on null <-> tracked transitions: one atomic per span instead of per slot.
				if (pageTrackedDelta > 0)
					destinationPage.trackedDescriptorCount.fetch_add(static_cast<uint32_t>(pageTrackedDelta), std::memory_order_relaxed);
				else if (pageTrackedDelta < 0)
					destinationPage.trackedDescriptorCount.fetch_sub(static_cast<uint32_t>(-pageTrackedDelta), std::memory_order_relaxed);

				trackedDelta += pageTrackedDelta;
			};

			if (batch.usesSinglePageIdentityCopy)
			{
				publishRange(*batch.destinationPages.front(), batch.singlePageDestinationOffset, destinationDescriptorCount, [&](UINT index)
				{
					return batch.singlePageSourceIdentities[index];
				});
			}
			else
			{
				for (const DescriptorCopyBatchSpan& span : batch.spans)
				{
					publishRange(*span.destinationPage, span.destinationOffset, span.descriptorCount, [&](UINT index) -> const RenderPass::ResourceBindingDiagnostic*
					{
						if (!span.sourcePage)
							return nullptr;

						return span.sourcePage->descriptorIdentities[span.sourceOffset + index].load(std::memory_order_acquire);
					});
				}
			}

			if (trackedDelta > 0)
				destinationHeap.trackedDescriptorCount.fetch_add(static_cast<size_t>(trackedDelta), std::memory_order_relaxed);
			else if (trackedDelta < 0)
				destinationHeap.trackedDescriptorCount.fetch_sub(static_cast<size_t>(-trackedDelta), std::memory_order_relaxed);
		}

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataChanged, changedDescriptors);

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataUnchanged, destinationDescriptorCount - changedDescriptors);

		return true;
	}

	bool GetContiguousDescriptorDestination(UINT rangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* rangeStarts, const UINT* rangeSizes, UINT descriptorIncrementSize, SIZE_T& destinationStart, UINT& descriptorCount)
	{
		descriptorCount = 0;

		for (UINT rangeIndex = 0; rangeIndex < rangeCount; ++rangeIndex)
		{
			UINT rangeSize = 1;

			if (rangeSizes)
				rangeSize = rangeSizes[rangeIndex];

			if (!rangeSize)
				continue;

			if (!descriptorCount)
				destinationStart = rangeStarts[rangeIndex].ptr;

			if (rangeSize > UINT_MAX - descriptorCount || rangeStarts[rangeIndex].ptr != DescriptorRangeEnd(destinationStart, descriptorCount, descriptorIncrementSize))
				return false;

			descriptorCount += rangeSize;
		}

		return descriptorCount != 0;
	}

	bool TryCopyDescriptorBatch(UINT destinationRangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* destinationStarts, const UINT* destinationSizes, UINT sourceRangeCount, const D3D12_CPU_DESCRIPTOR_HANDLE* sourceStarts, const UINT* sourceSizes, UINT descriptorIncrementSize, ID3D12Device* device, bool trackMetadata, bool& inspectedTrackedDescriptors)
	{
		//the game frequently builds one contiguous GPU table from many scattered CPU views.
		//several adjacent destination ranges describe the same table and can share this batch too.
		if (!destinationRangeCount || sourceRangeCount < 2)
			return false;

		UINT destinationDescriptorCount = 1;

		SIZE_T destinationStart = destinationStarts[0].ptr;

		if (destinationSizes)
			destinationDescriptorCount = destinationSizes[0];

		if (destinationRangeCount > 1 && !GetContiguousDescriptorDestination(destinationRangeCount, destinationStarts, destinationSizes, descriptorIncrementSize, destinationStart, destinationDescriptorCount))
			return false;

		auto destinationHeap = FindDescriptorHeap(destinationStart, destinationDescriptorCount, descriptorIncrementSize);

		if (!destinationHeap || !destinationHeap->shaderVisible || (device && !destinationHeap->descriptorMirror))
			return false;

		thread_local DescriptorCopyBatch batch;

		batch.Reset();

		const SIZE_T destinationFirstDescriptor = (destinationStart - destinationHeap->start) / descriptorIncrementSize;

		if (!PrepareDescriptorCopyBatch(batch, *destinationHeap, destinationFirstDescriptor, destinationDescriptorCount, sourceRangeCount, sourceStarts, sourceSizes, descriptorIncrementSize, trackMetadata))
		{
			batch.Reset();

			return false;
		}

		MirrorDescriptorCopyBatch(batch, device, *destinationHeap, destinationFirstDescriptor, destinationDescriptorCount, sourceRangeCount, sourceStarts, sourceSizes);

		if (trackMetadata)
			inspectedTrackedDescriptors = CopyDescriptorBatchMetadata(batch, *destinationHeap, destinationDescriptorCount);

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorCopyBatched);

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorCopyBatchedDescriptors, destinationDescriptorCount);

		if (destinationRangeCount > 1)
			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorCopyContiguousRangesBatched);

		batch.Reset();

		return true;
	}

	bool CopyDescriptors(
		UINT destinationRangeCount,
		const D3D12_CPU_DESCRIPTOR_HANDLE* destinationRangeStarts,
		const UINT* destinationRangeSizes,
		UINT sourceRangeCount,
		const D3D12_CPU_DESCRIPTOR_HANDLE* sourceRangeStarts,
		const UINT* sourceRangeSizes,
		UINT descriptorIncrementSize,
		ID3D12Device* device,
		bool trackMetadata)
	{
		if (!destinationRangeStarts || !sourceRangeStarts || !descriptorIncrementSize)
			return false;

		PerformanceMetrics::ScopedTimer registryTimer(
			PerformanceMetrics::Timing::DescriptorRegistryTrackedPropagation,
			512);
		bool inspectedTrackedDescriptors = false;

		if (TryCopyDescriptorBatch(destinationRangeCount, destinationRangeStarts, destinationRangeSizes, sourceRangeCount, sourceRangeStarts, sourceRangeSizes, descriptorIncrementSize, device, trackMetadata, inspectedTrackedDescriptors))
			return inspectedTrackedDescriptors;

		uint64_t inspectedHeapDescriptorCount = 0;

		uint64_t changedHeapDescriptorCount = 0;

		thread_local std::vector<DescriptorRecord> fallbackDescriptors;
		DescriptorCopySegment pendingSegment{};
		const auto propagatePendingSegment = [&]()
		{
			if (!pendingSegment.descriptorCount)
				return;

			ResolveDescriptorCopySegment(pendingSegment, descriptorIncrementSize);

			//mirror every native write, even if its diagnostic metadata is untracked or unchanged.
			MirrorDescriptorCopy(device, pendingSegment);

			if (!trackMetadata)
			{
				pendingSegment = {};

				return;
			}

			const bool segmentMayContainTracked = DescriptorRangeMayContainTracked(
													  pendingSegment.sourceStart,
													  pendingSegment.descriptorCount,
													  descriptorIncrementSize,
													  pendingSegment.sourceHeap,
													  pendingSegment.sourceFirstDescriptor) ||
												  DescriptorRangeMayContainTracked(
													  pendingSegment.destinationStart,
													  pendingSegment.descriptorCount,
													  descriptorIncrementSize,
													  pendingSegment.destinationHeap,
													  pendingSegment.destinationFirstDescriptor);
			if (segmentMayContainTracked)
			{
				IncrementUnmirroredDescriptorContentRevision(pendingSegment);

				inspectedTrackedDescriptors = true;
				if (pendingSegment.sourceHeap && pendingSegment.destinationHeap)
				{
					changedHeapDescriptorCount += CopyHeapDescriptorRange(pendingSegment);

					inspectedHeapDescriptorCount += pendingSegment.descriptorCount;
				}
				else
				{
					fallbackDescriptors.clear();
					AppendDescriptorRange(
						pendingSegment.sourceStart,
						pendingSegment.descriptorCount,
						descriptorIncrementSize,
						pendingSegment.sourceHeap,
						pendingSegment.sourceFirstDescriptor,
						fallbackDescriptors);
					WriteDescriptorRange(
						pendingSegment.destinationStart,
						pendingSegment.descriptorCount,
						descriptorIncrementSize,
						pendingSegment.destinationHeap,
						pendingSegment.destinationFirstDescriptor,
						fallbackDescriptors,
						0);
				}
			}
			pendingSegment = {};
		};

		UINT destinationRangeIndex = 0;
		UINT sourceRangeIndex = 0;
		UINT destinationOffset = 0;
		UINT sourceOffset = 0;
		while (destinationRangeIndex < destinationRangeCount && sourceRangeIndex < sourceRangeCount)
		{
			UINT destinationRangeSize = 1;
			UINT sourceRangeSize = 1;
			if (destinationRangeSizes)
				destinationRangeSize = destinationRangeSizes[destinationRangeIndex];
			if (sourceRangeSizes)
				sourceRangeSize = sourceRangeSizes[sourceRangeIndex];
			const UINT copyCount = (std::min)(
				destinationRangeSize - destinationOffset,
				sourceRangeSize - sourceOffset);
			if (copyCount)
			{
				const SIZE_T destinationStart =
					destinationRangeStarts[destinationRangeIndex].ptr +
					static_cast<SIZE_T>(destinationOffset) * descriptorIncrementSize;
				const SIZE_T sourceStart =
					sourceRangeStarts[sourceRangeIndex].ptr +
					static_cast<SIZE_T>(sourceOffset) * descriptorIncrementSize;
				const bool continuesPendingSegment = pendingSegment.descriptorCount &&
													 pendingSegment.descriptorCount <= UINT_MAX - copyCount &&
													 pendingSegment.destinationStart +
															 static_cast<SIZE_T>(pendingSegment.descriptorCount) * descriptorIncrementSize ==
														 destinationStart &&
													 pendingSegment.sourceStart +
															 static_cast<SIZE_T>(pendingSegment.descriptorCount) * descriptorIncrementSize ==
														 sourceStart;
				if (continuesPendingSegment)
					pendingSegment.descriptorCount += copyCount;
				else
				{
					propagatePendingSegment();
					pendingSegment = {destinationStart, sourceStart, copyCount};
				}
			}

			destinationOffset += copyCount;
			sourceOffset += copyCount;
			if (destinationOffset == destinationRangeSize)
			{
				++destinationRangeIndex;
				destinationOffset = 0;
			}
			if (sourceOffset == sourceRangeSize)
			{
				++sourceRangeIndex;
				sourceOffset = 0;
			}
		}
		propagatePendingSegment();

		//count once per API call, not for every slot or scatter/gather segment.
		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataChanged, changedHeapDescriptorCount);

		PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataUnchanged, inspectedHeapDescriptorCount - changedHeapDescriptorCount);

		return inspectedTrackedDescriptors;
	}

	bool CopyDescriptorsSimple(
		UINT descriptorCount,
		D3D12_CPU_DESCRIPTOR_HANDLE destinationStart,
		D3D12_CPU_DESCRIPTOR_HANDLE sourceStart,
		UINT descriptorIncrementSize,
		ID3D12Device* device,
		bool trackMetadata)
	{
		if (!descriptorIncrementSize)
			return false;

		DescriptorCopySegment segment{
			destinationStart.ptr,
			sourceStart.ptr,
			descriptorCount};
		ResolveDescriptorCopySegment(segment, descriptorIncrementSize);

		MirrorDescriptorCopy(device, segment);

		if (!trackMetadata)
			return false;
		if (!DescriptorRangeMayContainTracked(
				segment.sourceStart,
				segment.descriptorCount,
				descriptorIncrementSize,
				segment.sourceHeap,
				segment.sourceFirstDescriptor) &&
			!DescriptorRangeMayContainTracked(
				segment.destinationStart,
				segment.descriptorCount,
				descriptorIncrementSize,
				segment.destinationHeap,
				segment.destinationFirstDescriptor))
		{
			return false;
		}

		IncrementUnmirroredDescriptorContentRevision(segment);

		PerformanceMetrics::ScopedTimer registryTimer(
			PerformanceMetrics::Timing::DescriptorRegistryTrackedPropagation,
			512);
		if (segment.sourceHeap && segment.destinationHeap)
		{
			const uint64_t changedDescriptorCount = CopyHeapDescriptorRange(segment);

			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataChanged, changedDescriptorCount);

			PerformanceMetrics::Increment(PerformanceMetrics::Counter::DescriptorMetadataUnchanged, segment.descriptorCount - changedDescriptorCount);

			return true;
		}
		thread_local std::vector<DescriptorRecord> copiedDescriptors;
		copiedDescriptors.clear();
		AppendDescriptorRange(
			segment.sourceStart,
			segment.descriptorCount,
			descriptorIncrementSize,
			segment.sourceHeap,
			segment.sourceFirstDescriptor,
			copiedDescriptors);
		WriteDescriptorRange(
			segment.destinationStart,
			segment.descriptorCount,
			descriptorIncrementSize,
			segment.destinationHeap,
			segment.destinationFirstDescriptor,
			copiedDescriptors,
			0);
		return true;
	}

	bool ResolveDescriptor(
		D3D12_CPU_DESCRIPTOR_HANDLE descriptor,
		RenderPass::ResourceBindingDiagnostic& outBinding)
	{
		const DescriptorRecord record = ReadDescriptorRecord(descriptor.ptr);
		if (!record)
			return false;
		outBinding = *record;
		outBinding.cpuDescriptorHandle = descriptor.ptr;
		return true;
	}

	UINT CountContiguousDescriptors(
		D3D12_CPU_DESCRIPTOR_HANDLE firstDescriptor,
		UINT descriptorIncrementSize,
		UINT maximumDescriptors)
	{
		if (!firstDescriptor.ptr || !descriptorIncrementSize || !maximumDescriptors)
			return 0;

		UINT descriptorCount = 0;
		for (; descriptorCount < maximumDescriptors; ++descriptorCount)
		{
			const SIZE_T descriptor = firstDescriptor.ptr +
									  static_cast<SIZE_T>(descriptorCount) * descriptorIncrementSize;
			if (!ReadDescriptorRecord(descriptor))
				break;
		}
		return descriptorCount;
	}

	bool ResolveGpuVirtualAddress(
		D3D12_GPU_VIRTUAL_ADDRESS gpuAddress,
		RenderPass::ResourceBindingDiagnostic& outBinding)
	{
		std::shared_lock<std::shared_mutex> lock(gResourceMutex);
		return ResolveGpuVirtualAddressLocked(gpuAddress, outBinding);
	}

	namespace
	{
		//incremental mark-and-sweep over every metadata page, driven from the present thread.
		struct MetadataCollectorState
		{
			bool scanning = false;
			uint32_t epoch = 0;
			std::vector<std::shared_ptr<DescriptorHeapRecord>> heaps;
			size_t heapIndex = 0;
			size_t pageIndex = 0;
			ULONGLONG lastSweepTick = 0;
		};

		MetadataCollectorState gCollector;

		//pause between background cycles. A record is deleted at least two full cycles (> 2 s) after the
		//last slot holding it was overwritten, far longer than any reader keeps a pointer.
		constexpr ULONGLONG metadataCollectionIntervalMilliseconds = 1000;

		void MarkMetadata(const RenderPass::ResourceBindingDiagnostic* metadata, uint32_t epoch)
		{
			DescriptorMetadataRecord* record = AsMetadataRecord(metadata);

			if (record->markEpoch != epoch)
				record->markEpoch = epoch;
		}

		void BeginMetadataCollection()
		{
			//writers that read the previous epoch stamp records with it; the sweep keeps those too.
			gCollector.epoch = gMetadataEpoch.fetch_add(1, std::memory_order_acq_rel) + 1;
			gCollector.heaps.clear();
			gCollector.heapIndex = 0;
			gCollector.pageIndex = 0;

			{
				std::shared_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
				gCollector.heaps.reserve(gDescriptorHeaps.size());

				for (const auto& heapEntry : gDescriptorHeaps)
				{
					if (heapEntry.second)
						gCollector.heaps.push_back(heapEntry.second);
				}
			}

			{
				std::shared_lock<std::shared_mutex> lock(gDescriptorMutex);

				for (const auto& descriptorEntry : gDescriptors)
				{
					if (descriptorEntry.second)
						MarkMetadata(descriptorEntry.second.get(), gCollector.epoch);
				}
			}

			gCollector.scanning = true;
		}

		bool ScanMetadataPages(size_t pageBudget)
		{
			while (gCollector.heapIndex < gCollector.heaps.size() && pageBudget)
			{
				DescriptorHeapRecord& heap = *gCollector.heaps[gCollector.heapIndex];

				if (gCollector.pageIndex >= heap.pageCount || !heap.trackedDescriptorCount.load(std::memory_order_relaxed))
				{
					++gCollector.heapIndex;
					gCollector.pageIndex = 0;
					continue;
				}

				DescriptorPage* page = heap.pages[gCollector.pageIndex++].load(std::memory_order_acquire);

				if (!page || !page->trackedDescriptorCount.load(std::memory_order_relaxed))
					continue;

				--pageBudget;

				for (const auto& slot : page->descriptorIdentities)
				{
					if (const RenderPass::ResourceBindingDiagnostic* metadata = slot.load(std::memory_order_acquire))
						MarkMetadata(metadata, gCollector.epoch);
				}
			}

			return gCollector.heapIndex >= gCollector.heaps.size();
		}

		bool MetadataReachable(const DescriptorMetadataRecord& record, uint32_t epoch)
		{
			//useEpoch >= epoch - 1 covers a writer that read the epoch just before this cycle began.
			return record.markEpoch == epoch || record.useEpoch.load(std::memory_order_relaxed) + 1 >= epoch;
		}

		void SweepMetadata()
		{
			const uint32_t epoch = gCollector.epoch;
			std::vector<DescriptorMetadataRecord*> resurrected;
			uint64_t deletedCount = 0;

			//records rejected one sweep ago are deleted only if this whole cycle also never saw them. A thread
			//that read one just before its last slot was overwritten may have stored it again since; this
			//cycle's scan (or that store's stamp) brings it back instead of freeing a live record.
			for (DescriptorMetadataRecord* record : gDoomedMetadataRecords)
			{
				if (MetadataReachable(*record, epoch))
				{
					resurrected.push_back(record);
					continue;
				}

				delete record;
				++deletedCount;
			}

			gLiveDescriptorMetadataCount.fetch_sub(deletedCount, std::memory_order_relaxed);
			gReclaimedMetadataRecordCount.fetch_add(deletedCount, std::memory_order_relaxed);
			gDoomedMetadataRecords.clear();
			gOwnedMetadataRecords.insert(gOwnedMetadataRecords.end(), resurrected.begin(), resurrected.end());

			//records created since the last sweep join the owned set; their useEpoch keeps them this cycle.
			DescriptorMetadataRecord* created = gCreatedMetadataRecords.exchange(nullptr, std::memory_order_acquire);

			while (created)
			{
				DescriptorMetadataRecord* next = created->nextCreated;
				gOwnedMetadataRecords.push_back(created);
				created = next;
			}

			size_t keptCount = 0;

			for (DescriptorMetadataRecord* record : gOwnedMetadataRecords)
			{
				if (MetadataReachable(*record, epoch))
					gOwnedMetadataRecords[keptCount++] = record;
				else
					gDoomedMetadataRecords.push_back(record);
			}

			gOwnedMetadataRecords.resize(keptCount);
			gCollector.heaps.clear();
			gCollector.heaps.shrink_to_fit();
			gCollector.scanning = false;
			gCollector.lastSweepTick = GetTickCount64();
		}
	} //namespace

	//serializes complete cycles between the background collector and tests that force one.
	std::mutex gCollectorCycleMutex;
	std::atomic<bool> gCollectorThreadStarted{false};

	void RunDescriptorMetadataCollectionCycle()
	{
		std::lock_guard<std::mutex> lock(gCollectorCycleMutex);

		if (!gCollector.scanning)
			BeginMetadataCollection();

		while (!ScanMetadataPages(SIZE_MAX))
		{
		}

		SweepMetadata();

		//after the sweep: pages of a removed heap stay readable through its retired record for the grace period.
		ReleaseDestroyedDescriptorHeapRecords();
	}

	namespace
	{
		DWORD WINAPI DescriptorMetadataCollectorThread(LPVOID)
		{
			//the game creates tens of thousands of views per second. Collecting on the present thread put
			//multi-millisecond sweeps (and the deletes) on the frame's critical path, so a background thread
			//at below-normal priority owns the whole cycle; nothing here blocks a recording thread.
			SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);

			for (;;)
			{
				Sleep(static_cast<DWORD>(metadataCollectionIntervalMilliseconds));
				PerformanceMetrics::ScopedTimer collectTimer(PerformanceMetrics::Timing::CollectDescriptorMetadata);
				RunDescriptorMetadataCollectionCycle();
				ReleaseExpiredDescriptorHeapRecords();
			}
		}
	} //namespace

	void CollectDescriptorMetadata()
	{
		//called every present; only the first call does anything (starts the collector thread).
		if (gCollectorThreadStarted.load(std::memory_order_relaxed) || gCollectorThreadStarted.exchange(true, std::memory_order_acq_rel))
			return;

		HANDLE thread = CreateThread(nullptr, 0, DescriptorMetadataCollectorThread, nullptr, 0, nullptr);

		if (thread)
			CloseHandle(thread);
	}

	uint64_t GetReclaimedDescriptorMetadataCount()
	{
		return gReclaimedMetadataRecordCount.load(std::memory_order_relaxed);
	}

	RegistryStatistics GetStatistics()
	{
		RegistryStatistics statistics{};
		statistics.fallbackDescriptorCount =
			gFallbackTrackedDescriptorCount.load(std::memory_order_relaxed);
		{
			std::shared_lock<std::shared_mutex> lock(gDescriptorHeapMutex);
			statistics.descriptorHeapCount = gDescriptorHeaps.size();
			for (const auto& heapEntry : gDescriptorHeaps)
			{
				const std::shared_ptr<DescriptorHeapRecord>& heap = heapEntry.second;
				if (heap && heap->active.load(std::memory_order_relaxed))
				{
					statistics.heapDescriptorCount +=
						heap->trackedDescriptorCount.load(std::memory_order_relaxed);

					if (heap->descriptorMirror)
					{
						++statistics.descriptorMirrorHeapCount;

						statistics.descriptorMirrorCapacity += heap->descriptorCount;
					}
				}
			}
		}
		statistics.descriptorMetadataCount =
			gLiveDescriptorMetadataCount.load(std::memory_order_relaxed);
		statistics.releasedDestroyedDescriptorHeapCount =
			gReleasedDestroyedDescriptorHeapCount.load(std::memory_order_relaxed);
		statistics.descriptorCount =
			statistics.heapDescriptorCount + statistics.fallbackDescriptorCount;
		{
			std::shared_lock<std::shared_mutex> lock(gResourceMutex);
			statistics.bufferResourceCount = gResourcesByGpuAddress.size();
		}
		{
			std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
			statistics.rootSignatureCount = gRootSignatures.size();
		}
		return statistics;
	}

	void AnnotateRootDescriptor(
		ID3D12RootSignature* rootSignature,
		UINT rootParameterIndex,
		RenderPass::ResourceBindingDiagnostic& binding)
	{
		if (!rootSignature)
			return;

		std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
		const auto rootSignatureIt = gRootSignatures.find(rootSignature);
		if (rootSignatureIt == gRootSignatures.end() ||
			rootParameterIndex >= rootSignatureIt->second.parameters.size())
		{
			return;
		}

		const RootParameterLayout& parameter = rootSignatureIt->second.parameters[rootParameterIndex];
		binding.shaderRegister = parameter.shaderRegister;
		binding.registerSpace = parameter.registerSpace;
	}

	void ResolveDescriptorTable(
		ID3D12RootSignature* rootSignature,
		UINT rootParameterIndex,
		D3D12_CPU_DESCRIPTOR_HANDLE tableStart,
		uint32_t descriptorHeapType,
		uint32_t firstDescriptorIndex,
		UINT descriptorIncrementSize,
		uint32_t maximumDescriptors,
		const std::string& pipeline,
		std::vector<RenderPass::ResourceBindingDiagnostic>& outBindings)
	{
		if (!rootSignature || !tableStart.ptr || !descriptorIncrementSize || !maximumDescriptors)
			return;

		std::shared_lock<std::shared_mutex> rootSignatureLock(gRootSignatureMutex);
		const auto rootSignatureIt = gRootSignatures.find(rootSignature);
		if (rootSignatureIt == gRootSignatures.end() ||
			rootParameterIndex >= rootSignatureIt->second.parameters.size())
		{
			return;
		}

		const RootParameterLayout& parameter = rootSignatureIt->second.parameters[rootParameterIndex];
		if (parameter.type != D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE)
			return;

		uint32_t inspectedDescriptorCount = 0;
		for (const DescriptorRangeLayout& range : parameter.ranges)
		{
			uint64_t availableDescriptorCount = range.descriptorCount;
			if (range.descriptorCount == UINT_MAX)
				availableDescriptorCount = maximumDescriptors - inspectedDescriptorCount;
			const uint32_t descriptorsToInspect = static_cast<uint32_t>((std::min<uint64_t>)(availableDescriptorCount,
																							 maximumDescriptors - inspectedDescriptorCount));
			for (uint32_t rangeDescriptorIndex = 0; rangeDescriptorIndex < descriptorsToInspect; ++rangeDescriptorIndex)
			{
				const uint32_t tableDescriptorIndex = range.tableOffset + rangeDescriptorIndex;
				const SIZE_T cpuHandle = tableStart.ptr +
										 static_cast<SIZE_T>(tableDescriptorIndex) * descriptorIncrementSize;
				const DescriptorRecord descriptor = ReadDescriptorRecord(cpuHandle);
				if (descriptor)
				{
					RenderPass::ResourceBindingDiagnostic binding = *descriptor;
					binding.pipeline = pipeline;
					binding.bindingType = DescriptorRangeTypeName(range.type);
					binding.rootParameterIndex = rootParameterIndex;
					binding.cpuDescriptorHandle = cpuHandle;
					binding.descriptorHeapType = descriptorHeapType;
					binding.descriptorIndex = firstDescriptorIndex + tableDescriptorIndex;
					binding.shaderRegister = range.baseShaderRegister + rangeDescriptorIndex;
					binding.registerSpace = range.registerSpace;
					outBindings.push_back(std::move(binding));
				}
			}

			inspectedDescriptorCount += descriptorsToInspect;
			if (inspectedDescriptorCount >= maximumDescriptors)
				break;
		}
	}

	bool GetDescriptorTableLayouts(
		ID3D12RootSignature* rootSignature,
		UINT maximumUnboundedDescriptors,
		std::vector<DescriptorTableLayout>& outLayouts)
	{
		outLayouts.clear();
		if (!rootSignature || !maximumUnboundedDescriptors)
			return false;

		std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
		const auto rootSignatureIt = gRootSignatures.find(rootSignature);
		if (rootSignatureIt == gRootSignatures.end())
			return false;

		for (UINT parameterIndex = 0;
			 parameterIndex < rootSignatureIt->second.parameters.size();
			 ++parameterIndex)
		{
			const RootParameterLayout& parameter = rootSignatureIt->second.parameters[parameterIndex];
			if (parameter.type != D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE || parameter.ranges.empty())
				continue;

			DescriptorTableLayout table{};
			table.rootParameterIndex = parameterIndex;
			table.shaderVisibility = parameter.shaderVisibility;
			table.canReuseBinding = parameter.canReuseBinding;
			table.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
			if (parameter.ranges.front().type == D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER)
				table.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER;
			for (const DescriptorRangeLayout& range : parameter.ranges)
			{
				UINT rangeCount = range.descriptorCount;
				if (range.descriptorCount == UINT_MAX)
					rangeCount = maximumUnboundedDescriptors;
				table.containsUnboundedRange = table.containsUnboundedRange || range.descriptorCount == UINT_MAX;
				if (range.tableOffset <= UINT_MAX - rangeCount)
					table.descriptorCount = (std::max)(table.descriptorCount, range.tableOffset + rangeCount);
			}
			if (table.descriptorCount)
				outLayouts.push_back(table);
		}
		return !outLayouts.empty();
	}

	bool FindDescriptorBinding(
		ID3D12RootSignature* rootSignature,
		D3D12_DESCRIPTOR_RANGE_TYPE rangeType,
		UINT shaderRegister,
		UINT registerSpace,
		UINT maximumUnboundedDescriptors,
		D3D12_SHADER_VISIBILITY shaderVisibility,
		DescriptorBindingLocation& outLocation)
	{
		outLocation = {};
		std::vector<DescriptorBindingLocation> locations;
		if (!GetDescriptorBindingCandidates(
				rootSignature,
				rangeType,
				shaderRegister,
				registerSpace,
				maximumUnboundedDescriptors,
				shaderVisibility,
				locations))
		{
			return false;
		}
		outLocation = locations.front();
		return true;
	}

	bool GetDescriptorBindingCandidates(
		ID3D12RootSignature* rootSignature,
		D3D12_DESCRIPTOR_RANGE_TYPE rangeType,
		UINT shaderRegister,
		UINT registerSpace,
		UINT maximumUnboundedDescriptors,
		D3D12_SHADER_VISIBILITY shaderVisibility,
		std::vector<DescriptorBindingLocation>& outLocations)
	{
		outLocations.clear();
		if (!rootSignature || !maximumUnboundedDescriptors)
			return false;

		std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
		const auto rootSignatureIt = gRootSignatures.find(rootSignature);
		if (rootSignatureIt == gRootSignatures.end())
			return false;

		for (UINT parameterIndex = 0;
			 parameterIndex < rootSignatureIt->second.parameters.size();
			 ++parameterIndex)
		{
			const RootParameterLayout& parameter = rootSignatureIt->second.parameters[parameterIndex];
			const bool exactVisibility = parameter.shaderVisibility == shaderVisibility;
			const bool allStagesVisibility = parameter.shaderVisibility == D3D12_SHADER_VISIBILITY_ALL;
			if (parameter.type != D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE ||
				(!exactVisibility && !allStagesVisibility))
				continue;

			UINT tableDescriptorCount = 0;
			bool tableContainsUnboundedRange = false;
			for (const DescriptorRangeLayout& range : parameter.ranges)
			{
				UINT rangeCount = range.descriptorCount;
				if (range.descriptorCount == UINT_MAX)
					rangeCount = maximumUnboundedDescriptors;
				tableContainsUnboundedRange = tableContainsUnboundedRange || range.descriptorCount == UINT_MAX;
				if (range.tableOffset <= UINT_MAX - rangeCount)
					tableDescriptorCount = (std::max)(tableDescriptorCount, range.tableOffset + rangeCount);
			}

			for (const DescriptorRangeLayout& range : parameter.ranges)
			{
				if (range.type != rangeType || range.registerSpace != registerSpace ||
					shaderRegister < range.baseShaderRegister)
				{
					continue;
				}

				const UINT registerOffset = shaderRegister - range.baseShaderRegister;
				UINT availableCount = range.descriptorCount;
				if (range.descriptorCount == UINT_MAX)
					availableCount = maximumUnboundedDescriptors;
				if (registerOffset >= availableCount)
					continue;

				if (range.tableOffset > UINT_MAX - registerOffset)
					continue;

				DescriptorBindingLocation location{};
				location.rootParameterIndex = parameterIndex;
				location.tableOffset = range.tableOffset + registerOffset;
				location.shaderRegister = shaderRegister;
				location.registerSpace = registerSpace;
				location.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
				if (rangeType == D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER)
					location.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER;
				location.shaderVisibility = parameter.shaderVisibility;
				location.descriptorCount = tableDescriptorCount;
				location.tableContainsUnboundedRange = tableContainsUnboundedRange;
				outLocations.push_back(location);
			}
		}

		//Prefer stage-specific tables, but retain ALL-visible alternatives. Different
		//PSO variants can legally activate a different compatible root parameter.
		std::stable_sort(outLocations.begin(), outLocations.end(), [&](const auto& left, const auto& right)
						 {
				const bool leftExact = left.shaderVisibility == shaderVisibility;
				const bool rightExact = right.shaderVisibility == shaderVisibility;
				return leftExact && !rightExact; });
		outLocations.erase(
			std::unique(outLocations.begin(), outLocations.end(), [](const auto& left, const auto& right)
						{ return left.rootParameterIndex == right.rootParameterIndex &&
								 left.tableOffset == right.tableOffset; }),
			outLocations.end());
		return !outLocations.empty();
	}

	bool FindUniqueDescriptorBindingByShaderRegister(
		ID3D12RootSignature* rootSignature,
		D3D12_DESCRIPTOR_RANGE_TYPE rangeType,
		UINT shaderRegister,
		UINT maximumUnboundedDescriptors,
		D3D12_SHADER_VISIBILITY shaderVisibility,
		DescriptorBindingLocation& outLocation)
	{
		outLocation = {};
		if (!rootSignature || !maximumUnboundedDescriptors)
			return false;

		std::shared_lock<std::shared_mutex> lock(gRootSignatureMutex);
		const auto rootSignatureIt = gRootSignatures.find(rootSignature);
		if (rootSignatureIt == gRootSignatures.end())
			return false;

		bool foundMatch = false;
		bool ambiguousMatch = false;
		int bestVisibilityRank = -1;
		for (UINT parameterIndex = 0;
			 parameterIndex < rootSignatureIt->second.parameters.size();
			 ++parameterIndex)
		{
			const RootParameterLayout& parameter = rootSignatureIt->second.parameters[parameterIndex];
			const bool exactVisibility = parameter.shaderVisibility == shaderVisibility;
			const bool allStagesVisibility = parameter.shaderVisibility == D3D12_SHADER_VISIBILITY_ALL;
			if (parameter.type != D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE ||
				(!exactVisibility && !allStagesVisibility))
				continue;
			int visibilityRank = 1;
			if (exactVisibility)
				visibilityRank = 2;
			if (visibilityRank < bestVisibilityRank)
				continue;

			UINT tableDescriptorCount = 0;
			bool tableContainsUnboundedRange = false;
			for (const DescriptorRangeLayout& range : parameter.ranges)
			{
				UINT rangeCount = range.descriptorCount;
				if (range.descriptorCount == UINT_MAX)
					rangeCount = maximumUnboundedDescriptors;
				tableContainsUnboundedRange = tableContainsUnboundedRange || range.descriptorCount == UINT_MAX;
				if (range.tableOffset <= UINT_MAX - rangeCount)
					tableDescriptorCount = (std::max)(tableDescriptorCount, range.tableOffset + rangeCount);
			}

			for (const DescriptorRangeLayout& range : parameter.ranges)
			{
				if (range.type != rangeType || shaderRegister < range.baseShaderRegister)
					continue;

				const UINT registerOffset = shaderRegister - range.baseShaderRegister;
				UINT availableCount = range.descriptorCount;
				if (range.descriptorCount == UINT_MAX)
					availableCount = maximumUnboundedDescriptors;
				if (registerOffset >= availableCount)
					continue;

				//A register repeated in multiple spaces is ambiguous. The caller must
				//require an explicit space instead of risking the wrong game resource.
				if (visibilityRank > bestVisibilityRank)
				{
					foundMatch = false;
					ambiguousMatch = false;
					outLocation = {};
					bestVisibilityRank = visibilityRank;
				}
				if (foundMatch)
				{
					ambiguousMatch = true;
					outLocation = {};
					continue;
				}

				foundMatch = true;
				outLocation.rootParameterIndex = parameterIndex;
				outLocation.tableOffset = range.tableOffset + registerOffset;
				outLocation.shaderRegister = shaderRegister;
				outLocation.registerSpace = range.registerSpace;
				outLocation.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
				if (rangeType == D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER)
					outLocation.heapType = D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER;
				outLocation.shaderVisibility = parameter.shaderVisibility;
				outLocation.descriptorCount = tableDescriptorCount;
				outLocation.tableContainsUnboundedRange = tableContainsUnboundedRange;
			}
		}

		return foundMatch && !ambiguousMatch;
	}
} //namespace RenderPassResourceRegistry

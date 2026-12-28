#pragma once

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <shared_mutex>

#include "RenderPass/RenderPass.h"

namespace RenderPassResourceRegistry
{
	//immutable metadata for one view, shared by every descriptor slot the game copied it into.
	//Records are owned by the registry's metadata collector, not by the slots: copying a descriptor
	//is a plain pointer store. The collector frees a record only after a full incremental scan of
	//every page found no slot holding it and no writer stored it during that scan (useEpoch), and
	//then waits one more scan before deleting it, so short-lived readers never see freed memory.
	struct DescriptorMetadataRecord : RenderPass::ResourceBindingDiagnostic
	{
		explicit DescriptorMetadataRecord(RenderPass::ResourceBindingDiagnostic&& metadata)
			: RenderPass::ResourceBindingDiagnostic(std::move(metadata))
		{
		}

		//last collector epoch in which a writer stored this record into a slot (or created it).
		std::atomic<uint32_t> useEpoch{0};
		//last collector epoch whose scan found this record in a slot; written only by the collector.
		uint32_t markEpoch = 0;
		//intrusive link for the lock-free list of records created since the last sweep.
		DescriptorMetadataRecord* nextCreated = nullptr;
	};

	//non-owning handle to collector-owned metadata. It keeps the shared_ptr-like surface the
	//registry already used (get, *, ->, bool) without any reference counting.
	class DescriptorRecord
	{
	  public:
		DescriptorRecord() = default;
		DescriptorRecord(std::nullptr_t) {}
		explicit DescriptorRecord(const RenderPass::ResourceBindingDiagnostic* metadata) : m_metadata(metadata) {}

		const RenderPass::ResourceBindingDiagnostic* get() const { return m_metadata; }
		const RenderPass::ResourceBindingDiagnostic& operator*() const { return *m_metadata; }
		const RenderPass::ResourceBindingDiagnostic* operator->() const { return m_metadata; }
		explicit operator bool() const { return m_metadata != nullptr; }

		friend bool operator==(const DescriptorRecord& left, const DescriptorRecord& right) { return left.m_metadata == right.m_metadata; }
		friend bool operator!=(const DescriptorRecord& left, const DescriptorRecord& right) { return left.m_metadata != right.m_metadata; }
		friend bool operator==(const DescriptorRecord& left, std::nullptr_t) { return left.m_metadata == nullptr; }
		friend bool operator!=(const DescriptorRecord& left, std::nullptr_t) { return left.m_metadata != nullptr; }

	  private:
		const RenderPass::ResourceBindingDiagnostic* m_metadata = nullptr;
	};

	constexpr size_t descriptorPageSize = 512;

	//values of DescriptorPage::mirrorDescriptorsUnobserved.
	constexpr uint8_t descriptorObserved = 0;
	//the slot may hold a view the hooks never saw: a table containing it cannot be cloned.
	constexpr uint8_t descriptorContentsUnknown = 1;
	//writes were skipped while the injector was disabled and nothing has written the slot since.
	constexpr uint8_t descriptorSkippedWhilePaused = 2;

	//store descriptor metadata in fixed pages so unrelated threads touch separate memory.
	struct DescriptorPage
	{
		//mirror readers and writers synchronize separately from diagnostic metadata updates.
		mutable std::shared_mutex mirrorMutex;
		//late-observed heaps may have metadata without a native mirror write; never substitute those known views with empty descriptors.
		std::array<bool, descriptorPageSize> mirrorDescriptorsWritten{};
		//unknown pre-hook contents stay unsafe even when copied into a freshly captured heap.
		std::array<uint8_t, descriptorPageSize> mirrorDescriptorsUnobserved{};
		//one atomic pointer per slot is the whole metadata state: copies are lock-free stores. Concurrent
		//writes to the same slot are already undefined in D3D12, so per-slot atomicity is sufficient.
		std::array<std::atomic<const RenderPass::ResourceBindingDiagnostic*>, descriptorPageSize> descriptorIdentities{};
		std::atomic<uint32_t> trackedDescriptorCount{0};
	};
} //namespace RenderPassResourceRegistry

#pragma once

#include <array>
#include <memory>
#include <mutex>
#include <shared_mutex>
#include <vector>

#include "RenderPass/Registry/DescriptorCopyBatchSpan.h"
#include "RenderPass/Registry/DescriptorHeapRecord.h"

namespace RenderPassResourceRegistry
{
	//reuse per-thread scratch storage while retaining each source heap only once per API call.
	struct DescriptorCopyBatch
	{
		//borrowed: retired heap records outlive any hook call (see RetireDescriptorHeapRecord).
		std::vector<DescriptorHeapRecord*> sourceHeapOwners;
		std::vector<DescriptorCopyBatchSpan> spans;
		std::vector<DescriptorPage*> sourcePages;
		std::vector<DescriptorPage*> destinationPages;
		//one page bounds the entire gather, so every thread can reuse fixed storage without growing a vector
		std::array<const RenderPass::ResourceBindingDiagnostic*, descriptorPageSize> singlePageSourceIdentities;
		std::vector<std::shared_lock<std::shared_mutex>> sourceLocks;
		std::vector<std::unique_lock<std::shared_mutex>> destinationLocks;
		bool containsTrackedMetadata = false;
		bool usesSinglePageIdentityCopy = false;
		size_t singlePageDestinationOffset = 0;

		void Reset()
		{
			//release locks before their owning heaps, but keep vector capacity for the next copy.
			destinationLocks.clear();

			sourceLocks.clear();

			sourceHeapOwners.clear();

			spans.clear();

			sourcePages.clear();

			destinationPages.clear();

			//the next gather fills every used slot before enabling this path
			containsTrackedMetadata = false;
			usesSinglePageIdentityCopy = false;
			singlePageDestinationOffset = 0;
		}
	};
}

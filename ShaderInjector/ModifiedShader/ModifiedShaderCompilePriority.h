#pragma once

#include <array>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <deque>
#include <string>
#include <utility>

namespace ModifiedShader
{
	//the subset of ShaderInjectorIO::SystemCapabilities that sizes the compile pool (kept here so tests need no IO).
	struct CompileHostResources
	{
		unsigned int logicalProcessors = 0;
		unsigned int physicalCores = 0;
		unsigned int performanceCores = 0;
		uint64_t availablePhysicalMemoryBytes = 0;
	};

	//one worker for urgent work and one for the rest: the game keeps its cores, and big batches take longer.
	constexpr unsigned int defaultCompileWorkers = 2;
	constexpr unsigned int maximumAutomaticCompileWorkers = 8;
	constexpr unsigned int maximumConfiguredCompileWorkers = 32;
	//peak DXC working set for the largest pass sources is a few hundred MB; leave room for the game.
	constexpr uint64_t compileWorkerMemoryBudgetBytes = 768ull * 1024ull * 1024ull;

	//configuredWorkers > 0 is the INI override ([ShaderCompiler] CompileWorkerThreads). fastCompilation is the menu option
	//that sizes the pool from the CPU.
	inline unsigned int GetCompileWorkerCount(const CompileHostResources& host, int configuredWorkers, bool fastCompilation)
	{
		if (configuredWorkers > 0)
			return (std::min)(static_cast<unsigned int>(configuredWorkers), maximumConfiguredCompileWorkers);

		if (host.logicalProcessors != 0 && host.logicalProcessors <= 2)
			return 1;

		unsigned int workers = defaultCompileWorkers;

		if (fastCompilation)
		{
			//size from fast cores: on hybrid CPUs the game's render threads live there, and E-cores absorb its background work.
			unsigned int cores = host.performanceCores;

			if (cores == 0)
				cores = host.physicalCores;

			if (cores == 0)
				cores = host.logicalProcessors / 2;

			//half the cores compile, half stay free for the game; the lowered thread priority covers the overlap.
			workers = (std::clamp)(cores / 2, defaultCompileWorkers, maximumAutomaticCompileWorkers);
		}

		if (host.availablePhysicalMemoryBytes != 0)
		{
			const uint64_t memoryWorkers = std::max<uint64_t>(1, host.availablePhysicalMemoryBytes / compileWorkerMemoryBudgetBytes);
			workers = static_cast<unsigned int>(std::min<uint64_t>(workers, memoryWorkers));
		}

		return workers;
	}

	inline bool CanWorkerStartNormalCompile(bool priorityOnly, bool urgentWorkPending)
	{
		return !priorityOnly && !urgentWorkPending;
	}

	enum class CompileWorkerTask
	{
		None,
		UrgentPipelineCreation,
		UrgentCompile,
		UrgentBackground,
		PipelineCreation,
		NormalCompile,
		NormalBackground
	};

	struct CompileWorkerBacklog
	{
		bool urgentPipelineCreation = false;
		bool urgentCompile = false;
		bool urgentBackground = false;
		bool pipelineCreation = false;
		bool normalCompile = false;
		bool normalBackground = false;
		bool urgentWorkRunning = false;
	};

	//a finished shader has no effect until its PSO exists, so PSO creation goes ahead of the compiles of its own class.
	//every worker may take it: a PSO is short next to a DXC compile, and the general workers can all be inside one.
	inline CompileWorkerTask SelectCompileWorkerTask(bool priorityOnly, const CompileWorkerBacklog& backlog)
	{
		if (backlog.urgentPipelineCreation)
			return CompileWorkerTask::UrgentPipelineCreation;

		if (backlog.urgentCompile)
			return CompileWorkerTask::UrgentCompile;

		if (backlog.urgentBackground)
			return CompileWorkerTask::UrgentBackground;

		if (backlog.pipelineCreation)
			return CompileWorkerTask::PipelineCreation;

		if (!CanWorkerStartNormalCompile(priorityOnly, backlog.urgentWorkRunning))
			return CompileWorkerTask::None;

		if (backlog.normalCompile)
			return CompileWorkerTask::NormalCompile;

		if (backlog.normalBackground)
			return CompileWorkerTask::NormalBackground;

		return CompileWorkerTask::None;
	}

	inline std::string BuildCompileJobIdentity(
		const std::string& ownerID,
		const std::string& defineKey,
		const std::string& sourceFingerprint,
		uint64_t operationID)
	{
		return ownerID + "|" + defineKey + "|" + sourceFingerprint + "|" + std::to_string(operationID);
	}

	struct VariantUseEntry
	{
		std::atomic<uint64_t> shaderHash{0};
		std::atomic<uint64_t> lastUseMilliseconds{0};
	};

	class VariantUseTracker
	{
		static constexpr size_t entryCount = 4096;
		static constexpr size_t probeCount = 8;
		static constexpr uint64_t activeWindowMilliseconds = 10000;
		std::array<VariantUseEntry, entryCount> entries;

		static uint64_t CurrentTimeMilliseconds()
		{
			return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
				std::chrono::steady_clock::now().time_since_epoch()).count());
		}

		static void StoreLatestTime(VariantUseEntry& entry, uint64_t nowMilliseconds)
		{
			uint64_t latestUse = entry.lastUseMilliseconds.load(std::memory_order_relaxed);
			while (latestUse < nowMilliseconds && !entry.lastUseMilliseconds.compare_exchange_weak(
				latestUse, nowMilliseconds, std::memory_order_relaxed))
			{
			}
		}

	  public:
		void Record(uint64_t shaderHash)
		{
			RecordAt(shaderHash, CurrentTimeMilliseconds());
		}

		uint64_t GetStamp(uint64_t shaderHash) const
		{
			return GetStampAt(shaderHash, CurrentTimeMilliseconds());
		}

		void RecordAt(uint64_t shaderHash, uint64_t nowMilliseconds)
		{
			if (shaderHash == 0)
				return;

			const size_t firstSlot = static_cast<size_t>(shaderHash % entryCount);
			size_t oldestSlot = firstSlot;
			uint64_t oldestStamp = UINT64_MAX;

			for (size_t probeIndex = 0; probeIndex < probeCount; ++probeIndex)
			{
				VariantUseEntry& entry = entries[(firstSlot + probeIndex) % entryCount];
				const uint64_t existingHash = entry.shaderHash.load(std::memory_order_relaxed);

				if (existingHash == shaderHash)
				{
					StoreLatestTime(entry, nowMilliseconds);
					return;
				}

				if (existingHash == 0)
				{
					uint64_t emptyHash = 0;
					if (entry.shaderHash.compare_exchange_strong(emptyHash, shaderHash, std::memory_order_relaxed))
					{
						entry.lastUseMilliseconds.store(nowMilliseconds, std::memory_order_relaxed);
						return;
					}

					if (emptyHash == shaderHash)
					{
						StoreLatestTime(entry, nowMilliseconds);
						return;
					}
				}

				const uint64_t lastUseMilliseconds = entry.lastUseMilliseconds.load(std::memory_order_relaxed);
				if (lastUseMilliseconds < oldestStamp)
				{
					oldestStamp = lastUseMilliseconds;
					oldestSlot = (firstSlot + probeIndex) % entryCount;
				}
			}

			VariantUseEntry& replacementEntry = entries[oldestSlot];
			const uint64_t previousHash = replacementEntry.shaderHash.load(std::memory_order_relaxed);
			if (previousHash != 0 && nowMilliseconds >= replacementEntry.lastUseMilliseconds.load(std::memory_order_relaxed) &&
				nowMilliseconds - replacementEntry.lastUseMilliseconds.load(std::memory_order_relaxed) < activeWindowMilliseconds)
				return;

			replacementEntry.shaderHash.store(shaderHash, std::memory_order_relaxed);
			replacementEntry.lastUseMilliseconds.store(nowMilliseconds, std::memory_order_relaxed);
		}

		uint64_t GetStampAt(uint64_t shaderHash, uint64_t nowMilliseconds) const
		{
			if (shaderHash == 0)
				return 0;

			const size_t firstSlot = static_cast<size_t>(shaderHash % entryCount);
			for (size_t probeIndex = 0; probeIndex < probeCount; ++probeIndex)
			{
				const VariantUseEntry& entry = entries[(firstSlot + probeIndex) % entryCount];
				const uint64_t existingHash = entry.shaderHash.load(std::memory_order_relaxed);

				if (existingHash == shaderHash)
				{
					const uint64_t lastUseMilliseconds = entry.lastUseMilliseconds.load(std::memory_order_relaxed);
					if (nowMilliseconds < lastUseMilliseconds || nowMilliseconds - lastUseMilliseconds > activeWindowMilliseconds)
						return 0;

					return lastUseMilliseconds;
				}

				if (existingHash == 0)
					return 0;
			}

			return 0;
		}
	};

	template <typename CompileJob>
	void InsertCompileJobByPriority(std::deque<CompileJob>& compileQueue, CompileJob compileJob)
	{
		if (!compileJob.urgent)
		{
			compileQueue.push_back(std::move(compileJob));
			return;
		}

		const auto firstNormalJob = std::find_if(compileQueue.begin(), compileQueue.end(), [](const CompileJob& queuedJob)
		{
			return !queuedJob.urgent;
		});
		compileQueue.insert(firstNormalJob, std::move(compileJob));
	}
} //namespace ModifiedShader

#include "Performance/VideoMemoryMonitor.h"

#include <mutex>

#include <Windows.h>
#include <Psapi.h>
#include <dxgi1_4.h>
#include <wrl/client.h>

#include "IO/ShaderInjectorIO.h"
#include "RenderPass/RenderPassMipChain.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "ShaderResource/Runtime/ShaderResourceRuntime.h"
#include "StringHelper.h"

namespace VideoMemoryMonitor
{
	namespace
	{
		using Microsoft::WRL::ComPtr;

		constexpr ULONGLONG updateIntervalMilliseconds = 500;
		//while over budget, repeat the warning at this interval so the log shows how long it lasted.
		constexpr ULONGLONG overBudgetLogIntervalMilliseconds = 15000;

		std::mutex gSnapshotMutex;
		Snapshot gSnapshot;

		//Present thread only.
		ComPtr<IDXGIAdapter3> gAdapter;
		LUID gAdapterLuid{};
		bool gAdapterLookupFailed = false;
		ULONGLONG gLastUpdateTick = 0;
		ULONGLONG gLastOverBudgetLogTick = 0;
		bool gWasOverBudget = false;

		constexpr ULONGLONG systemMemoryUpdateIntervalMilliseconds = 5000;
		constexpr ULONGLONG systemMemoryLogIntervalMilliseconds = 60000;
		//commit above this share of the limit means Windows is about to grow the pagefile (or fail allocations).
		constexpr double highCommitFraction = 0.9;
		ULONGLONG gLastSystemMemoryUpdateTick = 0;
		ULONGLONG gLastSystemMemoryLogTick = 0;
		uint64_t gLastLoggedProcessPrivateBytes = 0;
		uint64_t gLastSystemCommitLimitBytes = 0;
		bool gSystemMemorySampled = false;
		double gProcessPrivateGrowthMBPerMinute = 0.0;
		uint64_t gProcessPrivateBytes = 0;
		uint64_t gSystemCommitBytes = 0;
		uint64_t gSystemCommitLimitBytes = 0;
		uint64_t gAvailablePhysicalBytes = 0;

		double ToMegabytes(uint64_t bytes)
		{
			return static_cast<double>(bytes) / (1024.0 * 1024.0);
		}

		bool EnsureAdapter(ID3D12Device* device)
		{
			const LUID luid = device->GetAdapterLuid();
			if (gAdapter && luid.LowPart == gAdapterLuid.LowPart && luid.HighPart == gAdapterLuid.HighPart)
				return true;
			if (gAdapterLookupFailed && luid.LowPart == gAdapterLuid.LowPart && luid.HighPart == gAdapterLuid.HighPart)
				return false;

			gAdapter.Reset();
			gAdapterLuid = luid;
			ComPtr<IDXGIFactory4> factory;
			if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory))) ||
				FAILED(factory->EnumAdapterByLuid(luid, IID_PPV_ARGS(&gAdapter))))
			{
				gAdapter.Reset();
				gAdapterLookupFailed = true;
				ShaderInjectorIO::WriteToLogFileWarning("VideoMemoryMonitor->EnsureAdapter: could not open the DXGI adapter; VRAM budget tracking is off");
				return false;
			}
			gAdapterLookupFailed = false;
			return true;
		}

		void LogBudget(const char* state, const Snapshot& snapshot)
		{
			const std::string line = StringHelper::Format(
				"VideoMemoryMonitor->Budget: %s localUsageMB=%.0f localBudgetMB=%.0f overBudgetMB=%.0f nonLocalUsageMB=%.0f "
				"injectorMB=%.0f (texturePool=%.0f mipChains=%.0f mipChainSlots=%.0f mipChainsRetired=%.0f ddsTextures=%.0f)",
				state,
				ToMegabytes(snapshot.localUsageBytes),
				ToMegabytes(snapshot.localBudgetBytes),
				snapshot.localUsageBytes > snapshot.localBudgetBytes ? ToMegabytes(snapshot.localUsageBytes - snapshot.localBudgetBytes) : 0.0,
				ToMegabytes(snapshot.nonLocalUsageBytes),
				ToMegabytes(snapshot.injectorBytes),
				ToMegabytes(snapshot.texturePoolBytes),
				ToMegabytes(snapshot.mipChainBytes),
				ToMegabytes(snapshot.mipChainSlotBytes),
				ToMegabytes(snapshot.mipChainRetiredBytes),
				ToMegabytes(snapshot.shaderResourceTextureBytes));
			if (snapshot.overBudget)
				ShaderInjectorIO::WriteToLogFileWarning(line);
			else
				ShaderInjectorIO::WriteToLogFile(line);
		}

		//Present thread, every few seconds. Logs one line a minute so a long session's log shows which process
		//grows and when the pagefile expanded (the commit limit rises), and warns while commit is near the limit.
		void UpdateSystemMemory(ULONGLONG now)
		{
			if (gSystemMemorySampled && now - gLastSystemMemoryUpdateTick < systemMemoryUpdateIntervalMilliseconds)
				return;
			gLastSystemMemoryUpdateTick = now;

			PERFORMANCE_INFORMATION performance{};
			performance.cb = sizeof(performance);
			PROCESS_MEMORY_COUNTERS_EX processMemory{};
			processMemory.cb = sizeof(processMemory);

			if (!GetPerformanceInfo(&performance, sizeof(performance)) ||
				!GetProcessMemoryInfo(GetCurrentProcess(), reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&processMemory), sizeof(processMemory)))
				return;

			const uint64_t pageSize = performance.PageSize;
			gProcessPrivateBytes = processMemory.PrivateUsage;
			gSystemCommitBytes = static_cast<uint64_t>(performance.CommitTotal) * pageSize;
			gSystemCommitLimitBytes = static_cast<uint64_t>(performance.CommitLimit) * pageSize;
			gAvailablePhysicalBytes = static_cast<uint64_t>(performance.PhysicalAvailable) * pageSize;

			if (!gSystemMemorySampled)
			{
				gSystemMemorySampled = true;
				gLastSystemMemoryLogTick = now;
				gLastLoggedProcessPrivateBytes = gProcessPrivateBytes;
				gLastSystemCommitLimitBytes = gSystemCommitLimitBytes;
			}

			const bool commitHigh = gSystemCommitLimitBytes && static_cast<double>(gSystemCommitBytes) > highCommitFraction * static_cast<double>(gSystemCommitLimitBytes);
			const bool commitLimitGrew = gSystemCommitLimitBytes > gLastSystemCommitLimitBytes + 64ull * 1024 * 1024;

			if (now - gLastSystemMemoryLogTick < systemMemoryLogIntervalMilliseconds && !commitLimitGrew)
				return;

			const double minutes = static_cast<double>(now - gLastSystemMemoryLogTick) / 60000.0;
			if (minutes > 0.0)
				gProcessPrivateGrowthMBPerMinute = (ToMegabytes(gProcessPrivateBytes) - ToMegabytes(gLastLoggedProcessPrivateBytes)) / minutes;

			const std::string line = StringHelper::Format(
				"SystemMemory->Usage: %sprocessPrivateMB=%.0f growthMBPerMinute=%.1f systemCommitMB=%.0f commitLimitMB=%.0f "
				"commitPercent=%.0f availablePhysicalMB=%.0f",
				commitLimitGrew ? "commit limit grew (Windows expanded the pagefile on disk) " : (commitHigh ? "commit near the limit (the pagefile will grow on disk) " : ""),
				ToMegabytes(gProcessPrivateBytes),
				gProcessPrivateGrowthMBPerMinute,
				ToMegabytes(gSystemCommitBytes),
				ToMegabytes(gSystemCommitLimitBytes),
				gSystemCommitLimitBytes ? 100.0 * static_cast<double>(gSystemCommitBytes) / static_cast<double>(gSystemCommitLimitBytes) : 0.0,
				ToMegabytes(gAvailablePhysicalBytes));

			if (commitHigh || commitLimitGrew)
				ShaderInjectorIO::WriteToLogFileWarning(line);
			else
				ShaderInjectorIO::WriteToLogFile(line);

			gLastSystemMemoryLogTick = now;
			gLastLoggedProcessPrivateBytes = gProcessPrivateBytes;
			gLastSystemCommitLimitBytes = gSystemCommitLimitBytes;
		}
	} //namespace

	void Update(ID3D12Device* device)
	{
		if (!device)
			return;

		const ULONGLONG now = GetTickCount64();
		if (gLastUpdateTick && now - gLastUpdateTick < updateIntervalMilliseconds)
			return;
		gLastUpdateTick = now;

		UpdateSystemMemory(now);

		Snapshot snapshot{};
		snapshot.systemMemoryAvailable = gSystemMemorySampled;
		snapshot.processPrivateBytes = gProcessPrivateBytes;
		snapshot.systemCommitBytes = gSystemCommitBytes;
		snapshot.systemCommitLimitBytes = gSystemCommitLimitBytes;
		snapshot.availablePhysicalBytes = gAvailablePhysicalBytes;
		snapshot.processPrivateGrowthMBPerMinute = gProcessPrivateGrowthMBPerMinute;
		snapshot.texturePoolBytes = RenderPassTexturePool::GetLiveTextureBytes();
		const RenderPassMipChain::MipChainMemoryStatistics mips = RenderPassMipChain::GetMemoryStatistics();
		snapshot.mipChainBytes = mips.sharedBytes;
		snapshot.mipChainSlotBytes = mips.slotBytes;
		snapshot.mipChainRetiredBytes = mips.retiredBytes;
		snapshot.shaderResourceTextureBytes = ShaderResourceRuntime::GetTextureVideoMemoryBytes();
		snapshot.injectorBytes = snapshot.texturePoolBytes + snapshot.mipChainBytes + snapshot.mipChainSlotBytes +
								 snapshot.mipChainRetiredBytes + snapshot.shaderResourceTextureBytes;

		if (EnsureAdapter(device))
		{
			DXGI_QUERY_VIDEO_MEMORY_INFO local{};
			DXGI_QUERY_VIDEO_MEMORY_INFO nonLocal{};
			if (SUCCEEDED(gAdapter->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &local)) &&
				SUCCEEDED(gAdapter->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL, &nonLocal)))
			{
				snapshot.available = true;
				snapshot.localBudgetBytes = local.Budget;
				snapshot.localUsageBytes = local.CurrentUsage;
				snapshot.nonLocalBudgetBytes = nonLocal.Budget;
				snapshot.nonLocalUsageBytes = nonLocal.CurrentUsage;
				snapshot.overBudget = local.Budget && local.CurrentUsage > local.Budget;
			}
		}

		{
			std::lock_guard<std::mutex> lock(gSnapshotMutex);
			gSnapshot = snapshot;
		}

		if (!snapshot.available)
			return;

		if (snapshot.overBudget)
		{
			if (!gWasOverBudget || now - gLastOverBudgetLogTick >= overBudgetLogIntervalMilliseconds)
			{
				LogBudget(gWasOverBudget ? "still over budget" : "over budget (VRAM is being paged to system memory; expect very low FPS)", snapshot);
				gLastOverBudgetLogTick = now;
			}
		}
		else if (gWasOverBudget)
		{
			LogBudget("back within budget", snapshot);
		}
		gWasOverBudget = snapshot.overBudget;
	}

	Snapshot GetSnapshot()
	{
		std::lock_guard<std::mutex> lock(gSnapshotMutex);
		return gSnapshot;
	}
} //namespace VideoMemoryMonitor

#include "RenderPass/DatabaseRenderPasses.h"

#include <algorithm>
#include <chrono>
#include <unordered_set>
#include <utility>
#include <vector>

#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/RenderPassConfigurationProperties.h"
#include "RenderPass/RenderPassGraph.h"
#include "RenderPass/RenderPassRuntime.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "IO/ShaderInjectorIO.h"
#include "ShaderConfiguration/ConfigurationProgressTask.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "StringHelper.h"

namespace DatabaseRenderPasses
{
	namespace
	{
		bool gRuntimeShaderPublicationPending = false;
		bool gRuntimeShaderPublicationUrgent = false;
		std::chrono::steady_clock::time_point gRuntimeShaderPublicationRequestedAt;
		std::vector<std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask>> gRuntimeShaderPublicationTasks;
		std::unordered_set<std::string> gRuntimeDisabledRenderPassIds;

		using Clock = std::chrono::steady_clock;

		//a publish runs on the game's Present thread. shaders finishing during a batch share publishes, and a slow one is
		//followed by a longer pause, so publishing takes about 5 % of the time at most on any computer.
		constexpr Clock::duration minimumBatchPublicationGap = std::chrono::milliseconds(100);
		constexpr Clock::duration maximumBatchPublicationGap = std::chrono::seconds(2);
		constexpr int batchPublicationGapFactor = 20;
		//a publish this long is visible as a stutter, so its parts go to the log.
		constexpr double slowPublicationMilliseconds = 10.0;

		Clock::time_point gNextBatchPublicationTime;
		int gBatchPublicationCount = 0;
		double gBatchPublicationTotalMilliseconds = 0.0;
		double gBatchPublicationLongestMilliseconds = 0.0;

		double ElapsedMilliseconds(Clock::time_point begin, Clock::time_point end)
		{
			return std::chrono::duration<double, std::milli>(end - begin).count();
		}

		void RecordBatchPublication(Clock::time_point begin, Clock::time_point end, bool workDrained)
		{
			gNextBatchPublicationTime = end + (std::clamp)((end - begin) * batchPublicationGapFactor, minimumBatchPublicationGap, maximumBatchPublicationGap);

			const double milliseconds = ElapsedMilliseconds(begin, end);
			++gBatchPublicationCount;
			gBatchPublicationTotalMilliseconds += milliseconds;
			gBatchPublicationLongestMilliseconds = (std::max)(gBatchPublicationLongestMilliseconds, milliseconds);

			if (!workDrained)
				return;

			ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
				"DatabaseRenderPasses->PublishRuntimeConfiguration: compile batch published %d time(s) totalMs=%.1f longestMs=%.1f",
				gBatchPublicationCount, gBatchPublicationTotalMilliseconds, gBatchPublicationLongestMilliseconds));
			gBatchPublicationCount = 0;
			gBatchPublicationTotalMilliseconds = 0.0;
			gBatchPublicationLongestMilliseconds = 0.0;
		}
		std::unordered_set<std::string> gUnreadRenderPassIds;

		void UpdateUnreadRenderPasses(std::vector<RenderPass::RenderPassDisk>& effectivePasses)
		{
			const std::vector<std::string> unreadIds = RenderPassGraph::DisableUnreadPasses(effectivePasses);
			std::unordered_set<std::string> unreadIdSet(unreadIds.begin(), unreadIds.end());

			//publication repeats while shaders compile, so only a change is worth a log line.
			if (unreadIdSet == gUnreadRenderPassIds)
				return;

			std::string names;
			for (const RenderPass::RenderPassDisk& renderPass : effectivePasses)
			{
				if (!unreadIdSet.count(renderPass.id))
					continue;
				if (!names.empty())
					names += ", ";
				names += renderPass.name;
			}
			if (names.empty())
				names = "none";

			gUnreadRenderPassIds = std::move(unreadIdSet);
			ShaderInjectorIO::WriteToLogFileStatus("DatabaseRenderPasses->PublishRuntimeConfiguration: passes stopped because nothing reads them: " + names);
		}

		bool TryPublishRuntimeConfiguration(bool invalidateHistory)
		{
			const Clock::time_point begin = Clock::now();
			std::vector<RenderPass::RenderPassDisk> effectivePasses = gRenderPasses;
			const Clock::time_point copied = Clock::now();
			std::string error;

			if (!RenderPass::ApplyConfigurationPropertiesInPlace(DatabaseShaderConfigurations::GetAppliedRenderPassDocument(), effectivePasses, error))
			{
				ShaderInjectorIO::WriteToLogFileError("DatabaseRenderPasses->PublishRuntimeConfiguration: " + error);
				return false;
			}

			//applied after the configuration so an experiment override wins over a configuration-driven enable.
			if (!gRuntimeDisabledRenderPassIds.empty())
			{
				for (RenderPass::RenderPassDisk& renderPass : effectivePasses)
				{
					if (gRuntimeDisabledRenderPassIds.count(renderPass.id))
						renderPass.enabled = false;
				}
			}

			//last, so a consumer switched off by either source above no longer keeps the shared passes running.
			UpdateUnreadRenderPasses(effectivePasses);
			const Clock::time_point configured = Clock::now();

			RenderPassRuntime::PublishRenderPassConfigurations(std::move(effectivePasses));

			if (invalidateHistory)
				RenderPassTexturePool::InvalidateHistory();

			const Clock::time_point end = Clock::now();
			if (ElapsedMilliseconds(begin, end) >= slowPublicationMilliseconds)
			{
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
					"DatabaseRenderPasses->PublishRuntimeConfiguration: slow publish totalMs=%.1f copyMs=%.1f configurationMs=%.1f runtimeMs=%.1f",
					ElapsedMilliseconds(begin, end), ElapsedMilliseconds(begin, copied), ElapsedMilliseconds(copied, configured), ElapsedMilliseconds(configured, end)));
			}

			return true;
		}
	}

	void PublishRuntimeConfiguration(bool invalidateHistory)
	{
		TryPublishRuntimeConfiguration(invalidateHistory);
	}

	void SetRuntimeRenderPassDisabled(const std::string& renderPassId, bool disabled)
	{
		if (disabled)
			gRuntimeDisabledRenderPassIds.insert(renderPassId);
		else
			gRuntimeDisabledRenderPassIds.erase(renderPassId);
	}

	bool IsRuntimeRenderPassDisabled(const std::string& renderPassId)
	{
		return gRuntimeDisabledRenderPassIds.count(renderPassId) != 0;
	}

	bool IsRenderPassUnread(const std::string& renderPassId)
	{
		return gUnreadRenderPassIds.count(renderPassId) != 0;
	}

	void RequestRuntimeShaderPublication(bool urgent, std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask> progressTask)
	{
		if (!gRuntimeShaderPublicationPending)
		{
			//start the cap at the first inactive change so a steady stream cannot keep moving it.
			gRuntimeShaderPublicationRequestedAt = std::chrono::steady_clock::now();
		}

		gRuntimeShaderPublicationPending = true;
		gRuntimeShaderPublicationUrgent = gRuntimeShaderPublicationUrgent || urgent;

		if (progressTask)
		{
			//the active shader is not ready until its runtime snapshot can see the committed blobs.
			gRuntimeShaderPublicationTasks.push_back(std::move(progressTask));
		}
	}

	void FlushPendingRuntimeShaderPublication()
	{
		if (!gRuntimeShaderPublicationPending)
			return;

		const DatabaseModifiedShaders::CompileProgress modifiedShaderProgress = DatabaseModifiedShaders::GetCompileProgress();
		const RenderPassCompileProgress renderPassProgress = GetRenderPassCompileProgress();
		const bool modifiedShaderWorkPending = modifiedShaderProgress.queued > 0 || modifiedShaderProgress.running > 0 ||
			modifiedShaderProgress.completed < modifiedShaderProgress.total;
		const bool renderPassWorkPending = renderPassProgress.queued > 0 || renderPassProgress.running > 0 ||
			renderPassProgress.completed < renderPassProgress.total;
		const bool workDrained = !modifiedShaderWorkPending && !renderPassWorkPending;
		const Clock::time_point now = Clock::now();
		//coalesce inactive snapshots briefly; shaders that are on screen only wait for the gap after the last publish.
		const bool publicationDelayExpired = gRuntimeShaderPublicationUrgent ||
			now - gRuntimeShaderPublicationRequestedAt >= std::chrono::milliseconds(200);

		if (!workDrained && (!publicationDelayExpired || now < gNextBatchPublicationTime))
			return;

		gRuntimeShaderPublicationPending = false;
		gRuntimeShaderPublicationUrgent = false;
		const bool published = TryPublishRuntimeConfiguration(false);
		RecordBatchPublication(now, Clock::now(), workDrained);

		//release every held compile token only after this snapshot build has either succeeded or failed.
		for (const std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask>& progressTask : gRuntimeShaderPublicationTasks)
		{
			if (!progressTask)
				continue;

			if (published)
				progressTask->MarkSucceeded();
			else
				progressTask->MarkFailed();
		}

		gRuntimeShaderPublicationTasks.clear();
	}
} //namespace DatabaseRenderPasses

#include <chrono>
#include <iostream>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "IO/ShaderInjectorIO.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassConfigurationProperties.h"
#include "RenderPass/RenderPassGraph.h"
#include "RenderPass/RenderPassRuntime.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "RenderPass/RenderPassTexturePool.h"
#include "ShaderConfiguration/ConfigurationProgress.h"
#include "ShaderConfiguration/ConfigurationProgressTask.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"

namespace
{
	DatabaseModifiedShaders::CompileProgress gModifiedShaderProgress;
	DatabaseRenderPasses::RenderPassCompileProgress gRenderPassProgress;
	int gPublicationCount = 0;
	int gFailureCount = 0;
	int gStatusLogCount = 0;
	std::vector<RenderPass::RenderPassDisk> gPublishedPasses;
	bool gConfigurationApplySucceeds = true;
	std::chrono::milliseconds gPublicationDuration{0};

	void Expect(bool condition, const std::string& label)
	{
		if (condition)
			return;

		std::cerr << "failed: " << label << '\n';
		++gFailureCount;
	}

	void Reset()
	{
		DatabaseRenderPasses::gRenderPasses.clear();
		gModifiedShaderProgress = {};
		gRenderPassProgress = {};
		gPublicationCount = 0;
		gConfigurationApplySucceeds = true;
		gPublicationDuration = std::chrono::milliseconds(0);
		//let the pause after the previous test's publish run out.
		std::this_thread::sleep_for(std::chrono::milliseconds(110));
	}

	std::shared_ptr<ShaderConfiguration::ConfigurationProgress> MakeProgress(
		std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask>& firstTask,
		std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask>& secondTask)
	{
		auto progress = std::make_shared<ShaderConfiguration::ConfigurationProgress>();
		progress->BeginCompiling();
		firstTask = progress->BeginTask(true);
		secondTask = progress->BeginTask(true);
		progress->FinishDispatch();
		return progress;
	}

	void TestInactiveRequestsCoalesceAndHoldTasksUntilFlush()
	{
		Reset();
		std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask> firstTask;
		std::shared_ptr<ShaderConfiguration::ConfigurationProgressTask> secondTask;
		auto progress = MakeProgress(firstTask, secondTask);
		DatabaseRenderPasses::RequestRuntimeShaderPublication(false, firstTask);
		DatabaseRenderPasses::RequestRuntimeShaderPublication(false, secondTask);
		firstTask.reset();
		secondTask.reset();

		Expect(progress->GetSnapshot().priorityCompleted == 0, "inactive publication keeps priority task tokens pending");
		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 1, "drained inactive requests coalesce into one runtime publication");
		Expect(progress->GetSnapshot().priorityCompleted == 2, "publication releases all retained progress tokens");
	}

	void TestInactivePublicationWaitsBrieflyWhileWorkContinues()
	{
		Reset();
		gModifiedShaderProgress.queued = 1;
		auto progress = std::make_shared<ShaderConfiguration::ConfigurationProgress>();
		progress->BeginCompiling();
		auto firstTask = progress->BeginTask(true);
		progress->FinishDispatch();
		DatabaseRenderPasses::RequestRuntimeShaderPublication(false, firstTask);
		firstTask.reset();

		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 0, "inactive publication waits while compile work remains");
		Expect(progress->GetSnapshot().priorityCompleted == 0, "waiting publication does not report priority work complete");

		std::this_thread::sleep_for(std::chrono::milliseconds(220));
		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 1, "inactive publication flushes after the bounded delay");
		Expect(progress->GetSnapshot().priorityCompleted == 1, "delayed publication releases its retained task");
	}

	void TestUrgentPublicationBypassesDelay()
	{
		Reset();
		gModifiedShaderProgress.queued = 1;
		auto progress = std::make_shared<ShaderConfiguration::ConfigurationProgress>();
		progress->BeginCompiling();
		auto firstTask = progress->BeginTask(true);
		progress->FinishDispatch();
		DatabaseRenderPasses::RequestRuntimeShaderPublication(true, firstTask);
		firstTask.reset();

		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 1, "urgent publication bypasses pending inactive compile work");
		Expect(progress->GetSnapshot().priorityCompleted == 1, "urgent publication releases its retained task");
	}

	void TestSlowPublicationsDoNotFollowEachOther()
	{
		Reset();
		//the freeze behind this rule: every finished shader published for over a second, and the next one was ready by then.
		gPublicationDuration = std::chrono::milliseconds(20);
		gRenderPassProgress.queued = 1;
		//the pause is 20 times the publish, so at least 400 ms here. it is longer when the 20 ms sleep runs late.
		const auto earliestPauseEnd = std::chrono::steady_clock::now() + std::chrono::milliseconds(400);
		DatabaseRenderPasses::RequestRuntimeShaderPublication(true);
		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 1, "the first urgent shader of a batch publishes at once");

		auto progress = std::make_shared<ShaderConfiguration::ConfigurationProgress>();
		progress->BeginCompiling();
		auto heldTask = progress->BeginTask(true);
		progress->FinishDispatch();
		DatabaseRenderPasses::RequestRuntimeShaderPublication(true, heldTask);
		heldTask.reset();

		for (int frame = 0; frame < 10; ++frame)
		{
			DatabaseRenderPasses::RequestRuntimeShaderPublication(true);
			DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
			//a busy computer can hold this thread past the pause, and then a publish is correct.
			if (std::chrono::steady_clock::now() >= earliestPauseEnd)
				break;

			Expect(gPublicationCount == 1, "urgent shaders that finish right after a slow publish wait for the next one");
			Expect(progress->GetSnapshot().priorityCompleted == 0, "a waiting urgent publication keeps its task pending");
			std::this_thread::sleep_for(std::chrono::milliseconds(10));
		}

		//the pause is never longer than 2 seconds.
		const auto publicationDeadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
		while (gPublicationCount < 2 && std::chrono::steady_clock::now() < publicationDeadline)
		{
			std::this_thread::sleep_for(std::chrono::milliseconds(10));
			DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		}
		Expect(gPublicationCount == 2, "the waiting shaders share one publish after the pause");
		Expect(progress->GetSnapshot().priorityCompleted == 1, "the shared publish releases the waiting task");

		gRenderPassProgress = {};
		DatabaseRenderPasses::RequestRuntimeShaderPublication(true);
		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();
		Expect(gPublicationCount == 3, "the last shader of a batch publishes without waiting");
	}

	void TestFailedRuntimePublicationFailsHeldTask()
	{
		Reset();
		gConfigurationApplySucceeds = false;
		auto progress = std::make_shared<ShaderConfiguration::ConfigurationProgress>();
		progress->BeginCompiling();
		auto task = progress->BeginTask(true);
		progress->FinishDispatch();
		DatabaseRenderPasses::RequestRuntimeShaderPublication(true, task);
		task.reset();
		DatabaseRenderPasses::FlushPendingRuntimeShaderPublication();

		const auto snapshot = progress->GetSnapshot();
		Expect(gPublicationCount == 0, "failed configuration validation does not publish a runtime snapshot");
		Expect(snapshot.priorityCompleted == 1 && snapshot.priorityFailed == 1, "failed runtime publication fails the held priority task");
	}

	void TestUnreadPassesStopAndResume()
	{
		Reset();
		RenderPass::RenderPassDisk shared;
		shared.id = "Shared";
		shared.name = shared.id;
		shared.runOnlyWhenRead = true;
		RenderPass::RenderPassDisk consumer;
		consumer.id = "Consumer";
		DatabaseRenderPasses::gRenderPasses = {shared, consumer};

		DatabaseRenderPasses::PublishRuntimeConfiguration();
		Expect(gPublishedPasses[0].enabled && !DatabaseRenderPasses::IsRenderPassUnread("Shared"), "a shared pass runs while its reader is enabled");

		gStatusLogCount = 0;
		DatabaseRenderPasses::SetRuntimeRenderPassDisabled("Consumer", true);
		DatabaseRenderPasses::PublishRuntimeConfiguration();
		DatabaseRenderPasses::PublishRuntimeConfiguration();
		Expect(!gPublishedPasses[0].enabled && DatabaseRenderPasses::IsRenderPassUnread("Shared"), "a runtime-disabled reader stops the shared pass");
		Expect(DatabaseRenderPasses::gRenderPasses[0].enabled, "stopping a shared pass does not change the saved pass");
		Expect(gStatusLogCount == 1, "repeated publication logs the stopped passes once");

		DatabaseRenderPasses::SetRuntimeRenderPassDisabled("Consumer", false);
		DatabaseRenderPasses::PublishRuntimeConfiguration();
		Expect(gPublishedPasses[0].enabled && !DatabaseRenderPasses::IsRenderPassUnread("Shared"), "the shared pass resumes with its reader");
	}
}

namespace DatabaseModifiedShaders
{
	CompileProgress GetCompileProgress()
	{
		return gModifiedShaderProgress;
	}
}

namespace DatabaseRenderPasses
{
	std::vector<RenderPass::RenderPassDisk> gRenderPasses;

	RenderPassCompileProgress GetRenderPassCompileProgress()
	{
		return gRenderPassProgress;
	}
}

namespace DatabaseShaderConfigurations
{
	ShaderConfiguration::DocumentDisk GetAppliedRenderPassDocument()
	{
		return {};
	}
}

namespace RenderPass
{
	bool ApplyConfigurationPropertiesInPlace(const ShaderConfiguration::DocumentDisk&, std::vector<RenderPassDisk>&, std::string&)
	{
		return gConfigurationApplySucceeds;
	}
}

namespace RenderPassRuntime
{
	void PublishRenderPassConfigurations(std::vector<RenderPass::RenderPassDisk> renderPasses)
	{
		++gPublicationCount;
		gPublishedPasses = std::move(renderPasses);
		std::this_thread::sleep_for(gPublicationDuration);
	}
}

namespace RenderPassGraph
{
	//the real rule is covered by RenderPassGraphTests; here every other enabled pass counts as a reader.
	std::vector<std::string> DisableUnreadPasses(std::vector<RenderPass::RenderPassDisk>& renderPasses)
	{
		std::vector<std::string> unreadPassIds;
		for (const RenderPass::RenderPassDisk& renderPass : renderPasses)
		{
			if (renderPass.enabled && !renderPass.runOnlyWhenRead)
				return unreadPassIds;
		}

		for (RenderPass::RenderPassDisk& renderPass : renderPasses)
		{
			if (!renderPass.enabled)
				continue;

			renderPass.enabled = false;
			unreadPassIds.push_back(renderPass.id);
		}

		return unreadPassIds;
	}
}

namespace RenderPassTexturePool
{
	void InvalidateHistory() {}
}

namespace ShaderInjectorIO
{
	void WriteToLogFile(const std::string&) {}
	void WriteToLogFileError(const std::string&) {}
	void WriteToLogFileStatus(const std::string&) { ++gStatusLogCount; }
}

int main()
{
	TestInactiveRequestsCoalesceAndHoldTasksUntilFlush();
	TestInactivePublicationWaitsBrieflyWhileWorkContinues();
	TestUrgentPublicationBypassesDelay();
	TestSlowPublicationsDoNotFollowEachOther();
	TestFailedRuntimePublicationFailsHeldTask();
	TestUnreadPassesStopAndResume();

	if (gFailureCount != 0)
		return 1;

	std::cout << "Render pass publication tests passed.\n";
	return 0;
}

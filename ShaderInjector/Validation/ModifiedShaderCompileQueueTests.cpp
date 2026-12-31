#include <deque>
#include <iostream>
#include <stdexcept>
#include <string>

#include "ModifiedShader/ModifiedShaderCompilePriority.h"

namespace
{
	void Check(bool condition, const char* message)
	{
		if (!condition)
			throw std::runtime_error(message);
	}

	struct TestCompileJob
	{
		std::string name;
		bool urgent = false;
	};

	void TestCompileJobPriorityIsFIFO()
	{
		std::deque<TestCompileJob> compileQueue;
		ModifiedShader::InsertCompileJobByPriority(compileQueue, {"normal-a", false});
		ModifiedShader::InsertCompileJobByPriority(compileQueue, {"normal-b", false});
		ModifiedShader::InsertCompileJobByPriority(compileQueue, {"active-a", true});
		ModifiedShader::InsertCompileJobByPriority(compileQueue, {"active-b", true});

		Check(compileQueue[0].name == "active-a", "first active compile should lead the queue");
		Check(compileQueue[1].name == "active-b", "active compiles should retain FIFO order");
		Check(compileQueue[2].name == "normal-a", "normal compiles should follow active work in FIFO order");
		Check(compileQueue[3].name == "normal-b", "normal compile order should remain stable");
	}

	void TestCompileOperationIdentitySeparatesReappliedConfiguration()
	{
		const std::string firstApplyIdentity = ModifiedShader::BuildCompileJobIdentity("owner", "defines", "same-source", 41);
		const std::string secondApplyIdentity = ModifiedShader::BuildCompileJobIdentity("owner", "defines", "same-source", 42);
		const std::string thirdApplyIdentity = ModifiedShader::BuildCompileJobIdentity("owner", "defines", "same-source", 43);

		Check(firstApplyIdentity != secondApplyIdentity, "a later apply must not deduplicate against canceled work with the same source fingerprint");
		Check(secondApplyIdentity != thirdApplyIdentity, "reapplying an earlier configuration must still have a fresh job identity");
	}

	ModifiedShader::CompileHostResources Host(unsigned int logical, unsigned int physical, unsigned int performance, uint64_t availableGiB)
	{
		ModifiedShader::CompileHostResources host;
		host.logicalProcessors = logical;
		host.physicalCores = physical;
		host.performanceCores = performance;
		host.availablePhysicalMemoryBytes = availableGiB * 1024ull * 1024ull * 1024ull;
		return host;
	}

	void TestDefaultPoolStaysSmall()
	{
		using ModifiedShader::GetCompileWorkerCount;
		Check(GetCompileWorkerCount(Host(16, 8, 8, 32), 0, false) == 2, "eight-core hosts keep their cores for the game by default");
		Check(GetCompileWorkerCount(Host(128, 64, 64, 256), 0, false) == 2, "large hosts do not grow the default pool");
		Check(GetCompileWorkerCount(Host(2, 2, 2, 16), 0, false) == 1, "two-thread hosts use one compile worker by default");
		Check(GetCompileWorkerCount(Host(16, 8, 8, 1), 0, false) == 1, "low free memory also limits the default pool");
		Check(GetCompileWorkerCount(Host(0, 0, 0, 0), 0, false) == 2, "an unknown host gets the default pool");
	}

	void TestCompileWorkerBudgetScalesWithHost()
	{
		using ModifiedShader::GetCompileWorkerCount;
		Check(GetCompileWorkerCount(Host(1, 1, 1, 16), 0, true) == 1, "single-core hosts should use one compile worker");
		Check(GetCompileWorkerCount(Host(2, 2, 2, 16), 0, true) == 1, "two-thread hosts should use one compile worker");
		Check(GetCompileWorkerCount(Host(4, 4, 4, 16), 0, true) == 2, "quad-core hosts keep one urgent lane and one general lane");
		Check(GetCompileWorkerCount(Host(12, 6, 6, 16), 0, true) == 3, "six-core hosts compile on half their cores");
		Check(GetCompileWorkerCount(Host(16, 8, 8, 32), 0, true) == 4, "eight-core hosts compile on half their cores");
		Check(GetCompileWorkerCount(Host(32, 24, 8, 32), 0, true) == 4, "hybrid hosts size from performance cores, not E-cores");
		Check(GetCompileWorkerCount(Host(32, 16, 16, 64), 0, true) == 8, "sixteen-core hosts compile on half their cores");
		Check(GetCompileWorkerCount(Host(128, 64, 64, 256), 0, true) == ModifiedShader::maximumAutomaticCompileWorkers, "automatic sizing is capped");
		Check(GetCompileWorkerCount(Host(16, 0, 0, 32), 0, true) == 4, "missing core topology falls back to half the logical processors");
		Check(GetCompileWorkerCount(Host(0, 0, 0, 0), 0, true) == 2, "an unknown host gets the old two-worker pool");
	}

	void TestCompileWorkerBudgetRespectsFreeMemory()
	{
		using ModifiedShader::GetCompileWorkerCount;
		Check(GetCompileWorkerCount(Host(32, 16, 16, 2), 0, true) == 2, "low free memory limits workers to one per 768 MB");
		Check(GetCompileWorkerCount(Host(32, 16, 16, 0), 0, true) == 8, "unknown free memory does not limit workers");

		ModifiedShader::CompileHostResources nearlyOutOfMemory = Host(32, 16, 16, 0);
		nearlyOutOfMemory.availablePhysicalMemoryBytes = 256ull * 1024ull * 1024ull;
		Check(GetCompileWorkerCount(nearlyOutOfMemory, 0, true) == 1, "a starved host still keeps one worker");
	}

	void TestCompileWorkerOverride()
	{
		using ModifiedShader::GetCompileWorkerCount;
		Check(GetCompileWorkerCount(Host(4, 4, 4, 1), 6, false) == 6, "the INI override ignores host sizing");
		Check(GetCompileWorkerCount(Host(4, 4, 4, 16), 1, false) == 1, "the INI override can force a single worker");
		Check(GetCompileWorkerCount(Host(4, 4, 4, 16), 500, false) == ModifiedShader::maximumConfiguredCompileWorkers, "the INI override is capped");
	}

	void TestGeneralWorkerWaitsWhenUrgentWorkIsPending()
	{
		Check(!ModifiedShader::CanWorkerStartNormalCompile(false, true), "the general worker should reserve capacity for urgent work");
		Check(!ModifiedShader::CanWorkerStartNormalCompile(true, false), "the urgent-only worker should never take normal work");
		Check(ModifiedShader::CanWorkerStartNormalCompile(false, false), "the general worker should take normal work when urgent work is absent");
	}

	void TestPipelineCreationRunsBeforeRemainingCompiles()
	{
		using Task = ModifiedShader::CompileWorkerTask;
		using ModifiedShader::SelectCompileWorkerTask;

		//the state behind "changes only show once all ~300 shaders are done": finished shaders whose PSOs are not on screen.
		ModifiedShader::CompileWorkerBacklog batch;
		batch.pipelineCreation = true;
		batch.normalCompile = true;
		batch.normalBackground = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::PipelineCreation, "a PSO ticket must not wait for the rest of a compile batch");
		Check(SelectCompileWorkerTask(true, batch) == Task::PipelineCreation, "the reserved worker takes PSO tickets while every general worker is compiling");

		batch.urgentCompile = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::UrgentCompile, "visible shaders compile before PSOs nobody sees");

		batch.urgentPipelineCreation = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::UrgentPipelineCreation, "a visible PSO goes ahead of the visible compiles still queued");

		batch = {};
		batch.normalCompile = true;
		batch.normalBackground = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::NormalCompile, "normal compiles run before housekeeping");
		Check(SelectCompileWorkerTask(true, batch) == Task::None, "the reserved worker leaves normal compiles alone");

		batch.urgentWorkRunning = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::None, "no normal compile starts while urgent work is running");

		batch.pipelineCreation = true;
		Check(SelectCompileWorkerTask(false, batch) == Task::PipelineCreation, "PSO tickets still run while urgent work is running");
	}

	void TestRecentVariantUseSurvivesHashCollisions()
	{
		ModifiedShader::VariantUseTracker tracker;
		const uint64_t firstHash = 17;
		const uint64_t collidingHash = firstHash + 4096;

		tracker.RecordAt(firstHash, 1000);
		tracker.RecordAt(collidingHash, 1100);

		Check(tracker.GetStampAt(firstHash, 1200) == 1000, "first active hash should survive a direct-map collision");
		Check(tracker.GetStampAt(collidingHash, 1200) == 1100, "colliding active hash should receive its own slot");
	}

	void TestRecentVariantUseExpires()
	{
		ModifiedShader::VariantUseTracker tracker;
		tracker.RecordAt(91, 1000);

		Check(tracker.GetStampAt(91, 10999) == 1000, "recent use should remain active inside the ten-second window");
		Check(tracker.GetStampAt(91, 11001) == 0, "old use should stop prioritizing after the ten-second window");
	}
}

int main()
{
	try
	{
		TestCompileJobPriorityIsFIFO();
		TestCompileOperationIdentitySeparatesReappliedConfiguration();
		TestDefaultPoolStaysSmall();
		TestCompileWorkerBudgetScalesWithHost();
		TestCompileWorkerBudgetRespectsFreeMemory();
		TestCompileWorkerOverride();
		TestGeneralWorkerWaitsWhenUrgentWorkIsPending();
		TestPipelineCreationRunsBeforeRemainingCompiles();
		TestRecentVariantUseSurvivesHashCollisions();
		TestRecentVariantUseExpires();
		std::cout << "Modified shader compile priority tests passed.\n";
		return 0;
	}
	catch (const std::exception& exception)
	{
		std::cerr << exception.what() << '\n';
		return 1;
	}
}

#include "DebugBridge/DebugBridge.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <deque>
#include <functional>
#include <future>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <Windows.h>

#include <json.hpp>

#include "Globals.h"
#include "HookD3D12/HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "Performance/PerformanceMetrics.h"
#include "Performance/SessionDiagnostics.h"
#include "GUI/ShaderInjectorGUI.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "RenderPass/RenderPass.h"
#include "RenderPass/RenderPassRuntime.h"
#include "ShaderInjectorVersion.h"
#include "ShaderPatch/ShaderPatchRuntime.h"
#include "StringHelper.h"

namespace DebugBridge
{
	using Json = nlohmann::json;

	namespace
	{
		std::atomic<bool> gRunning{false};
		std::atomic<bool> gStopping{false};
		//every live pipe instance (listening or serving). whoever erases a handle from the set closes it, so Stop and
		//the server/client threads never double-close. several instances let the MCP server and a measurement script
		//connect at the same time (one instance meant the second client always got "pipe busy").
		std::mutex gPipeHandlesMutex;
		std::vector<HANDLE> gPipeHandles;
		constexpr DWORD maximumPipeInstances = 4;
		std::mutex gStartMutex;

		//requests that need the present thread wait at most this long; a paused or minimized game
		//may not present, and the client must still get an answer.
		constexpr std::chrono::milliseconds presentThreadTimeout{3000};
		constexpr size_t maximumRequestBytes = 64 * 1024;

		struct PresentThreadTask
		{
			std::function<Json()> work;
			std::promise<Json> result;
		};

		std::mutex gTaskMutex;
		std::deque<std::shared_ptr<PresentThreadTask>> gTasks;

		Json RunOnPresentThread(std::function<Json()> work)
		{
			auto task = std::make_shared<PresentThreadTask>();
			task->work = std::move(work);
			std::future<Json> future = task->result.get_future();

			{
				std::lock_guard<std::mutex> lock(gTaskMutex);
				gTasks.push_back(task);
			}

			if (future.wait_for(presentThreadTimeout) != std::future_status::ready)
				throw std::runtime_error("timed out waiting for the game to present a frame (is it paused or minimized?)");

			return future.get();
		}

		Json FrameStatisticsJson()
		{
			const SessionDiagnostics::FrameStatistics frames = SessionDiagnostics::GetFrameStatistics();
			return Json{
				{"sessionSeconds", frames.secondsSinceStart},
				{"framesObserved", frames.framesObserved},
				{"windowFrames", frames.windowFrames},
				{"averageMs", frames.averageMilliseconds},
				{"medianMs", frames.medianMilliseconds},
				{"p95Ms", frames.p95Milliseconds},
				{"p99Ms", frames.p99Milliseconds},
				{"maximumMs", frames.maximumMilliseconds},
				{"averageFPS", frames.averageFramesPerSecond},
				{"hitches", frames.hitchCount},
				{"lastHitchMs", frames.lastHitchMilliseconds},
			};
		}

		Json GaugesJson()
		{
			Json gauges = Json::object();

			for (const SessionDiagnostics::Gauge& gauge : SessionDiagnostics::CollectGauges())
			{
				if (gauge.available)
					gauges[gauge.name] = gauge.value;
				else
					gauges[gauge.name] = nullptr;
			}

			return gauges;
		}

		Json MetricsJson()
		{
			const PerformanceMetrics::PerformanceSnapshot snapshot = PerformanceMetrics::GetSnapshot();
			Json result{
				{"telemetryEnabled", Globals::gPerformanceTelemetryEnabled},
				{"available", snapshot.available},
			};

			if (!snapshot.available)
			{
				result["note"] = "No five-second report yet. Enable telemetry (set_option performanceTelemetry true) and wait ~5 s.";
				return result;
			}

			result["intervalMs"] = snapshot.intervalMilliseconds;
			result["framesPerSecond"] = snapshot.framesPerSecond;
			result["metricThreads"] = snapshot.metricThreadCount;

			Json counters = Json::object();

			for (size_t index = 0; index < snapshot.counters.size(); ++index)
			{
				if (snapshot.counters[index])
					counters[PerformanceMetrics::CounterName(static_cast<PerformanceMetrics::Counter>(index))] = snapshot.counters[index];
			}

			result["counters"] = counters;

			const double ticksPerMicrosecond = snapshot.ticksPerSecond ? static_cast<double>(snapshot.ticksPerSecond) / 1000000.0 : 1.0;
			const double intervalMilliseconds = snapshot.intervalMilliseconds > 0.0 ? snapshot.intervalMilliseconds : 1.0;
			Json timings = Json::array();

			for (size_t index = 0; index < snapshot.timings.size(); ++index)
			{
				const auto& timing = snapshot.timings[index];

				if (!timing.invocations)
					continue;

				const double averageMicroseconds = timing.samples ? static_cast<double>(timing.totalTicks) / static_cast<double>(timing.samples) / ticksPerMicrosecond : 0.0;
				const double estimatedTotalMilliseconds = averageMicroseconds * static_cast<double>(timing.invocations) / 1000.0;

				timings.push_back(Json{
					{"name", PerformanceMetrics::TimingName(static_cast<PerformanceMetrics::Timing>(index))},
					{"calls", timing.invocations},
					{"samples", timing.samples},
					{"averageUs", averageMicroseconds},
					{"maximumUs", static_cast<double>(timing.maximumTicks) / ticksPerMicrosecond},
					{"estimatedTotalMs", estimatedTotalMilliseconds},
					{"estimatedMsPerFrame", snapshot.presents ? estimatedTotalMilliseconds / static_cast<double>(snapshot.presents) : 0.0},
					{"oneThreadPercent", estimatedTotalMilliseconds / intervalMilliseconds * 100.0},
				});
			}

			//most expensive first, which is what a performance investigation reads.
			std::sort(timings.begin(), timings.end(), [](const Json& left, const Json& right)
					  { return left["estimatedTotalMs"].get<double>() > right["estimatedTotalMs"].get<double>(); });
			result["timings"] = timings;

			const RenderPassRuntime::PerformanceSnapshot runtime = RenderPassRuntime::GetPerformanceSnapshot();
			Json passes = Json::array();

			for (const auto& pass : runtime.passes)
			{
				passes.push_back(Json{
					{"name", pass.name},
					{"type", pass.type},
					{"enabled", pass.enabled},
					{"triggers", pass.triggers},
					{"successes", pass.successes},
					{"failures", pass.failures},
					{"blockedInputs", pass.blockedInputs},
				});
			}

			result["renderPasses"] = passes;
			return result;
		}

		Json StatusJson()
		{
			return Json{
				{"version", SHADER_INJECTOR_VERSION_STRING},
				{"processId", GetCurrentProcessId()},
				{"overlayInitialized", HookD3D12::IsInitialized()},
				{"injectorEnabled", Globals::gShaderInjectorEnabled.load(std::memory_order_acquire)},
				{"shaderPatchesEnabled", Globals::gShaderPatchesEnabled.load(std::memory_order_acquire)},
				{"performanceTelemetry", Globals::gPerformanceTelemetryEnabled},
				{"verboseLog", Globals::gVerboseLog},
				{"fastShaderCompilation", Globals::gFastShaderCompilation},
				{"menuOpen", Globals::gShowShaderInjectorGUI},
				{"frames", FrameStatisticsJson()},
			};
		}

		Json LogTailJson(const Json& params)
		{
			size_t lines = params.value("lines", static_cast<size_t>(100));
			lines = (std::min)(lines, static_cast<size_t>(2000));
			const std::string filter = params.value("filter", std::string());

			Json result = Json::array();

			for (const std::string& line : ShaderInjectorIO::GetRecentLogLines(lines, filter))
				result.push_back(line);

			return result;
		}

		Json WarningsAndErrorsJson(size_t maximumLines)
		{
			Json result = Json::array();
			const std::vector<std::string> lines = ShaderInjectorIO::GetRecentLogLines(2048);

			for (auto lineIt = lines.rbegin(); lineIt != lines.rend() && result.size() < maximumLines; ++lineIt)
			{
				if (lineIt->find("[ERROR]") != std::string::npos || lineIt->find("[WARNING]") != std::string::npos)
					result.insert(result.begin(), *lineIt);
			}

			return result;
		}

		Json SetOptionJson(const Json& params)
		{
			const std::string name = params.at("name").get<std::string>();
			const bool value = params.at("value").get<bool>();

			if (name == "injectorEnabled")
			{
				Globals::gShaderInjectorEnabled.store(value, std::memory_order_release);
				HookD3D12::MarkShaderTargetApplyDirty();
			}
			else if (name == "shaderPatchesEnabled")
			{
				Globals::gShaderPatchesEnabled.store(value, std::memory_order_release);
				ShaderPatchRuntime::NotifyEnabledChanged();
			}
			else if (name == "performanceTelemetry")
				Globals::gPerformanceTelemetryEnabled = value;
			else if (name == "verboseLog")
				Globals::gVerboseLog = value;
			else if (name == "fastShaderCompilation")
			{
				Globals::gFastShaderCompilation = value;
				DatabaseModifiedShaders::RefreshCompileWorkerCount();
			}
			else if (name == "menuOpen")
				Globals::gShowShaderInjectorGUI = value;
			else if (name == "debugBoundaryDrain")
				Globals::gDebugBoundaryDrain.store(value, std::memory_order_relaxed);
			else
				throw std::runtime_error("unknown option '" + name + "' (injectorEnabled, shaderPatchesEnabled, performanceTelemetry, verboseLog, fastShaderCompilation, menuOpen, debugBoundaryDrain)");

			ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->SetOption: " + name + "=" + (value ? "true" : "false"));
			return Json{{"name", name}, {"value", value}};
		}

		Json ShaderTargetsJson()
		{
			//gLoadedShaderTargets is rewritten by the present thread; read it there under the pipeline lock.
			return RunOnPresentThread([]
			{
				std::lock_guard<std::mutex> lock(HookD3D12::gPipelineMutex);
				Json targets = Json::array();

				for (const ShaderTarget::ShaderTargetDisk& target : HookD3D12::gLoadedShaderTargets)
				{
					targets.push_back(Json{
						{"name", target.name},
						{"enabled", target.enabled},
						{"effectivelyEnabled", HookD3D12::IsShaderTargetEffectivelyEnabled(target)},
						{"shaderType", static_cast<int>(target.shaderType)},
						{"modifiedShaderId", target.modifiedShaderId},
						{"originalShaderHash", target.originalShaderBytecodeHash},
						{"aliases", target.shaderBytecodeHashAliases.size()},
					});
				}

				return targets;
			});
		}

		//runtime-only switches for performance attribution: they change the in-memory state and republish,
		//but never write the pass or target files, so a restart (or toggling back) restores the user's setup.
		Json SetShaderTargetEnabledJson(const Json& params)
		{
			const std::string name = params.at("name").get<std::string>();
			const bool enabled = params.at("enabled").get<bool>();

			return RunOnPresentThread([name, enabled]
			{
				std::lock_guard<std::mutex> lock(HookD3D12::gPipelineMutex);

				for (ShaderTarget::ShaderTargetDisk& target : HookD3D12::gLoadedShaderTargets)
				{
					if (target.name != name)
						continue;

					const bool previous = target.enabled;
					target.enabled = enabled;
					HookD3D12::MarkShaderTargetApplyDirty();
					ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->SetShaderTargetEnabled (runtime only): " + name + "=" + (enabled ? "true" : "false"));
					return Json{{"name", name}, {"enabled", enabled}, {"previous", previous}};
				}

				throw std::runtime_error("no loaded shader target named '" + name + "'");
			});
		}

		Json RenderPassesJson()
		{
			return RunOnPresentThread([]
			{
				Json passes = Json::array();

				for (const RenderPass::RenderPassDisk& renderPass : DatabaseRenderPasses::GetRenderPasses())
				{
					passes.push_back(Json{
						{"id", renderPass.id},
						{"name", renderPass.name},
						{"enabled", renderPass.enabled},
						{"runtimeDisabled", DatabaseRenderPasses::IsRuntimeRenderPassDisabled(renderPass.id)},
						{"type", RenderPass::TypeName(renderPass.type)},
						{"event", renderPass.event.id},
						{"eventChainActive", DatabaseRenderPasses::IsEventChainActive(renderPass)},
					});
				}

				return passes;
			});
		}

		Json SetRenderPassEnabledJson(const Json& params)
		{
			//accept a list so a whole chain flips in one publish (dependent passes would otherwise block).
			std::vector<std::string> names;

			if (params.contains("names"))
				names = params.at("names").get<std::vector<std::string>>();
			else
				names.push_back(params.at("name").get<std::string>());

			const bool enabled = params.at("enabled").get<bool>();

			return RunOnPresentThread([names, enabled]
			{
				Json changed = Json::array();

				for (const std::string& name : names)
				{
					const RenderPass::RenderPassDisk* found = nullptr;

					for (const RenderPass::RenderPassDisk& renderPass : DatabaseRenderPasses::GetRenderPasses())
					{
						if (renderPass.name == name || renderPass.id == name)
							found = &renderPass;
					}

					if (!found)
						throw std::runtime_error("no render pass named '" + name + "'");

					//an override layered over the configuration; the pass list and its files are untouched.
					if (DatabaseRenderPasses::IsRuntimeRenderPassDisabled(found->id) == enabled)
					{
						DatabaseRenderPasses::SetRuntimeRenderPassDisabled(found->id, !enabled);
						changed.push_back(found->name);
					}
				}

				if (!changed.empty())
				{
					DatabaseRenderPasses::PublishRuntimeConfiguration();
					ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->SetRenderPassEnabled (runtime only): " + std::to_string(changed.size()) + " passes enabled=" + (enabled ? "true" : "false"));
				}

				return Json{{"changed", changed}, {"enabled", enabled}};
			});
		}

		//the overlay's Recompile buttons, for shader iteration without clicking through the menu. "modifiedShaders"
		//recompiles replacement shaders and the render passes linked to them; "renderPasses" every pass shader.
		Json RecompileJson(const Json& params)
		{
			const std::string scope = params.value("scope", std::string("modifiedShaders"));
			const bool force = params.value("force", false);

			const std::string passID = params.value("passId", std::string{});
			if (scope == "renderPass" && passID.empty())
				throw std::runtime_error("scope renderPass requires a nonempty passId");

			if (scope != "renderPass" && params.contains("passId"))
				throw std::runtime_error("passId requires scope renderPass");

			return RunOnPresentThread([scope, force, passID]
			{
				//queue only the requested pass so editing one shader doesn't rebuild the entire graph.
				if (scope == "renderPass")
				{
					std::string error;
					if (!DatabaseRenderPasses::QueueRenderPassShaderCompile(passID, error))
						throw std::runtime_error(error);

					return Json{{"scope", scope}, {"passId", passID}, {"queued", 1}, {"failed", 0}};
				}

				if (scope == "modifiedShaders")
				{
					const ShaderInjectorGUI::ModifiedShaderBatchRecompileResult result = ShaderInjectorGUI::RecompileModifiedShaders(force);
					ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->Recompile: modified shaders queued=" + std::to_string(result.queuedPackageCount));
					return Json{{"scope", scope}, {"queued", result.queuedPackageCount}, {"failed", result.failedPackageCount}, {"selected", result.selectedPackageCount}, {"targetsToReload", result.pendingReloadShaderTargetCount}};
				}
				if (scope == "renderPasses")
				{
					const DatabaseRenderPasses::RenderPassShaderBatchCompileResult result = DatabaseRenderPasses::QueueAllRenderPassShaderCompiles();
					ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->Recompile: render passes queued=" + std::to_string(result.compiledRenderPassCount));
					return Json{{"scope", scope}, {"queued", result.compiledRenderPassCount}, {"failed", result.failedRenderPassCount}, {"skipped", result.skippedRenderPassCount}, {"errors", result.errors}};
				}
				throw std::runtime_error("scope must be modifiedShaders, renderPass or renderPasses");
			});
		}

		Json CompileProgressJson()
		{
			const DatabaseModifiedShaders::CompileProgress modified = DatabaseModifiedShaders::GetCompileProgress();
			const DatabaseRenderPasses::RenderPassCompileProgress passes = DatabaseRenderPasses::GetRenderPassCompileProgress();
			return Json{
				{"modifiedShaders", Json{{"completed", modified.completed}, {"total", modified.total}, {"failed", modified.failed}, {"priorityCompleted", modified.priorityCompleted}, {"priorityTotal", modified.priorityTotal}}},
				{"renderPasses", Json{{"completed", passes.completed}, {"total", passes.total}}},
			};
		}

		Json Dispatch(const std::string& method, const Json& params)
		{
			if (method == "recompile")
				return RecompileJson(params);
			if (method == "compile_progress")
				return CompileProgressJson();
			if (method == "ping")
				return Json{{"pong", true}};
			if (method == "status")
				return StatusJson();
			if (method == "frame_stats")
				return FrameStatisticsJson();
			if (method == "gauges")
				return GaugesJson();
			if (method == "metrics")
				return MetricsJson();
			if (method == "log_tail")
				return LogTailJson(params);
			if (method == "warnings")
				return WarningsAndErrorsJson((std::min)(params.value("lines", static_cast<size_t>(100)), static_cast<size_t>(2000)));
			if (method == "set_option")
				return SetOptionJson(params);
			if (method == "shader_targets")
				return ShaderTargetsJson();
			if (method == "set_shader_target_enabled")
				return SetShaderTargetEnabledJson(params);
			if (method == "render_passes")
				return RenderPassesJson();
			if (method == "set_render_pass_enabled")
				return SetRenderPassEnabledJson(params);
			if (method == "snapshot")
			{
				//everything an investigation usually wants, in one round trip.
				return Json{
					{"status", StatusJson()},
					{"gauges", GaugesJson()},
					{"metrics", MetricsJson()},
					{"warningsAndErrors", WarningsAndErrorsJson(40)},
				};
			}

			throw std::runtime_error("unknown method '" + method + "'");
		}

		bool WriteAll(HANDLE pipe, const std::string& text)
		{
			size_t offset = 0;

			while (offset < text.size())
			{
				DWORD written = 0;
				const DWORD chunk = static_cast<DWORD>((std::min)(text.size() - offset, static_cast<size_t>(1 << 20)));

				if (!WriteFile(pipe, text.data() + offset, chunk, &written, nullptr) || written == 0)
					return false;

				offset += written;
			}

			return true;
		}

		void ServeClient(HANDLE pipe)
		{
			std::string buffer;
			char chunk[4096];

			while (!gStopping.load(std::memory_order_acquire))
			{
				DWORD bytesRead = 0;

				if (!ReadFile(pipe, chunk, sizeof(chunk), &bytesRead, nullptr) || bytesRead == 0)
					return;

				buffer.append(chunk, bytesRead);

				if (buffer.size() > maximumRequestBytes)
				{
					WriteAll(pipe, R"({"id":null,"error":"request too large"})" "\n");
					return;
				}

				size_t lineEnd = 0;

				while ((lineEnd = buffer.find('\n')) != std::string::npos)
				{
					const std::string line = buffer.substr(0, lineEnd);
					buffer.erase(0, lineEnd + 1);

					if (line.find_first_not_of(" \t\r") == std::string::npos)
						continue;

					if (!WriteAll(pipe, HandleRequest(line) + "\n"))
						return;
				}
			}
		}

		//returns true when this caller removed the handle and must close it.
		bool TakePipeHandle(HANDLE pipe)
		{
			std::lock_guard<std::mutex> lock(gPipeHandlesMutex);
			const auto it = std::find(gPipeHandles.begin(), gPipeHandles.end(), pipe);

			if (it == gPipeHandles.end())
				return false;

			gPipeHandles.erase(it);
			return true;
		}

		void ClosePipe(HANDLE pipe)
		{
			if (!TakePipeHandle(pipe))
				return;

			FlushFileBuffers(pipe);
			DisconnectNamedPipe(pipe);
			CloseHandle(pipe);
		}

		DWORD WINAPI ClientThread(LPVOID parameter)
		{
			HANDLE pipe = static_cast<HANDLE>(parameter);
			ServeClient(pipe);
			ClosePipe(pipe);
			return 0;
		}

		DWORD WINAPI ServerThread(LPVOID)
		{
			ShaderInjectorIO::WriteToLogFileStatus("DebugBridge->Server: listening on \\\\.\\pipe\\ShaderInjectorDebugBridge");

			while (!gStopping.load(std::memory_order_acquire))
			{
				//claim the name only while no instance of ours is alive, so a second game process cannot be joined.
				DWORD openMode = PIPE_ACCESS_DUPLEX;
				{
					std::lock_guard<std::mutex> lock(gPipeHandlesMutex);
					if (gPipeHandles.empty())
						openMode |= FILE_FLAG_FIRST_PIPE_INSTANCE;
				}

				HANDLE pipe = CreateNamedPipeW(
					pipeName,
					openMode,
					PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
					maximumPipeInstances,
					64 * 1024,
					64 * 1024,
					0,
					nullptr);

				if (pipe == INVALID_HANDLE_VALUE)
				{
					const DWORD error = GetLastError();

					//every instance is serving a client: wait for one to disconnect.
					if (error == ERROR_PIPE_BUSY)
					{
						Sleep(250);
						continue;
					}

					//another game instance may own the name; retry slowly rather than spinning.
					ShaderInjectorIO::WriteToLogFileWarning("DebugBridge->Server: CreateNamedPipe failed error=" + std::to_string(error) + "; retrying in 5 s");
					Sleep(5000);
					continue;
				}

				{
					std::lock_guard<std::mutex> lock(gPipeHandlesMutex);
					gPipeHandles.push_back(pipe);
				}

				const BOOL connected = ConnectNamedPipe(pipe, nullptr) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);

				if (!connected || gStopping.load(std::memory_order_acquire))
				{
					ClosePipe(pipe);
					continue;
				}

				//serve on its own thread and go back to listening for the next client.
				HANDLE clientThread = CreateThread(nullptr, 0, ClientThread, pipe, 0, nullptr);

				if (clientThread)
					CloseHandle(clientThread);
				else
					ClientThread(pipe);
			}

			gRunning.store(false, std::memory_order_release);
			return 0;
		}
	} //namespace

	std::string HandleRequest(const std::string& requestLine)
	{
		Json response;
		response["id"] = nullptr;

		try
		{
			const Json request = Json::parse(requestLine);

			if (request.contains("id"))
				response["id"] = request["id"];

			const std::string method = request.value("method", std::string());
			const Json params = request.contains("params") ? request["params"] : Json::object();
			response["result"] = Dispatch(method, params);
		}
		catch (const std::exception& exception)
		{
			response["error"] = exception.what();
		}

		//replace invalid UTF-8 (shader names, paths) instead of throwing while serializing.
		return response.dump(-1, ' ', false, Json::error_handler_t::replace);
	}

	void Start()
	{
		std::lock_guard<std::mutex> lock(gStartMutex);

		if (gRunning.load(std::memory_order_acquire))
			return;

		gStopping.store(false, std::memory_order_release);
		gRunning.store(true, std::memory_order_release);
		HANDLE thread = CreateThread(nullptr, 0, ServerThread, nullptr, 0, nullptr);

		if (!thread)
		{
			gRunning.store(false, std::memory_order_release);
			ShaderInjectorIO::WriteToLogFileError("DebugBridge->Start: could not create the server thread");
			return;
		}

		CloseHandle(thread);
	}

	void Stop()
	{
		gStopping.store(true, std::memory_order_release);

		//closing the pipe handles wakes a blocked ConnectNamedPipe/ReadFile; the threads then exit.
		std::vector<HANDLE> pipes;
		{
			std::lock_guard<std::mutex> lock(gPipeHandlesMutex);
			pipes.swap(gPipeHandles);
		}

		for (HANDLE pipe : pipes)
			CloseHandle(pipe);

		std::lock_guard<std::mutex> taskLock(gTaskMutex);

		for (const auto& task : gTasks)
			task->result.set_exception(std::make_exception_ptr(std::runtime_error("injector shutting down")));

		gTasks.clear();
	}

	bool IsRunning()
	{
		return gRunning.load(std::memory_order_acquire);
	}

	void ProcessPresentThreadTasks()
	{
		std::deque<std::shared_ptr<PresentThreadTask>> tasks;

		{
			std::lock_guard<std::mutex> lock(gTaskMutex);

			if (gTasks.empty())
				return;

			tasks.swap(gTasks);
		}

		for (const auto& task : tasks)
		{
			try
			{
				task->result.set_value(task->work());
			}
			catch (...)
			{
				task->result.set_exception(std::current_exception());
			}
		}
	}
} //namespace DebugBridge

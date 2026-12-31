#include "ShaderInjectorIO.h"

#include <algorithm>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <string>

#include "inicpp.h"

#include "../Globals.h"
#include "../ShaderTarget/ShaderTarget.h"
#include "../StringHelper.h"

namespace ShaderInjectorIO
{
	// ImGui and reLink can save from different threads.
	static std::mutex settingsWriteMutex;

	//keep serialized INI names here because changing them changes the user's saved configuration format.
	static const char* const settingsSectionInjector = "InjectorSettings";
	static const char* const settingsSectionShaderCompiler = "ShaderCompiler";
	static const char* const settingsSectionRenderDoc = "RenderDoc";
	static const char* const settingsSectionLogging = "Logging";
	static const char* const settingsSectionShaderDiscovery = "ShaderDiscovery";
	static const char* const settingsSectionShaderResources = "ShaderResources";
	static const char* const settingsSectionShaderConfiguration = "ShaderConfiguration";
	static const char* const settingsSectionDebugViews = "DebugViews";

	static const char* const settingsNameOpenMenuKey = "OpenMenuKey";
	static const char* const settingsNameOpenMenuPad = "OpenMenuController";
	static const char* const settingsNameToggleInjectorKey = "ToggleInjectorKey";
	static const char* const settingsNameInjectorEnabled = "InjectorEnabled";
	static const char* const settingsNameMenuOpen = "MenuOpen";
	static const char* const settingsNameMenuMode = "MenuMode";
	static const char* const settingsNameMenuScale = "MenuScale";
	static const char* const settingsNameInstantTooltips = "InstantTooltips";
	static const char* const settingsNameShaderPatchesEnabled = "ShaderPatchesEnabled";

	static const char* const settingsNameVertexShaderModel = "VertexShaderModel";
	static const char* const settingsNameAutoDetectShaderModels = "AutoDetectShaderModels";
	static const char* const settingsNameHullShaderModel = "HullShaderModel";
	static const char* const settingsNameDomainShaderModel = "DomainShaderModel";
	static const char* const settingsNameGeometryShaderModel = "GeometryShaderModel";
	static const char* const settingsNamePixelShaderModel = "PixelShaderModel";
	static const char* const settingsNameComputeShaderModel = "ComputeShaderModel";
	static const char* const settingsNameAmplificationShaderModel = "AmplificationShaderModel";
	static const char* const settingsNameMeshShaderModel = "MeshShaderModel";
	static const char* const settingsNameFastShaderCompilation = "FastShaderCompilation";
	static const char* const settingsNameCompileWorkerThreads = "CompileWorkerThreads";

	static const char* const settingsNameEnabled = "Enabled";
	static const char* const settingsNameAutoAttach = "AutoAttach";

	static const char* const settingsNameDisableLogs = "DisableLogs";
	static const char* const settingsNameVerboseLog = "VerboseLog";
	static const char* const settingsNameLogModifiedShaderNames = "LogModifiedShaderNames";
	static const char* const settingsNamePerformanceTelemetry = "PerformanceTelemetry";
	static const char* const settingsNameDebugBridge = "DebugBridge";

	static const char* const settingsNameMode = "Mode";
	static const char* const settingsNameWorkerThreads = "WorkerThreads";
	static const char* const settingsNameWorkerThreadPriority = "WorkerThreadPriority";
	static const char* const settingsNameFrameJobBudget = "FrameJobBudget";
	static const char* const settingsNamePendingAnalysisLimit = "PendingAnalysisLimit";
	static const char* const settingsNameQueuedShaderLimit = "QueuedShaderLimit";
	static const char* const settingsNameMinimumSimilarityScore = "MinimumSimilarityScore";
	static const char* const settingsNameSimilarityAmbiguityMargin = "SimilarityAmbiguityMargin";
	static const char* const settingsNameMaximumTextureDimension = "MaximumTextureDimension";
	static const char* const settingsNameSelectedPreset = "SelectedPreset";

	template <typename ValueType>
	ValueType ReadIniValueOrDefault(
		ini::IniFile& iniFile,
		const char* sectionName,
		const char* keyName,
		const ValueType& defaultValue)
	{
		//missing or malformed keys keep the caller's current default instead of blocking startup.
		//look up without operator[]: it inserts an empty field, and an empty field converts to 0/false
		//instead of throwing, so every newly added key silently read as 0.
		const auto section = iniFile.find(sectionName);
		if (section == iniFile.end())
			return defaultValue;
		const auto field = section->second.find(keyName);
		if (field == section->second.end())
			return defaultValue;
		try
		{
			return field->second.template as<ValueType>();
		}
		catch (...)
		{
			return defaultValue;
		}
	}

	int ReadInjectorMenuMode(ini::IniFile& injectorSettingsINI)
	{
		//a missing key keeps the basic default; malformed or unsupported values select advanced.
		const std::string menuModeText = StringHelper::TrimWhitespace(ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameMenuMode, std::string("0")));

		try
		{
			size_t parsedCharacterCount = 0;
			const int menuModeValue = std::stoi(menuModeText, &parsedCharacterCount);

			if (parsedCharacterCount == menuModeText.size() && menuModeValue == 0)
				return 0;
		}
		catch (...)
		{
			//empty text, non-numeric text, and overflowing numbers all use advanced mode.
			return 1;
		}

		return 1;
	}

	void PopulateInjectorSettings(ini::IniFile& injectorSettingsINI)
	{
		//copy live values into their existing INI sections so saves use the same keys as reads.
		//write menu and injector state to the first section.
		injectorSettingsINI[settingsSectionInjector][settingsNameOpenMenuKey] = Globals::keyOpenShaderInjectorGUI.load();
		injectorSettingsINI[settingsSectionInjector][settingsNameOpenMenuPad] = Globals::padOpenShaderInjectorGUI.load();
		injectorSettingsINI[settingsSectionInjector][settingsNameToggleInjectorKey] = Globals::keyToggleShaderInjector.load();
		injectorSettingsINI[settingsSectionInjector][settingsNameInjectorEnabled] = Globals::gShaderInjectorEnabled.load(std::memory_order_acquire);
		injectorSettingsINI[settingsSectionInjector][settingsNameMenuOpen] = Globals::gShowShaderInjectorGUI;

		//store the selector as an integer: 0 is basic and 1 is advanced.
		injectorSettingsINI[settingsSectionInjector][settingsNameMenuMode] = static_cast<int>(Globals::gShaderInjectorAdvancedMode);

		injectorSettingsINI[settingsSectionInjector][settingsNameMenuScale] = static_cast<double>(Globals::gShaderInjectorGUIScale);
		injectorSettingsINI[settingsSectionInjector][settingsNameInstantTooltips] = Globals::gInstantTooltips.load();
		injectorSettingsINI[settingsSectionInjector][settingsNameShaderPatchesEnabled] = Globals::gShaderPatchesEnabled.load(std::memory_order_acquire);

		//keep shader model choices together because the compiler reads them as one configuration group.
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameVertexShaderModel] = static_cast<int>(Globals::gVertexShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameAutoDetectShaderModels] = Globals::gAutoDetectShaderModels;
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameHullShaderModel] = static_cast<int>(Globals::gHullShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameDomainShaderModel] = static_cast<int>(Globals::gDomainShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameGeometryShaderModel] = static_cast<int>(Globals::gGeometryShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNamePixelShaderModel] = static_cast<int>(Globals::gPixelShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameComputeShaderModel] = static_cast<int>(Globals::gComputeShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameAmplificationShaderModel] = static_cast<int>(Globals::gAmplificationShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameMeshShaderModel] = static_cast<int>(Globals::gMeshShaderModel);
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameFastShaderCompilation] = Globals::gFastShaderCompilation;
		injectorSettingsINI[settingsSectionShaderCompiler][settingsNameCompileWorkerThreads] = Globals::gShaderCompileWorkerThreads;

		//render doc settings control capture integration and automatic attachment.
		injectorSettingsINI[settingsSectionRenderDoc][settingsNameEnabled] = Globals::gRenderDocIntegrationEnabled;
		injectorSettingsINI[settingsSectionRenderDoc][settingsNameAutoAttach] = Globals::gRenderDocAutoAttachEnabled;

		injectorSettingsINI[settingsSectionDebugViews][settingsNameEnabled] = Globals::gDebugViewsEnabled.load(std::memory_order_acquire);

		//logging preferences share a section so one save keeps their behavior in sync.
		injectorSettingsINI[settingsSectionLogging][settingsNameDisableLogs] = Globals::gDisableLogs;
		injectorSettingsINI[settingsSectionLogging][settingsNameVerboseLog] = Globals::gVerboseLog;
		injectorSettingsINI[settingsSectionLogging][settingsNameLogModifiedShaderNames] = Globals::gLogModifiedShaderNames;
		injectorSettingsINI[settingsSectionLogging][settingsNamePerformanceTelemetry] = Globals::gPerformanceTelemetryEnabled;
		injectorSettingsINI[settingsSectionLogging][settingsNameDebugBridge] = Globals::gDebugBridgeEnabled;

		//save discovery limits and confidence thresholds alongside its worker settings.
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameMode] = static_cast<int>(Globals::gShaderDiscoveryMode);
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameWorkerThreads] = Globals::gShaderDiscoveryWorkerThreads;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameWorkerThreadPriority] = Globals::gShaderDiscoveryWorkerThreadPriority;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameFrameJobBudget] = Globals::gShaderDiscoveryFrameJobBudget;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNamePendingAnalysisLimit] = Globals::gShaderDiscoveryPendingAnalysisLimit;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameQueuedShaderLimit] = Globals::gShaderDiscoveryQueuedShaderLimit;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameMinimumSimilarityScore] = Globals::gShaderDiscoveryMinimumSimilarityScore;
		injectorSettingsINI[settingsSectionShaderDiscovery][settingsNameSimilarityAmbiguityMargin] = Globals::gShaderDiscoverySimilarityAmbiguityMargin;

		injectorSettingsINI[settingsSectionShaderResources][settingsNameMaximumTextureDimension] = static_cast<int>(Globals::gShaderResourceMaximumTextureDimension);

		//an unresolved legacy value (no key yet) is written as the injector default only for fresh files;
		//existing files keep their missing key until startup resolves the catalog's active preset.
		if (!Globals::gSelectedPreset.empty())
			injectorSettingsINI[settingsSectionShaderConfiguration][settingsNameSelectedPreset] = Globals::gSelectedPreset;
	}

	//inicpp opens files by plain char path, which fails past MAX_PATH and for characters outside the ANSI code page.
	//an unreadable file throws, so a save fails instead of replacing the file with a single option.
	static void LoadInjectorSettings(ini::IniFile& injectorSettingsINI, const std::string& injectorSettingsPath)
	{
		std::string settingsText;

		if (!ReadTextFile(injectorSettingsPath, settingsText))
			throw std::runtime_error("injector settings could not be read");

		injectorSettingsINI.decode(settingsText);
	}

	bool ReadInjectorSettings()
	{
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		// A preset can supply immutable defaults. Never edit the deployed copy
		// or replace a player's settings during an update or layout change.
		if (!FileExists(injectorSettingsPath))
			CopyFileIfMissing(injectorSettingsPath + ".defaults", injectorSettingsPath);

		if (!FileExists(injectorSettingsPath))
		{
			WriteToLogFileWarning("ShaderInjectorIO->ReadInjectorSettings: injector settings ini not found! using default settings... ");
			return false;
		}

		try
		{
			ini::IniFile injectorSettingsINI;
			//load each value with the current global as its fallback, then apply the complete snapshot below.
			LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			//read menu state first, using current globals whenever a key is missing.
			const int keyOpenShaderInjectorGUI = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameOpenMenuKey, Globals::keyOpenShaderInjectorGUI.load());
			const int menuPad = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameOpenMenuPad, 0);
			const int keyToggleShaderInjector = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameToggleInjectorKey, Globals::keyToggleShaderInjector.load());
			const bool shaderInjectorEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameInjectorEnabled, Globals::gShaderInjectorEnabled.load(std::memory_order_acquire));
			const bool showShaderInjectorGUI = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameMenuOpen, Globals::gShowShaderInjectorGUI);
			const int shaderInjectorMenuMode = ReadInjectorMenuMode(injectorSettingsINI);
			const double shaderInjectorGUIScale = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameMenuScale, static_cast<double>(Globals::gShaderInjectorGUIScale));
			const bool instantTooltips = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameInstantTooltips, Globals::gInstantTooltips.load());
			const bool shaderPatchesEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionInjector, settingsNameShaderPatchesEnabled, Globals::gShaderPatchesEnabled.load(std::memory_order_acquire));

			//read capture integration settings as a pair.
			const bool renderDocIntegrationEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionRenderDoc, settingsNameEnabled, Globals::gRenderDocIntegrationEnabled);
			const bool renderDocAutoAttachEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionRenderDoc, settingsNameAutoAttach, Globals::gRenderDocAutoAttachEnabled);
			const bool debugViewsEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionDebugViews, settingsNameEnabled, Globals::gDebugViewsEnabled.load(std::memory_order_acquire));

			//keep log controls together because they share one INI section.
			const bool disableLogs = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionLogging, settingsNameDisableLogs, Globals::gDisableLogs);
			const bool verboseLog = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionLogging, settingsNameVerboseLog, Globals::gVerboseLog);
			const bool logModifiedShaderNames = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionLogging, settingsNameLogModifiedShaderNames, Globals::gLogModifiedShaderNames);
			const bool performanceTelemetryEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionLogging, settingsNamePerformanceTelemetry, Globals::gPerformanceTelemetryEnabled);
			const bool debugBridgeEnabled = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionLogging, settingsNameDebugBridge, Globals::gDebugBridgeEnabled);

			//read worker limits and match thresholds as one discovery configuration.
			const int shaderDiscoveryMode = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameMode, static_cast<int>(Globals::gShaderDiscoveryMode));
			const int shaderDiscoveryWorkerThreads = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameWorkerThreads, Globals::gShaderDiscoveryWorkerThreads);
			const int shaderDiscoveryWorkerThreadPriority = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameWorkerThreadPriority, Globals::gShaderDiscoveryWorkerThreadPriority);
			const int shaderDiscoveryFrameJobBudget = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameFrameJobBudget, Globals::gShaderDiscoveryFrameJobBudget);
			const int shaderDiscoveryPendingAnalysisLimit = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNamePendingAnalysisLimit, Globals::gShaderDiscoveryPendingAnalysisLimit);
			const int shaderDiscoveryQueuedShaderLimit = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameQueuedShaderLimit, Globals::gShaderDiscoveryQueuedShaderLimit);
			const double shaderDiscoveryMinimumSimilarityScore = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameMinimumSimilarityScore, Globals::gShaderDiscoveryMinimumSimilarityScore);
			const double shaderDiscoverySimilarityAmbiguityMargin = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderDiscovery, settingsNameSimilarityAmbiguityMargin, Globals::gShaderDiscoverySimilarityAmbiguityMargin);
			const int shaderResourceMaximumTextureDimension = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderResources, settingsNameMaximumTextureDimension, static_cast<int>(Globals::gShaderResourceMaximumTextureDimension));
			//empty marks a file written before this key existed (see Globals::gSelectedPreset).
			const std::string selectedPreset = StringHelper::TrimWhitespace(ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderConfiguration, settingsNameSelectedPreset, std::string()));

			//load the six shader stages from the compiler section.
			const int vertexShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameVertexShaderModel, static_cast<int>(Globals::gVertexShaderModel));
			const bool autoDetectShaderModels = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameAutoDetectShaderModels, Globals::gAutoDetectShaderModels);
			const int hullShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameHullShaderModel, static_cast<int>(Globals::gHullShaderModel));
			const int domainShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameDomainShaderModel, static_cast<int>(Globals::gDomainShaderModel));
			const int geometryShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameGeometryShaderModel, static_cast<int>(Globals::gGeometryShaderModel));
			const int pixelShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNamePixelShaderModel, static_cast<int>(Globals::gPixelShaderModel));
			const int computeShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameComputeShaderModel, static_cast<int>(Globals::gComputeShaderModel));
			const int amplificationShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameAmplificationShaderModel, static_cast<int>(Globals::gAmplificationShaderModel));
			const int meshShaderModel = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameMeshShaderModel, static_cast<int>(Globals::gMeshShaderModel));
			const bool fastShaderCompilation = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameFastShaderCompilation, Globals::gFastShaderCompilation);
			const int shaderCompileWorkerThreads = ReadIniValueOrDefault(injectorSettingsINI, settingsSectionShaderCompiler, settingsNameCompileWorkerThreads, Globals::gShaderCompileWorkerThreads);

			//apply values as a snapshot so other startup code never observes a half-loaded configuration.
			Globals::keyOpenShaderInjectorGUI = keyOpenShaderInjectorGUI;
			Globals::padOpenShaderInjectorGUI = menuPad;
			Globals::keyToggleShaderInjector = keyToggleShaderInjector;
			Globals::gShaderInjectorEnabled.store(shaderInjectorEnabled, std::memory_order_release);
			Globals::gShowShaderInjectorGUI = showShaderInjectorGUI;

			Globals::gShaderInjectorAdvancedMode = shaderInjectorMenuMode != 0;

			Globals::gShaderInjectorGUIScale = static_cast<float>((std::clamp)(shaderInjectorGUIScale, 0.5, 4.0));
			Globals::gInstantTooltips = instantTooltips;
			Globals::gShaderPatchesEnabled.store(shaderPatchesEnabled, std::memory_order_release);

			//apply the remaining groups after all of their values have been read.
			Globals::gRenderDocIntegrationEnabled = renderDocIntegrationEnabled;
			Globals::gRenderDocAutoAttachEnabled = renderDocAutoAttachEnabled;
			Globals::gDebugViewsEnabled.store(debugViewsEnabled, std::memory_order_release);
			Globals::gDisableLogs = disableLogs;
			Globals::gVerboseLog = verboseLog;
			Globals::gLogModifiedShaderNames = logModifiedShaderNames;
			Globals::gPerformanceTelemetryEnabled = performanceTelemetryEnabled;
			Globals::gDebugBridgeEnabled = debugBridgeEnabled;
			Globals::gShaderDiscoveryMode = static_cast<Globals::ShaderDiscoveryMode>((std::clamp)(shaderDiscoveryMode, 0, 1));
			Globals::gShaderDiscoveryWorkerThreads = (std::clamp)(shaderDiscoveryWorkerThreads, 0, 64);
			Globals::gShaderDiscoveryWorkerThreadPriority = (std::clamp)(shaderDiscoveryWorkerThreadPriority, THREAD_PRIORITY_LOWEST, THREAD_PRIORITY_HIGHEST);
			Globals::gShaderDiscoveryFrameJobBudget = (std::clamp)(shaderDiscoveryFrameJobBudget, 1, 65536);
			Globals::gShaderDiscoveryPendingAnalysisLimit = (std::clamp)(shaderDiscoveryPendingAnalysisLimit, 1, 8192);
			Globals::gShaderDiscoveryQueuedShaderLimit = (std::clamp)(shaderDiscoveryQueuedShaderLimit, 1024, 65536);
			Globals::gShaderDiscoveryMinimumSimilarityScore = (std::clamp)(shaderDiscoveryMinimumSimilarityScore, 0.0, 1.0);
			Globals::gShaderDiscoverySimilarityAmbiguityMargin = (std::clamp)(shaderDiscoverySimilarityAmbiguityMargin, 0.0, 1.0);
			//0 disables the cap; anything else is at least 256 so a typo cannot reduce every texture to mush.
			Globals::gShaderResourceMaximumTextureDimension = shaderResourceMaximumTextureDimension <= 0 ? 0u : static_cast<uint32_t>((std::clamp)(shaderResourceMaximumTextureDimension, 256, 16384));
			Globals::gSelectedPreset = selectedPreset;
			Globals::gAutoDetectShaderModels = autoDetectShaderModels;
			Globals::gVertexShaderModel = StringHelper::ShaderModelFromValue(vertexShaderModel, Globals::gVertexShaderModel);
			Globals::gHullShaderModel = StringHelper::ShaderModelFromValue(hullShaderModel, Globals::gHullShaderModel);
			Globals::gDomainShaderModel = StringHelper::ShaderModelFromValue(domainShaderModel, Globals::gDomainShaderModel);
			Globals::gGeometryShaderModel = StringHelper::ShaderModelFromValue(geometryShaderModel, Globals::gGeometryShaderModel);
			Globals::gPixelShaderModel = StringHelper::ShaderModelFromValue(pixelShaderModel, Globals::gPixelShaderModel);
			Globals::gComputeShaderModel = StringHelper::ShaderModelFromValue(computeShaderModel, Globals::gComputeShaderModel);
			Globals::gAmplificationShaderModel = StringHelper::ShaderModelFromValue(amplificationShaderModel, Globals::gAmplificationShaderModel);
			Globals::gMeshShaderModel = StringHelper::ShaderModelFromValue(meshShaderModel, Globals::gMeshShaderModel);
			//read when the compile pool starts; 0 leaves the size to FastShaderCompilation.
			Globals::gFastShaderCompilation = fastShaderCompilation;
			Globals::gShaderCompileWorkerThreads = (std::clamp)(shaderCompileWorkerThreads, 0, 32);

			WriteToLogFile(
				"ShaderInjectorIO->ReadInjectorSettings: parsed injector settings"
				" renderDocEnabled=" +
				std::to_string(Globals::gRenderDocIntegrationEnabled) +
				" renderDocAutoAttach=" + std::to_string(Globals::gRenderDocAutoAttachEnabled) +
				" disableLogs=" + std::to_string(Globals::gDisableLogs) +
				" verboseLog=" + std::to_string(Globals::gVerboseLog) +
				" logModifiedShaderNames=" + std::to_string(Globals::gLogModifiedShaderNames) +
				" performanceTelemetry=" + std::to_string(Globals::gPerformanceTelemetryEnabled) +
				" debugBridge=" + std::to_string(Globals::gDebugBridgeEnabled) +
				" debugViews=" + std::to_string(Globals::gDebugViewsEnabled.load(std::memory_order_acquire)) +
				" discoveryMode=" + std::to_string(static_cast<int>(Globals::gShaderDiscoveryMode)) +
				" discoveryWorkerThreads=" + std::to_string(Globals::gShaderDiscoveryWorkerThreads) +
				" discoveryWorkerThreadPriority=" + std::to_string(Globals::gShaderDiscoveryWorkerThreadPriority) +
				" discoveryFrameJobBudget=" + std::to_string(Globals::gShaderDiscoveryFrameJobBudget) +
				" discoveryPendingAnalysisLimit=" + std::to_string(Globals::gShaderDiscoveryPendingAnalysisLimit) +
				" discoveryQueuedShaderLimit=" + std::to_string(Globals::gShaderDiscoveryQueuedShaderLimit) +
				" discoveryMinimumSimilarityScore=" + std::to_string(Globals::gShaderDiscoveryMinimumSimilarityScore) +
				" discoverySimilarityAmbiguityMargin=" + std::to_string(Globals::gShaderDiscoverySimilarityAmbiguityMargin) +
				" shaderResourceMaximumTextureDimension=" + std::to_string(Globals::gShaderResourceMaximumTextureDimension) +
				" selectedPreset=" + (Globals::gSelectedPreset.empty() ? std::string("(unset)") : Globals::gSelectedPreset) +
				" autoDetectShaderModels=" + std::to_string(Globals::gAutoDetectShaderModels) +
				" fastShaderCompilation=" + std::to_string(Globals::gFastShaderCompilation) +
				" compileWorkerThreads=" + std::to_string(Globals::gShaderCompileWorkerThreads) +
				" vertexShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::VertexShader) +
				" hullShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::HullShader) +
				" domainShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::DomainShader) +
				" geometryShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::GeometryShader) +
				" pixelShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::PixelShader) +
				" computeShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::ComputeShader) +
				" amplificationShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::AmplificationShader) +
				" meshShaderProfile=" + StringHelper::ShaderProfileForType(ShaderTarget::MeshShader));
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->ReadInjectorSettings: failed to parse injector settings");
			return false;
		}

		return true;
	}

	void CreateInjectorSettings()
	{
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		if (FileExists(injectorSettingsPath))
		{
			WriteToLogFileWarning("ShaderInjectorIO->CreateInjectorSettings: injector settings ini already exists!");
			return;
		}

		//write a fresh file from current defaults only when no user file exists.
		ini::IniFile injectorSettingsINI;
		PopulateInjectorSettings(injectorSettingsINI);

		std::ostringstream encodedSettings;
		injectorSettingsINI.encode(encodedSettings);

		if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
		{
			WriteToLogFileError("ShaderInjectorIO->CreateInjectorSettings: failed to write injector settings: " + injectorSettingsPath);
			return;
		}

		WriteToLogFile("ShaderInjectorIO->CreateInjectorSettings: new injector settings created.");
	}

	bool WriteInjectorSettings()
	{
		const std::lock_guard lock(settingsWriteMutex);
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		try
		{
			ini::IniFile injectorSettingsINI;

			//start from the existing file so unrelated sections and keys remain available to other versions.
			if (FileExists(injectorSettingsPath))
				LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			PopulateInjectorSettings(injectorSettingsINI);

			std::ostringstream encodedSettings;
			injectorSettingsINI.encode(encodedSettings);

			if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
			{
				WriteToLogFileError("ShaderInjectorIO->WriteInjectorSettings: failed to write injector settings: " + injectorSettingsPath);
				return false;
			}

			WriteToLogFile("ShaderInjectorIO->WriteInjectorSettings: saved injector settings");
			return true;
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->WriteInjectorSettings: failed to update injector settings");
			return false;
		}
	}

	// Persist just the selected option. Leave unsaved ImGui edits alone and
	// publish the live value only after the file replacement succeeds.
	template<typename T>
	static bool WriteInjectorOption(const char* key, T value, std::atomic<T>& live)
	{
		try
		{
			const std::lock_guard lock(settingsWriteMutex);
			const auto path = GetInjectorSettingsPath();
			ini::IniFile settings;
			std::string text;
			if (FileExists(path))
			{
				if (!ReadTextFile(path, text)) return false;
				settings.decode(text);
			}
			settings[settingsSectionInjector][key] = value;
			const auto staged = path + "." + std::to_string(GetCurrentProcessId()) + ".tmp";
			if (PathExists(staged)) return false;
			if (!WriteTextFile(staged, settings.encode()) || !CommitStagedFile(staged, path))
			{
				DeleteFileIfExists(staged);
				return false;
			}
			live = value;
			return true;
		}
		catch (...)
		{
			return false;
		}
	}

	bool WriteInjectorEnabled(bool enabled)
	{
		return WriteInjectorOption(settingsNameInjectorEnabled, enabled, Globals::gShaderInjectorEnabled);
	}

	bool WriteInjectorMenuKey(int key)
	{
		return WriteInjectorOption(settingsNameOpenMenuKey, key, Globals::keyOpenShaderInjectorGUI);
	}

	bool WriteInjectorMenuPad(int buttons)
	{
		return WriteInjectorOption(settingsNameOpenMenuPad, buttons, Globals::padOpenShaderInjectorGUI);
	}

	bool WriteInjectorToggleKey(int key)
	{
		return WriteInjectorOption(settingsNameToggleInjectorKey, key, Globals::keyToggleShaderInjector);
	}

	bool WriteInjectorInstantTooltips(bool enabled)
	{
		return WriteInjectorOption(settingsNameInstantTooltips, enabled, Globals::gInstantTooltips);
	}

	bool WriteInjectorMenuMode(bool advancedMode)
	{
		const std::lock_guard lock(settingsWriteMutex);
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		try
		{
			ini::IniFile injectorSettingsINI;

			//save only the mode so switching views preserves other settings already stored on disk.
			if (FileExists(injectorSettingsPath))
				LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			const int menuModeValue = static_cast<int>(advancedMode);

			injectorSettingsINI[settingsSectionInjector][settingsNameMenuMode] = menuModeValue;

			std::ostringstream encodedSettings;
			injectorSettingsINI.encode(encodedSettings);

			if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
			{
				WriteToLogFileError("ShaderInjectorIO->WriteInjectorMenuMode: failed to write injector settings: " + injectorSettingsPath);
				return false;
			}

			WriteToLogFile("ShaderInjectorIO->WriteInjectorMenuMode: saved menuMode=" + std::to_string(menuModeValue));
			return true;
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->WriteInjectorMenuMode: failed to update injector settings");
			return false;
		}
	}

	bool WriteInjectorMenuScale(float menuScale)
	{
		const std::lock_guard lock(settingsWriteMutex);
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		try
		{
			ini::IniFile injectorSettingsINI;

			if (FileExists(injectorSettingsPath))
				LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			//clamp the UI value before saving so the next startup reads a supported scale.
			const float clampedMenuScale = (std::clamp)(menuScale, 0.5f, 4.0f);
			injectorSettingsINI[settingsSectionInjector][settingsNameMenuScale] = static_cast<double>(clampedMenuScale);

			std::ostringstream encodedSettings;
			injectorSettingsINI.encode(encodedSettings);

			if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
			{
				WriteToLogFileError("ShaderInjectorIO->WriteInjectorMenuScale: failed to write injector settings: " + injectorSettingsPath);
				return false;
			}

			WriteToLogFile("ShaderInjectorIO->WriteInjectorMenuScale: saved menuScale=" + std::to_string(clampedMenuScale));
			return true;
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->WriteInjectorMenuScale: failed to update injector settings");
			return false;
		}
	}

	bool WriteInjectorFastShaderCompilation(bool enabled)
	{
		const std::lock_guard lock(settingsWriteMutex);
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		try
		{
			ini::IniFile injectorSettingsINI;

			//save only this option so settings the user has not saved stay as they are on disk.
			if (FileExists(injectorSettingsPath))
				LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			injectorSettingsINI[settingsSectionShaderCompiler][settingsNameFastShaderCompilation] = enabled;

			std::ostringstream encodedSettings;
			injectorSettingsINI.encode(encodedSettings);

			if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
			{
				WriteToLogFileError("ShaderInjectorIO->WriteInjectorFastShaderCompilation: failed to write injector settings: " + injectorSettingsPath);
				return false;
			}

			WriteToLogFile("ShaderInjectorIO->WriteInjectorFastShaderCompilation: saved fastShaderCompilation=" + std::to_string(enabled));
			return true;
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->WriteInjectorFastShaderCompilation: failed to update injector settings");
			return false;
		}
	}

	bool WriteInjectorSelectedPreset(const std::string& selectedPreset)
	{
		const std::lock_guard lock(settingsWriteMutex);
		const std::string injectorSettingsPath = GetInjectorSettingsPath();

		try
		{
			ini::IniFile injectorSettingsINI;

			//save only the preset so a selection never rewrites settings the user has not saved.
			if (FileExists(injectorSettingsPath))
				LoadInjectorSettings(injectorSettingsINI, injectorSettingsPath);

			injectorSettingsINI[settingsSectionShaderConfiguration][settingsNameSelectedPreset] = selectedPreset;

			std::ostringstream encodedSettings;
			injectorSettingsINI.encode(encodedSettings);

			if (!WriteTextFile(injectorSettingsPath, encodedSettings.str()))
			{
				WriteToLogFileError("ShaderInjectorIO->WriteInjectorSelectedPreset: failed to write injector settings: " + injectorSettingsPath);
				return false;
			}

			WriteToLogFile("ShaderInjectorIO->WriteInjectorSelectedPreset: saved selectedPreset=" + selectedPreset);
			return true;
		}
		catch (...)
		{
			WriteToLogFileError("ShaderInjectorIO->WriteInjectorSelectedPreset: failed to update injector settings");
			return false;
		}
	}
} //namespace ShaderInjectorIO

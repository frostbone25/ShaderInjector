//Globals.cpp
#include <windows.h>
#include <cstdio>
#include <vector>

//3RD Party
#include "MinHook.h"

//custom
#include "dsound_proxy.h"
#include "HookD3D12.h"
#include "Globals.h"

namespace Globals
{
	//handle to our DLL module
	HMODULE mainModule = nullptr;

	//main game window handle
	HWND mainWindow = nullptr;

	//key to open/close the ImGui menu
	std::atomic<int> keyOpenShaderInjectorGUI = VK_INSERT;
	std::atomic<int> padOpenShaderInjectorGUI = 0;

	//key to enable/disable shader injection
	std::atomic<int> keyToggleShaderInjector = VK_DELETE;

	bool gShowShaderInjectorGUI = true;
	bool gShaderInjectorAdvancedMode = false;
	std::string gSelectedPreset = selectedPresetInjectorDefault;

	std::atomic<bool> gShaderInjectorEnabled = true;
	std::atomic<bool> gShaderPatchesEnabled = true;
	bool gRenderDocIntegrationEnabled = false;
	bool gRenderDocAutoAttachEnabled = false;
	bool gPerformanceTelemetryEnabled = false;
	bool gDebugBridgeEnabled = false;
	std::atomic<bool> gDebugViewsEnabled = false;
	std::atomic<bool> gDebugBoundaryDrain = false;
	bool gDisableLogs = false;
	bool gVerboseLog = true;
	bool gLogModifiedShaderNames = true;
	bool gAutoDetectShaderModels = true;
	bool gFastShaderCompilation = false;
	int gShaderCompileWorkerThreads = 0;

	float gShaderInjectorGUIScale = 1.0f;
	std::atomic<bool> gInstantTooltips = true;

	ShaderDiscoveryMode gShaderDiscoveryMode = ShaderDiscoveryMode::HashLookup;
	int gShaderDiscoveryWorkerThreads = 0;
	int gShaderDiscoveryWorkerThreadPriority = THREAD_PRIORITY_BELOW_NORMAL;
	int gShaderDiscoveryFrameJobBudget = 8192;
	int gShaderDiscoveryPendingAnalysisLimit = 64;
	int gShaderDiscoveryQueuedShaderLimit = 8192;
	double gShaderDiscoveryMinimumSimilarityScore = 0.90;
	double gShaderDiscoverySimilarityAmbiguityMargin = 0.02;
	uint32_t gShaderResourceMaximumTextureDimension = 8192;

	std::vector<uint8_t> nullPixelShaderBlob;
	std::vector<uint8_t> markerPixelShaderBlob;
	std::vector<uint8_t> markerComputeShaderBlob;
} //namespace Globals

#pragma once
#include "Enum/ShaderDiscoveryMode.h"
#include "Enum/ShaderModel.h"

#include <windows.h>
#include <atomic>
#include <string>
#include <vector>

namespace Globals
{
	//Handle to our DLL module
	extern HMODULE mainModule;

	//Main game window handle
	extern HWND mainWindow;

	//Key to open/close the ImGui menu (INSERT by default)
	extern std::atomic<int> keyOpenShaderInjectorGUI;
	extern std::atomic<int> padOpenShaderInjectorGUI;

	//Key to enable/disable shader injection (DELETE by default)
	extern std::atomic<int> keyToggleShaderInjector;

	//Shared runtime state. These must be extern rather than static so every translation unit
	//observes the settings loaded from ShaderInjector.ini instead of keeping its own copy.
	extern bool gShowShaderInjectorGUI;
	//basic mode keeps the menu focused on shader configuration; advanced mode exposes every control.
	extern bool gShaderInjectorAdvancedMode;

	//[ShaderConfiguration] SelectedPreset: the name of the preset the user last selected, or
	//selectedPresetInjectorDefault for the preset the catalog marks as the injector default. Empty means an
	//older ShaderInjector.ini without the key: startup keeps the catalog's active preset, then fills this in.
	inline constexpr const char* selectedPresetInjectorDefault = "Default";
	extern std::string gSelectedPreset;

	extern std::atomic<bool> gShaderInjectorEnabled;
	extern std::atomic<bool> gShaderPatchesEnabled;
	extern bool gRenderDocIntegrationEnabled;
	extern bool gRenderDocAutoAttachEnabled;

	//High-frequency counters and five-second performance reports. Disabled by
	//default unless explicitly requested for profiling.
	extern bool gPerformanceTelemetryEnabled;

	//Local named-pipe debug bridge used by the MCP server in Tools/mcp. Off by default.
	extern bool gDebugBridgeEnabled;

	//[DebugViews] Enabled: shows the Debug Views texture preview and registers every RTV it may need to resolve.
	//Off by default; read by CreateRenderTargetView hooks on game threads, hence atomic.
	extern std::atomic<bool> gDebugViewsEnabled;

	//diagnostic experiment (debug bridge only, never saved): force a full GPU drain at the start of every
	//render-pass injection boundary to test whether boundaries already serialize the GPU.
	extern std::atomic<bool> gDebugBoundaryDrain;

	//Logging controls. Informational messages can be disabled independently
	//from errors, warnings, and successful operation messages.
	extern bool gDisableLogs;
	extern bool gVerboseLog;

	//List loaded package names during database refresh, independently of VerboseLog.
	extern bool gLogModifiedShaderNames;

	//When enabled, compiler profiles follow the dominant shader model observed
	//in original game PSOs. The per-stage values below remain manual fallbacks.
	extern bool gAutoDetectShaderModels;

	//Off: two shader compile workers, so the game keeps its CPU cores. On: the pool is sized from the
	//CPU and free memory (ModifiedShader::GetCompileWorkerCount) and big batches finish sooner.
	extern bool gFastShaderCompilation;

	//A positive value sets the number of compile workers and overrides gFastShaderCompilation.
	extern int gShaderCompileWorkerThreads;

	//Overlay scale. The overlay is drawn inside the game's swapchain at a fixed pixel size, so it
	//does not follow Windows display scaling and gets harder to read as display resolution rises.
	//1.0 is the original size, 2.0 is comfortable at 4K. Applied once during ImGui setup.
	extern float gShaderInjectorGUIScale;

	//On: menu tooltips show as soon as the mouse is over an item. Off: ImGui's default hover delay.
	extern std::atomic<bool> gInstantTooltips;

	//HLSL compiler targets used for newly generated templates and every
	//subsequent shader recompile. Shader Model 5 targets produce DXBC through
	//D3DCompiler; Shader Model 6 targets produce DXIL through DXC.
	inline ShaderModel gVertexShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gHullShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gDomainShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gGeometryShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gPixelShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gComputeShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gAmplificationShaderModel = ShaderModel::ShaderModel6_6;
	inline ShaderModel gMeshShaderModel = ShaderModel::ShaderModel6_6;

	//Shader discovery tuning. WorkerThreads = 0 means automatic half-core scaling.
	extern ShaderDiscoveryMode gShaderDiscoveryMode;
	extern int gShaderDiscoveryWorkerThreads;
	extern int gShaderDiscoveryWorkerThreadPriority;
	extern int gShaderDiscoveryFrameJobBudget;
	extern int gShaderDiscoveryPendingAnalysisLimit;
	extern int gShaderDiscoveryQueuedShaderLimit;
	extern double gShaderDiscoveryMinimumSimilarityScore;
	extern double gShaderDiscoverySimilarityAmbiguityMargin;
	//imported DDS textures larger than this (largest extent, pixels) load without their leading mips; 0 = no cap.
	extern uint32_t gShaderResourceMaximumTextureDimension;

	extern std::vector<uint8_t> nullPixelShaderBlob;
	extern std::vector<uint8_t> markerPixelShaderBlob;
	extern std::vector<uint8_t> markerComputeShaderBlob;
} //namespace Globals

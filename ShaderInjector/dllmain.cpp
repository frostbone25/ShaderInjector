#include <windows.h>

#include "MinHook.h"
#include "Integration/reLink/sdk/DualMode.hpp"
#include "Integration/reLink/Settings.hpp"

#include "Globals.h"
#include "HookD3D12.h"
#include "Hooks.h"
#include "dsound_proxy.h"
#include "IO/ShaderInjectorIO.h"
#include "StringHelper.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "ShaderTarget/DatabaseShaderTargets.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "ShaderInjectorVersion.h"
#include "ShaderInjectorInternalResources.h"
#include "ShaderPatch/ShaderPatchCache.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "DebugBridge/DebugBridge.h"

//dllmain starts this worker so hook setup can wait for the game without holding the loader lock.
static DWORD WINAPI OnAttachDLL(LPVOID)
{
	//load the real sound library first so forwarded exports are ready during setup.
	LoadRealDsoundDll();

	//keep the previous run's log available when startup fails or the game crashes.
	ShaderInjectorIO::RotateLogFiles();

	//read settings before initializing the optional RenderDoc bridge.
	//unless AutoAttach is explicitly enabled, initialization only detects an already injected RenderDoc module.
	ShaderInjectorIO::ReadInjectorSettings();
	ShaderInjectorIO::WriteToLogFile("dllmain->OnAttachDLL: Shader Injector version " + std::string(SHADER_INJECTOR_VERSION_STRING));

	RenderDocIntegration::Initialize();

	//the bridge only reads published state, so it can listen before the game creates a device.
	if (Globals::gDebugBridgeEnabled)
		DebugBridge::Start();

	//capture device and pipeline creation before package loading can miss the game's startup work.
	//Present and draw injection remain gated until all injector resources are ready.
	MH_STATUS minHookStatus = MH_Initialize();

	if (minHookStatus != MH_OK)
	{
		ShaderInjectorIO::WriteToLogFileError(StringHelper::Format("dllmain->OnAttachDLL: MH_Initialize failed: %s", MH_StatusToString(minHookStatus)));
		return 0;
	}

	ShaderInjectorIO::WriteToLogFile("dllmain->OnAttachDLL: MinHook initialized.");

	Hooks::PrepareSwapChainCapture();

	HMODULE d3d12Module = GetModuleHandleA("d3d12.dll");

	if (!d3d12Module)
		d3d12Module = LoadLibraryW(L"d3d12.dll");

	if (!d3d12Module)
	{
		ShaderInjectorIO::WriteToLogFileError("dllmain->OnAttachDLL: d3d12.dll handle not found!");
		return 0;
	}

	HookD3D12::InstallD3D12CreateDeviceHook(d3d12Module);
	Hooks::Initialize();

	//prepare the injector's folders, settings files, and bundled shader sources.
	ShaderInjectorIO::Initialize();

	//record machine, executable, and display details for diagnosing startup issues.
	ShaderInjectorIO::LogProcessAndSystemInfo();

	//dependency tracing runs on this startup worker before cached variants are read or rendering is enabled.
	DatabaseShaderConfigurations::PrepareStartupConfiguration();

	//load shader packages before matching targets against game pipelines.
	DatabaseModifiedShaders::RefreshModifiedShaders();

	//warm-cache games can bind pipelines immediately after hook installation.
	//publish targets now so those first binds have the strongest saved identity available.
	HookD3D12::RefreshLoadedShaderTargets();

	//load the graph definitions before a hooked draw can trigger an injected pass.
	DatabaseRenderPasses::RefreshRenderPasses();

	//compiled blobs are a cache that otherwise grows forever on disk; runs once, in the background.
	ShaderInjectorIO::PruneStaleCompiledBlobsAsync();

	ShaderInjectorIO::WriteToLogFile("dllmain->OnAttachDLL: startup worker initialized.");

	//prepare internal marker/null shaders before the captured pipelines can receive an injected replacement.
	ShaderInjectorInternalResources::Initialize();

	//replay early captures against the loaded package index, then allow shader application.
	HookD3D12::SetRuntimeReady(true);

	ShaderInjectorIO::WriteToLogFile("dllmain->OnAttachDLL: hook initialization complete.");

	return 0;
}

static bool StartInjector()
{
	HANDLE thread = CreateThread(nullptr, 0, OnAttachDLL, nullptr, 0, nullptr);
	if (!thread) return false;
	CloseHandle(thread);
	return true;
}

// The executable already started this copy. Attach only the settings page.
extern "C" __declspec(dllexport) int RF_Attach(const RF_DualHost* host) noexcept
{
	static std::atomic_flag attached = ATOMIC_FLAG_INIT;
	if (!RF_IsStandalone(Globals::mainModule) || !host || host->size < sizeof(*host) ||
		host->version != RF_DUAL_V1 || !host->module || host->module == Globals::mainModule ||
		host->archives || !host->registerPage || attached.test_and_set()) return 0;
	try
	{
		if (ShaderInjectorSettings::Register(host)) return 1;
	}
	catch (...) {}
	attached.clear();
	return 0;
}

extern "C" __declspec(dllexport) int RF_StartDual(const RF_DualHost* host) noexcept
{
	return rf::StartDual(host, Globals::mainModule, [host] {
		ShaderInjectorSettings::Register(host);
		return StartInjector();
	});
}

//keep dll entry work small; the worker handles setup after the loader lock is released.
BOOL APIENTRY DllMain(HMODULE dllModule, DWORD callReason, LPVOID)
{
	switch (callReason)
	{
	case DLL_PROCESS_ATTACH:
		DisableThreadLibraryCalls(dllModule);
		Globals::mainModule = dllModule;

		// A managed copy waits for RF_StartDual, outside the loader lock.
		if (RF_IsStandalone(dllModule) && !StartInjector())
			return FALSE;
		break;

	case DLL_PROCESS_DETACH:
		HookD3D12::NotifyProcessDetaching();
		RenderPassResourceRegistry::NotifyProcessDetaching();
		//a clean exit is the shader patch cache's only save point; a crash keeps the previous file.
		ShaderPatchCache::Save();
		DebugBridge::Stop();
		ShaderInjectorIO::FlushLogFile();
		//release the proxy and remove hooks while the process detaches.
		FreeRealDsoundDll();
		MH_DisableHook(MH_ALL_HOOKS);
		MH_RemoveHook(MH_ALL_HOOKS);
		MH_Uninitialize();
		break;
	}

	return TRUE;
}

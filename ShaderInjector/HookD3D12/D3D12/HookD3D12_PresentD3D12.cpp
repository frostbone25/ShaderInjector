
#include "HookD3D12RuntimeState.h"
#include "../HookD3D12.h"
#include "../HookD3D12DeviceLifecycle.h"
#include "../OverlayInitializationScope.h"
#include "FPSCounter.h"
#include "Globals.h"
#include "GUI/ShaderInjectorGUI.h"
#include "Input/HookInput.h"
#include "Integration/reLink/Settings.hpp"
#include "IO/ShaderInjectorIO.h"
#include "Performance/PerformanceMetrics.h"
#include "Performance/RenderPassGPUProfiler.h"
#include "Performance/SessionDiagnostics.h"
#include "Performance/VideoMemoryMonitor.h"
#include "DebugBridge/DebugBridge.h"
#include "DebugView/DebugTextureCapture.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderPass/RenderPassRuntime.h"
#include "StringHelper.h"

#include "imgui.h"
#include "imgui_impl_dx12.h"
#include "imgui_impl_win32.h"
#include <vector>

namespace HookD3D12
{
	namespace
	{
		//ImGui's font atlas pages plus the Debug section's preview descriptor ring.
		constexpr UINT overlayDescriptorCapacity = 80;
		std::vector<UINT> overlayFreeDescriptors;
		HWND overlayWindow = nullptr;
		uint64_t overlayDescriptorHeapGeneration = 0;

		void AllocateOverlayDescriptor(ImGui_ImplDX12_InitInfo* info, D3D12_CPU_DESCRIPTOR_HANDLE* cpu, D3D12_GPU_DESCRIPTOR_HANDLE* gpu)
		{
			//ImGui 1.92 allocates one descriptor per texture; the capacity covers its font atlas pages.
			UINT index = 0;
			if (overlayFreeDescriptors.empty())
				ShaderInjectorIO::WriteToLogFileError("HookD3D12->AllocateOverlayDescriptor: ImGui descriptor heap exhausted");
			else
			{
				index = overlayFreeDescriptors.back();
				overlayFreeDescriptors.pop_back();
			}
			const UINT stride = info->Device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
			*cpu = info->SrvDescriptorHeap->GetCPUDescriptorHandleForHeapStart();
			*gpu = info->SrvDescriptorHeap->GetGPUDescriptorHandleForHeapStart();
			cpu->ptr += SIZE_T(index) * stride;
			gpu->ptr += UINT64(index) * stride;
		}

		//the per-draw descriptor copies into the game's shader-visible heaps cost the render threads several ms per
		//frame. Only render passes and the binding inspector read what they track, so tracking stops while the injector
		//is off or no pass can run (Performance, Vanilla); resuming invalidates what went untracked.
		void UpdateDescriptorTrackingPause()
		{
			const bool runtimeReady = gRuntimeReady.load(std::memory_order_acquire);
			const bool injectorDisabled = runtimeReady && !Globals::gShaderInjectorEnabled.load(std::memory_order_acquire);
			const bool pauseDescriptorTracking = injectorDisabled || (runtimeReady && !RenderPassRuntime::AreGameDescriptorsRead());
			const bool wasPaused = RenderPassResourceRegistry::IsShaderVisibleDescriptorTrackingPaused();
			const ULONGLONG resumeStartTick = GetTickCount64();

			//holds back recordings only while the injector is off: replaced shaders need no tracked descriptors.
			if (injectorDisabled)
				gDescriptorTrackingResumed.store(false, std::memory_order_release);

			const size_t invalidatedHeapCount = RenderPassResourceRegistry::SetShaderVisibleDescriptorTrackingPaused(pauseDescriptorTracking);

			if (!injectorDisabled)
				gDescriptorTrackingResumed.store(true, std::memory_order_release);

			if (pauseDescriptorTracking && !wasPaused)
			{
				const char* reason = "no render pass reads game descriptors";
				if (injectorDisabled)
					reason = "injector disabled";
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format("HookD3D12->Present: shader-visible descriptor tracking paused (%s)", reason));
			}
			else if (!pauseDescriptorTracking && (wasPaused || invalidatedHeapCount))
			{
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
					"HookD3D12->Present: shader-visible descriptor tracking resumed, invalidated %llu heap(s) in %llu ms",
					static_cast<unsigned long long>(invalidatedHeapCount),
					static_cast<unsigned long long>(GetTickCount64() - resumeStartTick)));
			}
		}

		void FreeOverlayDescriptor(ImGui_ImplDX12_InitInfo* info, D3D12_CPU_DESCRIPTOR_HANDLE cpu, D3D12_GPU_DESCRIPTOR_HANDLE gpu)
		{
			const UINT stride = info->Device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
			const SIZE_T cpuOffset = cpu.ptr - info->SrvDescriptorHeap->GetCPUDescriptorHandleForHeapStart().ptr;
			const UINT64 gpuOffset = gpu.ptr - info->SrvDescriptorHeap->GetGPUDescriptorHandleForHeapStart().ptr;
			if (cpuOffset % stride || cpuOffset != gpuOffset || cpuOffset / stride >= overlayDescriptorCapacity) return;
			overlayFreeDescriptors.push_back(static_cast<UINT>(cpuOffset / stride));
		}
	} //namespace

	bool AllocateOverlayShaderResourceDescriptor(D3D12_CPU_DESCRIPTOR_HANDLE& outCpu, D3D12_GPU_DESCRIPTOR_HANDLE& outGpu)
	{
		//Present thread only, like ImGui's own allocations from the same free list.
		if (!gHeapSRV || !gDevice || overlayFreeDescriptors.empty())
			return false;

		const UINT index = overlayFreeDescriptors.back();
		overlayFreeDescriptors.pop_back();
		const UINT stride = gDevice->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
		outCpu = gHeapSRV->GetCPUDescriptorHandleForHeapStart();
		outGpu = gHeapSRV->GetGPUDescriptorHandleForHeapStart();
		outCpu.ptr += SIZE_T(index) * stride;
		outGpu.ptr += UINT64(index) * stride;
		return true;
	}

	uint64_t GetOverlayDescriptorHeapGeneration()
	{
		return overlayDescriptorHeapGeneration;
	}

	static HRESULT HandlePresentD3D12(
		IDXGISwapChain3* pSwapChain,
		UINT SyncInterval,
		UINT Flags,
		const DXGI_PRESENT_PARAMETERS* pParams,
		bool usePresent1,
		FunctionPresentD3D12 presentOverride = nullptr,
		FunctionPresent1D3D12 present1Override = nullptr)
	{
		PerformanceMetrics::ScopedTimer presentTimer(PerformanceMetrics::Timing::PresentHookTotal);
		FPSCounter::UpdateFPSCounter();

		if ((Flags & DXGI_PRESENT_TEST) == 0)
			SessionDiagnostics::RecordPresent();

		if (PerformanceMetrics::RecordPresentAndMaybeLog())
		{
			RenderPassRuntime::LogPerformanceSnapshot();
			SessionDiagnostics::LogReport();
		}

		if (usePresent1)
		{
			if (!gLoggedPresent1Hook)
			{
				ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: Present1 hook active");
				gLoggedPresent1Hook = true;
			}
		}
		else if (!gLoggedPresentHook)
		{
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: Present hook active");
			gLoggedPresentHook = true;
		}

		auto CallOriginalPresent = [&]() -> HRESULT
		{
			HRESULT presentResult = E_FAIL;

			FunctionPresentD3D12 present = Original_PresentD3D12;
			FunctionPresent1D3D12 present1 = Original_Present1D3D12;

			if (presentOverride)
				present = presentOverride;

			if (present1Override)
				present1 = present1Override;

			if (usePresent1 && present1)
				presentResult = present1(pSwapChain, SyncInterval, Flags, pParams);
			else if (present)
				presentResult = present(pSwapChain, SyncInterval, Flags);

			if (FAILED(presentResult))
			{
				const char* operation = "Present";

				if (usePresent1)
					operation = "Present1";

				LogOverlayDeviceFailure(operation, presentResult);

				if (gDevice)
					NotifyDeviceRemoved(gDevice, gDevice->GetDeviceRemovedReason());
			}

			return presentResult;
		};

		if ((Flags & DXGI_PRESENT_TEST) != 0)
			return CallOriginalPresent();

		PollDeviceRemovals();
		//first: the runtime publishes the timing boundary of the frame the profiler picks here.
		RenderPassGPUProfiler::AdvanceFrame();
		RenderPassRuntime::AdvanceFrame();
		DebugTextureCapture::AdvanceFrame();

		//ExecuteCommandLists records the most recently submitted direct queue. The queue
		//immediately preceding Present is the safest fallback when the swap chain was
		//created before this DLL installed its hooks.
		AdoptMostRecentDirectCommandQueue(pSwapChain);

		if (gDevice && !IsOverlayDeviceAvailable())
			return CallOriginalPresent();

		if (!gCommandQueue)
		{
			//DebugLog("[HookD3D12] CommandQueue not yet captured, skipping frame");

			if (!gDevice)
			{
				pSwapChain->GetDevice(__uuidof(ID3D12Device), (void**)&gDevice);
			}

			return CallOriginalPresent();
		}

		//IMPORTANT NOTE: it appears that when first starting the application gInitialized is false
		//if (gInitialized)
		//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: gInitialized = TRUE");
		//else
		//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: gInitialized = FALSE");

		DXGI_SWAP_CHAIN_DESC startupSwapChainDesc = {};

		if (!gInitialized && !IsSwapChainReadyForOverlayInitialization(pSwapChain, startupSwapChainDesc))
			return CallOriginalPresent();

		//IMPORTANT NOTE: we do hit this point after x amount of startup frames where we continue with initalization
		//MessageBoxA(nullptr, "Hook_Present1D3D12: startup frames beyond 300, continuing", "Shader Injector", MB_OK);

		{
			PerformanceMetrics::ScopedTimer maintenanceTimer(PerformanceMetrics::Timing::PresentShaderMaintenance, 16);

			//publish before ProcessPendingRebuilds: it can release retired PSOs whose fences completed, and a
			//PSO retired since the last present must be gone from the map hooks read before that can happen.
			PublishPipelineStateOverridesIfDirty();

			{
				PerformanceMetrics::ScopedTimer rebuildTimer(PerformanceMetrics::Timing::ProcessPendingRebuilds);
				ProcessPendingRebuilds();
			}

			{
				PerformanceMetrics::ScopedTimer applyTimer(PerformanceMetrics::Timing::ApplyShaderTargetPSOs);
				ApplyShaderTargetPSOs();
			}

			//captured PSOs the game released: marked here, then published out of the override map below.
			ReclaimReleasedCapturedPipelines();

			//publish what ApplyShaderTargetPSOs built this frame (it can return early without rebuilding).
			PublishPipelineStateOverridesIfDirty();

			//starts the background descriptor-metadata collector on first call; no per-frame work.
			RenderPassResourceRegistry::CollectDescriptorMetadata();

			UpdateDescriptorTrackingPause();

			//VRAM budget vs usage (twice per second): over budget is the main cause of order-of-magnitude
			//frame-time regressions late in a session.
			VideoMemoryMonitor::Update(gDevice);
		}

		//debug-bridge requests that must run on the present thread (state the hooks also touch).
		DebugBridge::ProcessPresentThreadTasks();
		//a request can publish passes; track descriptors again before the game records the next frame.
		UpdateDescriptorTrackingPause();

		if (gOverlayRenderingDisabled)
		{
			rf::ImGuiOverlay::Ready(false);
			ShaderInjectorSettings::ProcessShortcutWithoutOverlay();
			return CallOriginalPresent();
		}

		//the first present creates overlay resources after the game has supplied a swap chain.
		if (!gInitialized)
		{
			OverlayInitializationScope initializationScope;
			//IMPORTANT NOTE: this seems to pass fortunately, it doesn't fail
			if (!gDevice && FAILED(pSwapChain->GetDevice(__uuidof(ID3D12Device), (void**)&gDevice)))
			{
				ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12->HandlePresentD3D12: GetDevice fail");
				return CallOriginalPresent();
			}

			//only swap-chain assets are created here; device interfaces and fences were prepared earlier.
			if (!AdoptOverlayDeviceResources(gDevice))
				return CallOriginalPresent();

			//Swap Chain description
			DXGI_SWAP_CHAIN_DESC desc = startupSwapChainDesc;

			if (!desc.OutputWindow)
				pSwapChain->GetDesc(&desc);

			gBufferCount = desc.BufferCount;

			//Create descriptor heaps
			D3D12_DESCRIPTOR_HEAP_DESC heapDesc = {};
			heapDesc.Type = D3D12_DESCRIPTOR_HEAP_TYPE_RTV;
			heapDesc.NumDescriptors = gBufferCount;

			//IMPORTANT NOTE: this seems to pass fortunately, it doesn't fail
			if (FAILED(gDevice->CreateDescriptorHeap(&heapDesc, IID_PPV_ARGS(&gHeapRTV))))
			{
				ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12->HandlePresentD3D12: CreateDescriptorHeap RTV fail");
				return CallOriginalPresent();
			}

			heapDesc.Type = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
			heapDesc.NumDescriptors = overlayDescriptorCapacity;
			heapDesc.Flags = D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;

			//IMPORTANT NOTE: this seems to pass fortunately, it doesn't fail
			if (FAILED(gDevice->CreateDescriptorHeap(&heapDesc, IID_PPV_ARGS(&gHeapSRV))))
			{
				ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12->HandlePresentD3D12: CreateDescriptorHeap SRV fail");
				return CallOriginalPresent();
			}
			++overlayDescriptorHeapGeneration;

			//Allocate frame contexts
			gFrameContexts = new FrameContext[gBufferCount];
			ZeroMemory(gFrameContexts, sizeof(FrameContext) * gBufferCount);

			//Create a command allocator for each overlay drawing that can be in flight
			//IMPORTANT NOTE: this seems to pass fortunately, it doesn't fail
			for (OverlayDrawSlot& drawSlot : gOverlayDrawSlots)
			{
				if (!drawSlot.commandAllocator && FAILED(gDevice->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&drawSlot.commandAllocator))))
				{
					ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12->HandlePresentD3D12: CreateCommandAllocator fail");
					return CallOriginalPresent();
				}
			}

			//each swap-chain back buffer needs its own render-target view for overlay drawing.
			const UINT renderTargetDescriptorSize = gDevice->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
			D3D12_CPU_DESCRIPTOR_HANDLE renderTargetHandle = gHeapRTV->GetCPUDescriptorHandleForHeapStart();

			for (UINT bufferIndex = 0; bufferIndex < gBufferCount; ++bufferIndex)
			{
				ID3D12Resource* backBuffer = nullptr;
				const HRESULT bufferResult = pSwapChain->GetBuffer(bufferIndex, IID_PPV_ARGS(&backBuffer));

				//a buffer may be unavailable while the game is rebuilding its swap chain.
				if (FAILED(bufferResult))
					continue;

				gDevice->CreateRenderTargetView(backBuffer, nullptr, renderTargetHandle);
				gFrameContexts[bufferIndex].renderTargetResource = backBuffer;
				gFrameContexts[bufferIndex].renderTargetViewHandle = renderTargetHandle;
				renderTargetHandle.ptr += renderTargetDescriptorSize;
			}

			//ImGui setup
			//NOTE: we did a test to see if the context of imgui is the same as the one later when we actually draw. it seems that it is infact the same
			ImGui::CreateContext();
			ImGuiIO& io = ImGui::GetIO();
			io.IniFilename = ShaderInjectorIO::imguiSettingsName;

			//as in the ImGui 1.92 examples: load a TTF without a fixed size so it is rebaked for
			//FontSizeBase * FontScaleMain * FontScaleDpi; without one, ImGui picks its embedded default.
			wchar_t windowsDirectory[MAX_PATH]{};
			if (GetWindowsDirectoryW(windowsDirectory, MAX_PATH))
			{
				const std::string fontPath = ShaderInjectorIO::JoinPath(StringHelper::WideToUtf8(windowsDirectory), "Fonts/segoeui.ttf");
				if (ShaderInjectorIO::FileExists(fontPath))
					io.Fonts->AddFontFromFileTTF(fontPath.c_str());
			}

			io.ConfigFlags |= ImGuiConfigFlags_NavEnableKeyboard;
			ImGui::StyleColorsDark();
			overlayWindow = desc.OutputWindow;
			overlayFreeDescriptors.clear();
			for (UINT index = overlayDescriptorCapacity; index > 0; --index) overlayFreeDescriptors.push_back(index - 1);

			if (!ImGui_ImplWin32_Init(desc.OutputWindow))
			{
				ShaderInjectorIO::WriteToLogFileError("HookD3D12->HandlePresentD3D12: ImGui Win32 backend initialization failed; overlay disabled");
				ImGui::DestroyContext();
				gOverlayRenderingDisabled = true;
				return CallOriginalPresent();
			}

			ImGui_ImplDX12_InitInfo imguiInitialization;
			imguiInitialization.Device = gDevice;
			imguiInitialization.CommandQueue = gCommandQueue;
			//ImGui moves to its next set of buffers with every drawing, as the slots do, so both are free at the same time.
			imguiInitialization.NumFramesInFlight = static_cast<int>(overlayDrawSlotCount);
			imguiInitialization.RTVFormat = desc.BufferDesc.Format;
			imguiInitialization.SrvDescriptorHeap = gHeapSRV;
			imguiInitialization.SrvDescriptorAllocFn = AllocateOverlayDescriptor;
			imguiInitialization.SrvDescriptorFreeFn = FreeOverlayDescriptor;
			const bool imguiDX12Initialized = ImGui_ImplDX12_Init(&imguiInitialization);

			if (!imguiDX12Initialized)
			{
				ShaderInjectorIO::WriteToLogFileError("HookD3D12->HandlePresentD3D12: ImGui D3D12 backend initialization failed; overlay disabled");
				ImGui_ImplWin32_Shutdown();
				ImGui::DestroyContext();
				gOverlayRenderingDisabled = true;
				return CallOriginalPresent();
			}

			//IMPORTANT NOTE: this seems to pass fortunately, it doesn't fail
			//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: ImGui initialized");

			HookInput::Initialize(desc.OutputWindow);

			GatherPipelineInfo(pSwapChain);
			InstallPipelineHooks();

			//Hook CommandQueue and Fence are already captured by minhook
			gInitialized = true;

			if (!gOverlayInitializedTick)
				gOverlayInitializedTick = GetTickCount64();

			if (!gLoggedOverlayInitialized)
			{
				ShaderInjectorIO::WriteToLogFile("HookD3D12->HandlePresentD3D12: Overlay initialized from present path");
				gLoggedOverlayInitialized = true;
			}
		}

		InstallCommandListHooks();
		InstallDeferredRenderPassHooks(gDevice);
		RenderDocIntegration::PollCaptureStatus();

		//a fullscreen debug preview keeps the overlay drawing while the menu itself is hidden.
		const bool fullscreenDebugPreview = DebugTextureCapture::IsFullscreen();

		rf::ImGuiOverlay::Ready(!gShutdown && overlayWindow && Globals::mainWindow == overlayWindow);
		ShaderInjectorSettings::ProcessShortcut();
		const bool fromMenu = rf::ImGuiOverlay::Requested();
		if ((!fromMenu && !Globals::gShowShaderInjectorGUI && !fullscreenDebugPreview) || gOverlayRenderingDisabled)
			return CallOriginalPresent();

		if (gOverlayInitializedTick && GetTickCount64() - gOverlayInitializedTick < 5000)
		{
			if (!gLoggedStartupMenuDelay)
			{
				ShaderInjectorIO::WriteToLogFile("HookD3D12->HandlePresentD3D12: delaying startup menu render until overlay is stable");
				gLoggedStartupMenuDelay = true;
			}

			return CallOriginalPresent();
		}

		//Protect only the first overlay submission from overlapping an active PSO creation call.
		//Once the overlay has submitted successfully, normal runtime pipeline creation must not
		//make the menu disappear or wait for the broader shader-rebuild quiet period.
		if (gOverlaySubmissionCount == 0 &&
			gActivePipelineActivityCount.load(std::memory_order_acquire) != 0)
		{
			if (!gLoggedOverlayPipelineActivityDelay)
			{
				ShaderInjectorIO::WriteToLogFile(StringHelper::Format(
					"HookD3D12->HandlePresentD3D12: active game pipeline call; delaying first overlay GPU submission activePipelineCalls=%u",
					static_cast<unsigned int>(gActivePipelineActivityCount.load(std::memory_order_acquire))));

				gLoggedOverlayPipelineActivityDelay = true;
			}

			return CallOriginalPresent();
		}

		if (gLoggedOverlayPipelineActivityDelay)
		{
			ShaderInjectorIO::WriteToLogFile("HookD3D12->HandlePresentD3D12: active game pipeline call completed; first overlay GPU submission resumed");
			gLoggedOverlayPipelineActivityDelay = false;
		}

		if (!gShutdown)
		{
			if (!gOverlayDeviceObjectsCreated)
			{
				gInsideOverlayResourceCreation = true;
				const bool deviceObjectsCreated = ImGui_ImplDX12_CreateDeviceObjects();
				gInsideOverlayResourceCreation = false;

				if (!deviceObjectsCreated)
				{
					HRESULT removedReason = E_POINTER;

					if (gDevice)
						removedReason = gDevice->GetDeviceRemovedReason();

					ShaderInjectorIO::WriteToLogFileError("HookD3D12->HandlePresentD3D12: ImGui device-object creation failed; overlay disabled deviceRemovedReason = " + StringHelper::FormatHRESULT(removedReason));
					gOverlayRenderingDisabled = true;
					return CallOriginalPresent();
				}

				gOverlayDeviceObjectsCreated = true;
			}

			PerformanceMetrics::ScopedTimer overlayTimer(PerformanceMetrics::Timing::OverlayRender);

			//Render ImGui
			//Apply MenuScale before NewFrame so font and layout metrics update together on the
			//frame after the user edits the live scale control.
			ShaderInjectorGUI::ApplyGUIStyle(overlayWindow);
			ImGui_ImplDX12_NewFrame();	//this seems fine
			ImGui_ImplWin32_NewFrame(); //this seems fine

			ImGuiContext* imguiContext = ImGui::GetCurrentContext();
			ImGuiIO& io = ImGui::GetIO();
			bool showOverlay = rf::ImGuiOverlay::BeginFrame(Globals::gShowShaderInjectorGUI, GetForegroundWindow() == overlayWindow);
			io.IniFilename = ShaderInjectorIO::imguiSettingsName;

			//NOTE: we did a test earlier, checking if the imgui context we created during initalization is the same as the one now by checking the address, they are infact the same
			//NOTE: we also did a test here to see if there was any fonts, there wasn't, test result: ctx=000001FCF04F71C0 fonts=000001FCF04F18D0 fontcount=0

			//IMPORTANT: safety check to ensure that we have fonts, if we don't we hit a fatal application error
			if (io.Fonts->Fonts.Size == 0)
			{
				MessageBoxA(nullptr, "NO FONTS", "Shader Injector", MB_OK);

				//dont continue otherwise hell breaks loose
				return CallOriginalPresent();
			}

			//NOTE: we did a test in the past, and we did used to hit a fatal app error here, but not anymore
			ImGui::NewFrame();

			//=========================================== IMGUI WINDOW START ===========================================

			ShaderInjectorGUI::MainWindowContext guiContext{};
			guiContext.showWindow = &showOverlay;
			guiContext.injectorEnabled = Globals::gShaderInjectorEnabled;
			guiContext.framesPerSecondCounterActive = &FPSCounter::gIsFPSCounterActive;
			guiContext.framesPerSecond = FPSCounter::gCurrentFramesPerSecond;
			guiContext.frameTimeMilliseconds = FPSCounter::gCurrentFrameTimeMilliseconds;
			guiContext.runtimeLogText = &ShaderInjectorGUI::runtimeLogText;
			guiContext.drawMenu = &ShaderInjectorGUI::DrawShaderInjectorMenu;
			ShaderInjectorGUI::DrawDebugFullscreenPreview();
			ShaderInjectorGUI::DrawMainWindow(guiContext);
			rf::ImGuiOverlay::EndFrame(showOverlay, Globals::gShowShaderInjectorGUI);
			//the menu can publish passes too.
			UpdateDescriptorTrackingPause();

			//=========================================== IMGUI END ===========================================

			UINT frameIdx = pSwapChain->GetCurrentBackBufferIndex();

			if (!gFrameContexts || gBufferCount == 0 || frameIdx >= gBufferCount)
			{
				ImGui::EndFrame();
				return CallOriginalPresent();
			}

			FrameContext& ctx = gFrameContexts[frameIdx];

			OverlayDrawSlot& drawSlot = gOverlayDrawSlots[gNextOverlayDrawSlot];

			if (!drawSlot.commandAllocator || !ctx.renderTargetResource)
			{
				ImGui::EndFrame();
				return CallOriginalPresent();
			}

			//Each allocator can only be reset after the GPU has completed the overlay
			//submission that used it. The slots are used in turn, so the next one is the oldest.
			bool canRender = true;

			if (!gOverlayFence || !gFenceEvent)
			{
				//Missing synchronization objects, skip waiting
			}
			else if (drawSlot.fenceValue != 0 && gOverlayFence->GetCompletedValue() < drawSlot.fenceValue)
			{
				HRESULT hr = gOverlayFence->SetEventOnCompletion(drawSlot.fenceValue, gFenceEvent);

				if (SUCCEEDED(hr))
				{
					const DWORD waitTimeoutMs = 0; //Never stall the game present path for overlay rendering
					DWORD waitRes = WaitForSingleObject(gFenceEvent, waitTimeoutMs);

					if (waitRes == WAIT_TIMEOUT)
					{
						//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: WaitForSingleObject timeout");
						canRender = false;
					}
					else if (waitRes != WAIT_OBJECT_0)
					{
						//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: WaitForSingleObject failed: %lu", GetLastError());
						canRender = false;
					}
				}
				else
				{
					//LogHRESULT("SetEventOnCompletion", hr);
					canRender = false;
				}
			}

			if (!canRender)
			{
				//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: Skipping ImGui render for this frame");
				ImGui::EndFrame();
				return CallOriginalPresent();
			}

			//Reset allocator and command list using frame-specific allocator
			HRESULT hr = drawSlot.commandAllocator->Reset();

			if (FAILED(hr))
			{
				//LogHRESULT("CommandAllocator->Reset", hr);
				ImGui::EndFrame();
				return CallOriginalPresent();
			}

			if (!gCommandList)
			{
				hr = gDevice->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, drawSlot.commandAllocator, nullptr, IID_PPV_ARGS(&gCommandList));

				if (FAILED(hr))
				{
					//LogHRESULT("CreateCommandList", hr);
					ImGui::EndFrame();
					return CallOriginalPresent();
				}

				gCommandList->Close();
			}

			hr = gCommandList->Reset(drawSlot.commandAllocator, nullptr);

			if (FAILED(hr))
			{
				//LogHRESULT("CommandList->Reset", hr);
				ImGui::EndFrame();
				return CallOriginalPresent();
			}

			//Transition to render target
			D3D12_RESOURCE_BARRIER barrier = {};
			barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
			barrier.Transition.pResource = ctx.renderTargetResource;
			barrier.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
			barrier.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
			gCommandList->ResourceBarrier(1, &barrier);

			gCommandList->OMSetRenderTargets(1, &ctx.renderTargetViewHandle, FALSE, nullptr);
			ID3D12DescriptorHeap* heaps[] = {gHeapSRV};
			gCommandList->SetDescriptorHeaps(1, heaps);

			ImGui::Render();
			ImGui_ImplDX12_RenderDrawData(ImGui::GetDrawData(), gCommandList);
			gNextOverlayDrawSlot = (gNextOverlayDrawSlot + 1) % overlayDrawSlotCount;

			//Transition back to present
			barrier.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
			barrier.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
			gCommandList->ResourceBarrier(1, &barrier);
			hr = gCommandList->Close();

			if (FAILED(hr))
			{
				LogOverlayDeviceFailure("OverlayCommandListClose", hr);
				gOverlayRenderingDisabled = true;
				return CallOriginalPresent();
			}

			//Execute
			if (!gCommandQueue)
			{
				//ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12->HandlePresentD3D12: CommandQueue not set, skipping ExecuteCommandLists.");
			}
			else
			{
				Original_ExecuteCommandListsD3D12(gCommandQueue, 1, reinterpret_cast<ID3D12CommandList* const*>(&gCommandList));

				if (gOverlayFence)
				{
					//Call Signal directly on the command queue to synchronize the internal overlay.
					const UINT64 submittedFenceValue = ++gOverlayFenceValue;
					HRESULT hr = gCommandQueue->Signal(gOverlayFence, submittedFenceValue);

					if (SUCCEEDED(hr))
					{
						drawSlot.fenceValue = submittedFenceValue;
						++gOverlaySubmissionCount;

						if (gOverlaySubmissionCount == 1)
						{
							ShaderInjectorIO::WriteToLogFile(StringHelper::Format("HookD3D12->HandlePresentD3D12: first overlay submission queue = %p backBuffer = %u fence = %llu", gCommandQueue, frameIdx, static_cast<unsigned long long>(submittedFenceValue)));
						}
					}
					else
					{
						LogOverlayDeviceFailure("OverlayFenceSignal", hr);
						gOverlayRenderingDisabled = true;
					}
				}
			}
		}

		return CallOriginalPresent();
	}

	HRESULT STDMETHODCALLTYPE Handle_PresentD3D12(IDXGISwapChain3* pSwapChain, UINT SyncInterval, UINT Flags)
	{
		//RTSS may call the process-wide MinHook detour while our private vtable
		//wrapper is forwarding to it. Continue through MinHook's trampoline in
		//that case so the overlay chain executes exactly once.
		if (gInsideSwapChainCompatibilityCall && Original_PresentD3D12)
			return Original_PresentD3D12(pSwapChain, SyncInterval, Flags);

		if (!gRuntimeReady.load(std::memory_order_acquire))
		{
			if (Original_PresentD3D12)
				return Original_PresentD3D12(pSwapChain, SyncInterval, Flags);

			return E_POINTER;
		}

		return HandlePresentD3D12(pSwapChain, SyncInterval, Flags, nullptr, false);
	}

	HRESULT STDMETHODCALLTYPE Handle_Present1D3D12(IDXGISwapChain3* pSwapChain, UINT SyncInterval, UINT Flags, const DXGI_PRESENT_PARAMETERS* pParams)
	{
		if (gInsideSwapChainCompatibilityCall && Original_Present1D3D12)
			return Original_Present1D3D12(pSwapChain, SyncInterval, Flags, pParams);

		if (!gRuntimeReady.load(std::memory_order_acquire))
		{
			if (Original_Present1D3D12)
				return Original_Present1D3D12(pSwapChain, SyncInterval, Flags, pParams);

			return E_POINTER;
		}

		return HandlePresentD3D12(pSwapChain, SyncInterval, Flags, pParams, true);
	}

	HRESULT STDMETHODCALLTYPE Handle_RTSSCompatibilityPresent(
		IDXGISwapChain3* pSwapChain,
		UINT SyncInterval,
		UINT Flags)
	{
		SwapChainMethodTargets originals;
		bool isActiveSwapChain = false;

		if (!gSwapChainVTableBindings.FindOriginals(pSwapChain, originals, isActiveSwapChain))
		{
			if (Original_PresentD3D12)
				return Original_PresentD3D12(pSwapChain, SyncInterval, Flags);

			return E_POINTER;
		}

		const FunctionPresentD3D12 downstreamPresent = reinterpret_cast<FunctionPresentD3D12>(originals.present);

		//a wrapper swap chain can call its own methods again while it handles ours. run the injector once per call.
		if (!isActiveSwapChain || gInsideSwapChainCompatibilityCall || !gRuntimeReady.load(std::memory_order_acquire))
			return downstreamPresent(pSwapChain, SyncInterval, Flags);

		ScopedSwapChainCompatibilityCall compatibilityScope;
		return HandlePresentD3D12(
			pSwapChain,
			SyncInterval,
			Flags,
			nullptr,
			false,
			downstreamPresent,
			nullptr);
	}

	HRESULT STDMETHODCALLTYPE Handle_RTSSCompatibilityPresent1(
		IDXGISwapChain3* pSwapChain,
		UINT SyncInterval,
		UINT Flags,
		const DXGI_PRESENT_PARAMETERS* pParams)
	{
		SwapChainMethodTargets originals;
		bool isActiveSwapChain = false;

		if (!gSwapChainVTableBindings.FindOriginals(pSwapChain, originals, isActiveSwapChain))
		{
			if (Original_Present1D3D12)
				return Original_Present1D3D12(pSwapChain, SyncInterval, Flags, pParams);

			return E_POINTER;
		}

		const FunctionPresent1D3D12 downstreamPresent1 = reinterpret_cast<FunctionPresent1D3D12>(originals.present1);

		if (!isActiveSwapChain || gInsideSwapChainCompatibilityCall || !gRuntimeReady.load(std::memory_order_acquire))
			return downstreamPresent1(pSwapChain, SyncInterval, Flags, pParams);

		ScopedSwapChainCompatibilityCall compatibilityScope;
		return HandlePresentD3D12(
			pSwapChain,
			SyncInterval,
			Flags,
			pParams,
			true,
			nullptr,
			downstreamPresent1);
	}

	HRESULT STDMETHODCALLTYPE Hook_PresentD3D12(IDXGISwapChain3* swapChain, UINT syncInterval, UINT flags)
	{
		return Handle_PresentD3D12(swapChain, syncInterval, flags);
	}

	HRESULT STDMETHODCALLTYPE Hook_Present1D3D12(IDXGISwapChain3* swapChain, UINT syncInterval, UINT flags, const DXGI_PRESENT_PARAMETERS* parameters)
	{
		return Handle_Present1D3D12(swapChain, syncInterval, flags, parameters);
	}

	HRESULT STDMETHODCALLTYPE Hook_RTSSCompatibilityPresent(IDXGISwapChain3* swapChain, UINT syncInterval, UINT flags)
	{
		return Handle_RTSSCompatibilityPresent(swapChain, syncInterval, flags);
	}

	HRESULT STDMETHODCALLTYPE Hook_RTSSCompatibilityPresent1(IDXGISwapChain3* swapChain, UINT syncInterval, UINT flags, const DXGI_PRESENT_PARAMETERS* parameters)
	{
		return Handle_RTSSCompatibilityPresent1(swapChain, syncInterval, flags, parameters);
	}
} //namespace HookD3D12

//HookD3D12Install.cpp

#include <atomic>
#include <mutex>
#include <string>
#include <unordered_set>

//3RD Party
#include "MinHook.h"

//custom
#include "ShaderInjectorGUI.h"
#include "VTableIndex.h"
#include "HookD3D12.h"
#include "HookDefinition.h"
#include "RenderPassRuntime.h"
#include "IO/ShaderInjectorIO.h"
#include "StringHelper.h"

namespace HookD3D12
{
	static bool checkD3D12CreateDeviceHookInstalled = false;
	static bool checkCommandListHookInstalled = false;
	static std::mutex hookInstallationMutex;
	static std::unordered_set<void*> graphicsPipelineHookedDeviceVTables;
	static std::unordered_set<void*> graphicsCommandListHookedVTables;
	static std::unordered_set<void*> meshCommandListHookedVTables;
	static std::unordered_set<void*> renderPassHookedDeviceVTables;
	static std::unordered_set<void*> renderPassHookedCommandListVTables;
	static void** capturedGraphicsCommandListVTable = nullptr;
	static std::atomic<void*> fastCommandListHookedVTable = nullptr;
	static std::atomic<void*> fastMeshCommandListHookedVTable = nullptr;
	static std::atomic<void*> fastDeferredDeviceVTable = nullptr;
	static std::atomic<void*> fastDeferredCommandListVTable = nullptr;

	bool InstallD3D12CreateDeviceHook(HMODULE d3d12Module)
	{
		if (checkD3D12CreateDeviceHookInstalled)
			return true;

		if (!d3d12Module)
			return false;

		void* createDeviceAddress = reinterpret_cast<void*>(GetProcAddress(d3d12Module, "D3D12CreateDevice"));

		if (!createDeviceAddress)
		{
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallD3D12CreateDeviceHook: D3D12CreateDevice export not found");
			return false;
		}

		MH_STATUS createStatus = MH_CreateHook(createDeviceAddress, reinterpret_cast<void*>(&Hook_CreateDeviceD3D12), reinterpret_cast<void**>(&Original_CreateDeviceD3D12));

		if (createStatus != MH_OK && createStatus != MH_ERROR_ALREADY_CREATED)
		{
			ShaderInjectorGUI::WriteToRuntimeLogError(std::string("HookD3D12Install->InstallD3D12CreateDeviceHook: D3D12CreateDevice hook create failed: ") + MH_StatusToString(createStatus));
			return false;
		}

		MH_STATUS enableStatus = MH_EnableHook(createDeviceAddress);

		if (enableStatus != MH_OK && enableStatus != MH_ERROR_ENABLED)
		{
			ShaderInjectorGUI::WriteToRuntimeLogError(std::string("HookD3D12Install->InstallD3D12CreateDeviceHook: D3D12CreateDevice hook enable failed: ") + MH_StatusToString(enableStatus));
			return false;
		}

		checkD3D12CreateDeviceHookInstalled = true;
		ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallD3D12CreateDeviceHook: D3D12CreateDevice hook installed");
		return true;
	}

	// Callers hold hookInstallationMutex. A wrapper and its underlying device can
	// expose different targets for the same method. Each detour has one original
	// callback, so replacing it would send native calls back through the wrapper.
	static bool InstallMethodOnce(void* target, void* detour, void** original)
	{
		if (*original)
			return true;

		void* trampoline = nullptr;
		if (MH_CreateHook(target, detour, &trampoline) != MH_OK)
			return false;

		// Publish the original before any thread can enter the hook.
		*original = trampoline;
		const MH_STATUS status = MH_EnableHook(target);
		if (status == MH_OK || status == MH_ERROR_ENABLED)
			return true;

		MH_RemoveHook(target);
		*original = nullptr;
		return false;
	}

	template<class Method>
	static void InstallPipelineMethod(void* target, Method hook, Method& original, const char* name)
	{
		if (original)
			return;

		const std::string message = std::string("HookD3D12Install->InstallPipelineHooksForDevice: ") + name;
		if (InstallMethodOnce(target, reinterpret_cast<void*>(hook), reinterpret_cast<void**>(&original)))
			ShaderInjectorGUI::WriteToRuntimeLog(message + " hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError(message + " hook failed");
	}

	void InstallPipelineHooksForDevice(ID3D12Device* device)
	{
		if (!device)
			return;

		std::lock_guard<std::mutex> installationLock(hookInstallationMutex);

		void** deviceVTable = *reinterpret_cast<void***>(device);
		void* deviceVTableKey = deviceVTable;

		if (!graphicsPipelineHookedDeviceVTables.insert(deviceVTableKey).second)
			return;

		InstallPipelineMethod(deviceVTable[VTableIndex::indexCreateGraphicsPipelineState], &Hook_CreateGraphicsPipelineState, Original_CreateGraphicsPipelineState, "CreateGraphicsPipelineState");
		InstallPipelineMethod(deviceVTable[VTableIndex::indexCreateComputePipelineState], &Hook_CreateComputePipelineState, Original_CreateComputePipelineState, "CreateComputePipelineState");
		InstallPipelineMethod(deviceVTable[VTableIndex::indexCreateRootSignature], &Hook_CreateRootSignature, Original_CreateRootSignature, "CreateRootSignature");
		InstallPipelineMethod(deviceVTable[VTableIndex::indexCreateCommandSignature], &Hook_CreateCommandSignature, Original_CreateCommandSignature, "CreateCommandSignature");

		ID3D12Device2* device2 = nullptr;
		if (SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(&device2))))
		{
			void** device2VTable = *reinterpret_cast<void***>(device2);
			InstallPipelineMethod(device2VTable[VTableIndex::indexCreatePipelineState], &Hook_CreatePipelineState, Original_CreatePipelineState, "CreatePipelineState");
			device2->Release();
		}

		ID3D12Device1* device1 = nullptr;
		if (SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(&device1))))
		{
			void** device1VTable = *reinterpret_cast<void***>(device1);
			InstallPipelineMethod(device1VTable[VTableIndex::indexCreatePipelineLibrary], &Hook_CreatePipelineLibrary, Original_CreatePipelineLibrary, "CreatePipelineLibrary");
			device1->Release();
		}
	}

	static void InstallMeshDispatchHookForCommandList(ID3D12GraphicsCommandList* commandList)
	{
		ID3D12GraphicsCommandList6* meshCommandList = nullptr;
		if (FAILED(commandList->QueryInterface(IID_PPV_ARGS(&meshCommandList))))
			return;

		void** meshVTable = *reinterpret_cast<void***>(meshCommandList);
		if (fastMeshCommandListHookedVTable.load(std::memory_order_acquire) != meshVTable)
		{
			std::lock_guard<std::mutex> installationLock(hookInstallationMutex);
			if (meshCommandListHookedVTables.find(meshVTable) == meshCommandListHookedVTables.end())
			{
				if (InstallMethodOnce(meshVTable[VTableIndex::indexDispatchMesh], reinterpret_cast<void*>(&Hook_DispatchMesh), reinterpret_cast<void**>(&Original_DispatchMesh)))
				{
					meshCommandListHookedVTables.insert(meshVTable);
					fastMeshCommandListHookedVTable.store(meshVTable, std::memory_order_release);
					ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallMeshDispatchHookForCommandList: DispatchMesh hook installed");
				}
				else
				{
					ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallMeshDispatchHookForCommandList: DispatchMesh hook failed");
				}
			}
			else
				fastMeshCommandListHookedVTable.store(meshVTable, std::memory_order_release);
		}

		meshCommandList->Release();
	}

	void InstallCommandListHooksForCommandList(ID3D12GraphicsCommandList* commandList)
	{
		if (!commandList)
			return;

		InstallMeshDispatchHookForCommandList(commandList);

		void** commandListVTable = *reinterpret_cast<void***>(commandList);

		if (fastCommandListHookedVTable.load(std::memory_order_acquire) == commandListVTable)
			return;

		std::lock_guard<std::mutex> installationLock(hookInstallationMutex);

		void* commandListVTableKey = commandListVTable;
		capturedGraphicsCommandListVTable = commandListVTable;

		if (!graphicsCommandListHookedVTables.insert(commandListVTableKey).second)
		{
			fastCommandListHookedVTable.store(commandListVTableKey, std::memory_order_release);
			return;
		}

		const bool resetInstalled = InstallMethodOnce(commandListVTable[VTableIndex::indexResetGraphicsCommandList], reinterpret_cast<void*>(&Hook_ResetGraphicsCommandList), reinterpret_cast<void**>(&Original_ResetGraphicsCommandList));

		const bool setPipelineInstalled = InstallMethodOnce(commandListVTable[VTableIndex::indexSetPipelineState], reinterpret_cast<void*>(&Hook_SetPipelineState), reinterpret_cast<void**>(&Original_SetPipelineState));
		const bool executeIndirectInstalled = InstallMethodOnce(commandListVTable[VTableIndex::indexExecuteIndirect], reinterpret_cast<void*>(&Hook_ExecuteIndirect), reinterpret_cast<void**>(&Original_ExecuteIndirect));

		const bool setComputeRootInstalled = InstallMethodOnce(commandListVTable[VTableIndex::indexSetComputeRootSignature], reinterpret_cast<void*>(&Hook_SetComputeRootSignature), reinterpret_cast<void**>(&Original_SetComputeRootSignature));

		const bool setGraphicsRootInstalled = InstallMethodOnce(commandListVTable[VTableIndex::indexSetGraphicsRootSignature], reinterpret_cast<void*>(&Hook_SetGraphicsRootSignature), reinterpret_cast<void**>(&Original_SetGraphicsRootSignature));

		if (resetInstalled)
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallCommandListHooksForCommandList: CommandList Reset hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallCommandListHooksForCommandList: CommandList Reset hook failed");

		if (setPipelineInstalled)
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallCommandListHooksForCommandList: SetPipelineState hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallCommandListHooksForCommandList: SetPipelineState hook failed");

		if (executeIndirectInstalled)
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallCommandListHooksForCommandList: ExecuteIndirect hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallCommandListHooksForCommandList: ExecuteIndirect hook failed");

		if (setComputeRootInstalled)
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallCommandListHooksForCommandList: SetComputeRootSignature hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallCommandListHooksForCommandList: SetComputeRootSignature hook failed");

		if (setGraphicsRootInstalled)
			ShaderInjectorGUI::WriteToRuntimeLog("HookD3D12Install->InstallCommandListHooksForCommandList: SetGraphicsRootSignature hook installed");
		else
			ShaderInjectorGUI::WriteToRuntimeLogError("HookD3D12Install->InstallCommandListHooksForCommandList: SetGraphicsRootSignature hook failed");

		checkCommandListHookInstalled = true;
		fastCommandListHookedVTable.store(commandListVTableKey, std::memory_order_release);
	}

	void InstallRenderPassResourceHooksForDevice(ID3D12Device* device)
	{
		//device capture runs before packages load, so waiting for a mip pass would lose startup descriptors.
		//these hooks only observe metadata; command injection remains gated by runtime readiness.
		if (!device)
			return;

		std::lock_guard<std::mutex> installationLock(hookInstallationMutex);
		void** deviceVTable = *reinterpret_cast<void***>(device);
		void* deviceVTableKey = deviceVTable;

		if (renderPassHookedDeviceVTables.find(deviceVTableKey) != renderPassHookedDeviceVTables.end())
			return;

		const HookDefinition resourceHooks[] =
		{
			{VTableIndex::indexCreateDescriptorHeap, reinterpret_cast<void*>(&Hook_CreateDescriptorHeap), reinterpret_cast<void**>(&Original_CreateDescriptorHeap)},
			{VTableIndex::indexCreateConstantBufferView, reinterpret_cast<void*>(&Hook_CreateConstantBufferView), reinterpret_cast<void**>(&Original_CreateConstantBufferView)},
			{VTableIndex::indexCreateShaderResourceView, reinterpret_cast<void*>(&Hook_CreateShaderResourceView), reinterpret_cast<void**>(&Original_CreateShaderResourceView)},
			{VTableIndex::indexCreateUnorderedAccessView, reinterpret_cast<void*>(&Hook_CreateUnorderedAccessView), reinterpret_cast<void**>(&Original_CreateUnorderedAccessView)},
			{VTableIndex::indexCreateRenderTargetView, reinterpret_cast<void*>(&Hook_CreateRenderTargetView), reinterpret_cast<void**>(&Original_CreateRenderTargetView)},
			{VTableIndex::indexCreateDepthStencilView, reinterpret_cast<void*>(&Hook_CreateDepthStencilView), reinterpret_cast<void**>(&Original_CreateDepthStencilView)},
			{VTableIndex::indexCreateSampler, reinterpret_cast<void*>(&Hook_CreateSampler), reinterpret_cast<void**>(&Original_CreateSampler)},
			{VTableIndex::indexCopyDescriptors, reinterpret_cast<void*>(&Hook_CopyDescriptors), reinterpret_cast<void**>(&Original_CopyDescriptors)},
			{VTableIndex::indexCopyDescriptorsSimple, reinterpret_cast<void*>(&Hook_CopyDescriptorsSimple), reinterpret_cast<void**>(&Original_CopyDescriptorsSimple)},
			{VTableIndex::indexCreateCommittedResource, reinterpret_cast<void*>(&Hook_CreateCommittedResource), reinterpret_cast<void**>(&Original_CreateCommittedResource)},
			{VTableIndex::indexCreatePlacedResource, reinterpret_cast<void*>(&Hook_CreatePlacedResource), reinterpret_cast<void**>(&Original_CreatePlacedResource)},
			{VTableIndex::indexCreateReservedResource, reinterpret_cast<void*>(&Hook_CreateReservedResource), reinterpret_cast<void**>(&Original_CreateReservedResource)},
		};

		bool resourceHooksInstalled = true;

		for (const HookDefinition& hook : resourceHooks)
		{
			if (!InstallMethodOnce(deviceVTable[hook.vTableIndex], hook.hookFunction, hook.originalFunction))
				resourceHooksInstalled = false;
		}

		if (resourceHooksInstalled)
		{
			renderPassHookedDeviceVTables.insert(deviceVTableKey);
			ShaderInjectorIO::WriteToLogFileSuccess("HookD3D12Install->InstallRenderPassResourceHooksForDevice: resource observation hooks installed before game resource creation");
		}
		else
		{
			ShaderInjectorIO::WriteToLogFileError("HookD3D12Install->InstallRenderPassResourceHooksForDevice: one or more resource hooks failed");
		}
	}

	void InstallDeferredRenderPassHooks(ID3D12Device* device)
	{
		if (!device || !capturedGraphicsCommandListVTable ||
			(!RenderPassRuntime::HasEnabledRenderPasses() && !RenderPassRuntime::IsShaderPatchTrackingRequired()))
			return;

		void** initialDeviceVTable = *reinterpret_cast<void***>(device);

		if (fastDeferredDeviceVTable.load(std::memory_order_acquire) == initialDeviceVTable &&
			fastDeferredCommandListVTable.load(std::memory_order_acquire) == capturedGraphicsCommandListVTable)
		{
			return;
		}

		InstallRenderPassResourceHooksForDevice(device);

		//device resource observation starts early; draw and binding hooks can still wait for an active graph.
		std::lock_guard<std::mutex> installationLock(hookInstallationMutex);

		void** deviceVTable = *reinterpret_cast<void***>(device);
		void* deviceVTableKey = deviceVTable;

		void** commandListVTable = capturedGraphicsCommandListVTable;
		void* commandListVTableKey = commandListVTable;

		if (renderPassHookedCommandListVTables.find(commandListVTableKey) == renderPassHookedCommandListVTables.end())
		{
			const HookDefinition commandListHooks[] =
			{
				{VTableIndex::indexDrawInstanced, reinterpret_cast<void*>(&Hook_DrawInstanced), reinterpret_cast<void**>(&Original_DrawInstanced)},
				{VTableIndex::indexDrawIndexedInstanced, reinterpret_cast<void*>(&Hook_DrawIndexedInstanced), reinterpret_cast<void**>(&Original_DrawIndexedInstanced)},
				{VTableIndex::indexDispatch, reinterpret_cast<void*>(&Hook_Dispatch), reinterpret_cast<void**>(&Original_Dispatch)},
				{VTableIndex::indexIASetPrimitiveTopology, reinterpret_cast<void*>(&Hook_IASetPrimitiveTopology), reinterpret_cast<void**>(&Original_IASetPrimitiveTopology)},
				{VTableIndex::indexRSSetViewports, reinterpret_cast<void*>(&Hook_RSSetViewports), reinterpret_cast<void**>(&Original_RSSetViewports)},
				{VTableIndex::indexRSSetScissorRects, reinterpret_cast<void*>(&Hook_RSSetScissorRects), reinterpret_cast<void**>(&Original_RSSetScissorRects)},
				{VTableIndex::indexSetDescriptorHeaps, reinterpret_cast<void*>(&Hook_SetDescriptorHeaps), reinterpret_cast<void**>(&Original_SetDescriptorHeaps)},
				{VTableIndex::indexSetComputeRootDescriptorTable, reinterpret_cast<void*>(&Hook_SetComputeRootDescriptorTable), reinterpret_cast<void**>(&Original_SetComputeRootDescriptorTable)},
				{VTableIndex::indexSetGraphicsRootDescriptorTable, reinterpret_cast<void*>(&Hook_SetGraphicsRootDescriptorTable), reinterpret_cast<void**>(&Original_SetGraphicsRootDescriptorTable)},
				{VTableIndex::indexSetComputeRoot32BitConstant, reinterpret_cast<void*>(&Hook_SetComputeRoot32BitConstant), reinterpret_cast<void**>(&Original_SetComputeRoot32BitConstant)},
				{VTableIndex::indexSetGraphicsRoot32BitConstant, reinterpret_cast<void*>(&Hook_SetGraphicsRoot32BitConstant), reinterpret_cast<void**>(&Original_SetGraphicsRoot32BitConstant)},
				{VTableIndex::indexSetComputeRoot32BitConstants, reinterpret_cast<void*>(&Hook_SetComputeRoot32BitConstants), reinterpret_cast<void**>(&Original_SetComputeRoot32BitConstants)},
				{VTableIndex::indexSetGraphicsRoot32BitConstants, reinterpret_cast<void*>(&Hook_SetGraphicsRoot32BitConstants), reinterpret_cast<void**>(&Original_SetGraphicsRoot32BitConstants)},
				{VTableIndex::indexSetComputeRootConstantBufferView, reinterpret_cast<void*>(&Hook_SetComputeRootConstantBufferView), reinterpret_cast<void**>(&Original_SetComputeRootConstantBufferView)},
				{VTableIndex::indexSetGraphicsRootConstantBufferView, reinterpret_cast<void*>(&Hook_SetGraphicsRootConstantBufferView), reinterpret_cast<void**>(&Original_SetGraphicsRootConstantBufferView)},
				{VTableIndex::indexSetComputeRootShaderResourceView, reinterpret_cast<void*>(&Hook_SetComputeRootShaderResourceView), reinterpret_cast<void**>(&Original_SetComputeRootShaderResourceView)},
				{VTableIndex::indexSetGraphicsRootShaderResourceView, reinterpret_cast<void*>(&Hook_SetGraphicsRootShaderResourceView), reinterpret_cast<void**>(&Original_SetGraphicsRootShaderResourceView)},
				{VTableIndex::indexSetComputeRootUnorderedAccessView, reinterpret_cast<void*>(&Hook_SetComputeRootUnorderedAccessView), reinterpret_cast<void**>(&Original_SetComputeRootUnorderedAccessView)},
				{VTableIndex::indexSetGraphicsRootUnorderedAccessView, reinterpret_cast<void*>(&Hook_SetGraphicsRootUnorderedAccessView), reinterpret_cast<void**>(&Original_SetGraphicsRootUnorderedAccessView)},
				{VTableIndex::indexIASetIndexBuffer, reinterpret_cast<void*>(&Hook_IASetIndexBuffer), reinterpret_cast<void**>(&Original_IASetIndexBuffer)},
				{VTableIndex::indexIASetVertexBuffers, reinterpret_cast<void*>(&Hook_IASetVertexBuffers), reinterpret_cast<void**>(&Original_IASetVertexBuffers)},
				{VTableIndex::indexOMSetRenderTargets, reinterpret_cast<void*>(&Hook_OMSetRenderTargets), reinterpret_cast<void**>(&Original_OMSetRenderTargets)},
				{VTableIndex::indexExecuteIndirect, reinterpret_cast<void*>(&Hook_ExecuteIndirect), reinterpret_cast<void**>(&Original_ExecuteIndirect)},
			};

			bool commandListHooksInstalled = true;

			for (const HookDefinition& hook : commandListHooks)
			{
				if (!InstallMethodOnce(commandListVTable[hook.vTableIndex], hook.hookFunction, hook.originalFunction))
					commandListHooksInstalled = false;
			}

			if (commandListHooksInstalled)
			{
				renderPassHookedCommandListVTables.insert(commandListVTableKey);
				RenderPassRuntime::NotifyCommandListTrackingHooksInstalled();
				ShaderInjectorIO::WriteToLogFileSuccess(StringHelper::Format("HookD3D12Install->InstallDeferredRenderPassHooks: command-list hooks installed after overlay readiness vtable = %p", commandListVTable));
			}
			else
			{
				ShaderInjectorIO::WriteToLogFileError("HookD3D12Install->InstallDeferredRenderPassHooks: one or more deferred command-list hooks failed");
			}
		}

		if (renderPassHookedDeviceVTables.find(deviceVTableKey) != renderPassHookedDeviceVTables.end() &&
			renderPassHookedCommandListVTables.find(commandListVTableKey) != renderPassHookedCommandListVTables.end())
		{
			fastDeferredDeviceVTable.store(deviceVTableKey, std::memory_order_release);
			fastDeferredCommandListVTable.store(commandListVTableKey, std::memory_order_release);
		}
	}
} //namespace HookD3D12

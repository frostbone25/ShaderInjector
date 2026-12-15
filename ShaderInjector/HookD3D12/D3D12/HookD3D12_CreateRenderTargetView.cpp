
#include "../HookD3D12.h"
#include "Globals.h"
#include "RenderPass/RenderPassResourceRegistry.h"
#include "RenderPass/RenderPassRuntime.h"

namespace HookD3D12
{
	void STDMETHODCALLTYPE Hook_CreateRenderTargetView(ID3D12Device* device, ID3D12Resource* resource, const D3D12_RENDER_TARGET_VIEW_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		Handle_CreateRenderTargetView(device, resource, description, destination);
	}

	void STDMETHODCALLTYPE Handle_CreateRenderTargetView(ID3D12Device* device, ID3D12Resource* resource, const D3D12_RENDER_TARGET_VIEW_DESC* description, D3D12_CPU_DESCRIPTOR_HANDLE destination)
	{
		Original_CreateRenderTargetView(device, resource, description, destination);

		//with Debug Views enabled every RTV is registered (they are created rarely) so the preview can name the
		//texture behind a bound render target even when it was created before any capture or pass needed it.
		if (!IsInsideRenderPassInjection() &&
			(ShouldTrackRenderPassResourceMetadata() || Globals::gDebugViewsEnabled.load(std::memory_order_relaxed)))
			RenderPassResourceRegistry::RegisterRenderTargetView(resource, description, destination);
	}
} //namespace HookD3D12

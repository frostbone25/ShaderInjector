#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include <d3d12.h>

#include "DebugView/DebugTextureOutputOption.h"
#include "DebugView/DebugTexturePreviewInfo.h"
#include "DebugView/DebugTextureSelection.h"
#include "Enum/DebugTextureChannelView.h"
#include "RenderPass/ActiveViewRegion.h"
#include "RenderPass/RenderPass.h"
#include "RenderPass/ResourceBindingDiagnostic.h"
#include "RenderPass/Runtime/ShaderTargetBinding.h"
#include "RenderPass/TextureView.h"

//Debug section texture preview. A render thread copies subresource 0 of the selected texture into an
//injector-owned texture right after it is produced; the overlay samples that copy on the Present thread.
//Nothing here runs unless a selection is live: every hook checks IsActive() first (one relaxed load).
namespace DebugTextureCapture
{
	//===================== present / GUI thread =====================
	void SetSelection(const Selection& selection);
	Selection GetSelection();
	void SetChannelView(ChannelView channelView);
	ChannelView GetChannelView();
	void SetFullscreen(bool fullscreen);
	bool IsFullscreen();
	//preview-texture mip shown by GetPreview; clamped there to the captured mip count.
	void SetPreviewMip(uint32_t mip);
	uint32_t GetPreviewMip();
	//[DebugViews] Enabled turned off: stop every capture and drop the preview (texture retired, not freed).
	void Disable();
	//per-frame bookkeeping: occurrence counters, deferred texture releases.
	void AdvanceFrame();
	//refreshes the overlay SRV when the captured texture or channel view changed.
	PreviewInfo GetPreview();
	std::vector<OutputOption> GetRenderPassOutputs(const RenderPass::RenderPassDisk& renderPass);
	void ReleaseResources();

	//===================== render threads =====================
	bool IsActive();
	bool WantsShaderTarget(const RenderPassRuntime::ShaderTargetBinding& binding);
	//after a draw of a pipeline that WantsShaderTarget accepted; the render targets are still bound.
	void CaptureShaderTargetOutput(
		ID3D12GraphicsCommandList* commandList,
		const RenderPassRuntime::ShaderTargetBinding& binding,
		const std::vector<RenderPass::ResourceBindingDiagnostic>& outputBindings,
		const RenderPass::ActiveViewRegion& viewRegion = {});
	//after a pass recorded its commands and its outputs are back in their resting state.
	void CaptureRenderPassOutputs(
		ID3D12GraphicsCommandList* commandList,
		const RenderPass::RenderPassDisk& renderPass,
		bool executionSucceeded,
		bool computePipeline,
		const std::vector<RenderPass::ResourceBindingDiagnostic>& outputBindings,
		const RenderPassTexturePool::TextureView& generatedMipTexture,
		const RenderPass::ActiveViewRegion& viewRegion = {});
} //namespace DebugTextureCapture

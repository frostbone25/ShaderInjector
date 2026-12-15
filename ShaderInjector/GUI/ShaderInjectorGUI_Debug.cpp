#include "GUI/ShaderInjectorGUI.h"

#include <algorithm>
#include <string>
#include <unordered_set>
#include <vector>

#include "imgui.h"

#include "DebugView/DebugTextureCapture.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "ShaderResource/ShaderResource.h"
#include "StringHelper.h"

namespace ShaderInjectorGUI
{
	namespace
	{
		//one entry of the item combo for the selected source kind.
		struct DebugSourceOption
		{
			std::string id;
			std::string label;
			bool available = true;
		};

		bool IsGraphicsShaderType(ShaderTarget::ShaderType shaderType)
		{
			return shaderType != ShaderTarget::ComputeShader && shaderType != ShaderTarget::Unknown;
		}

		std::vector<DebugSourceOption> BuildShaderTargetOptions()
		{
			std::vector<DebugSourceOption> options;
			for (const ShaderTarget::ShaderTargetDisk& shaderTarget : HookD3D12::gLoadedShaderTargets)
			{
				if (shaderTarget.name.empty())
					continue;

				DebugSourceOption option;
				option.id = shaderTarget.name;
				option.label = shaderTarget.name + " [" + StringHelper::ShaderTypeToString(shaderTarget.shaderType) + "]";
				//compute targets have no bound render targets, and inactive targets never bind a replacement.
				option.available = IsGraphicsShaderType(shaderTarget.shaderType) && HookD3D12::IsShaderTargetEffectivelyEnabled(shaderTarget);
				if (!IsGraphicsShaderType(shaderTarget.shaderType))
					option.label += " (compute: not previewable)";
				else if (!option.available)
					option.label += " (inactive)";
				options.push_back(std::move(option));
			}
			return options;
		}

		std::vector<DebugSourceOption> BuildRenderPassOptions()
		{
			std::vector<DebugSourceOption> options;
			for (const RenderPass::RenderPassDisk& renderPass : DatabaseRenderPasses::GetRenderPasses())
			{
				DebugSourceOption option;
				option.id = renderPass.id;
				option.label = renderPass.name.empty() ? renderPass.id : renderPass.name;
				if (!renderPass.enabled)
					option.label += " (disabled)";
				options.push_back(std::move(option));
			}
			return options;
		}

		std::vector<DebugSourceOption> BuildRenderTextureOptions()
		{
			std::vector<DebugSourceOption> options;
			std::unordered_set<std::string> seen;
			for (const RenderPass::RenderPassDisk& renderPass : DatabaseRenderPasses::GetRenderPasses())
			{
				const std::string passName = renderPass.name.empty() ? renderPass.id : renderPass.name;
				for (const RenderPass::RuntimeResourceDefinitionDisk& definition : renderPass.runtimeResources)
				{
					if (definition.id.empty() || !seen.insert(definition.id).second)
						continue;
					DebugSourceOption option;
					option.id = definition.id;
					option.label = definition.id;
					if (!definition.name.empty() && definition.name != definition.id)
						option.label += " (" + definition.name + ")";
					option.label += " - " + passName;
					options.push_back(std::move(option));
				}

				if (RenderPass::ResolvePassOperation(renderPass) == RenderPass::PassOperation::MipChain)
				{
					const std::string mipOutputId = RenderPass::MipChainOutputResourceId(renderPass);
					if (mipOutputId.empty() || !seen.insert(mipOutputId).second)
						continue;
					DebugSourceOption option;
					option.id = mipOutputId;
					option.label = mipOutputId + " (mip chain) - " + passName;
					options.push_back(std::move(option));
				}
			}
			return options;
		}

		std::string FormatName(DXGI_FORMAT format)
		{
			return ShaderResource::TextureFormatDisplayName(static_cast<uint32_t>(format));
		}

		void DrawPreviewImage(const DebugTextureCapture::PreviewInfo& preview)
		{
			ImGui::SeparatorText("Preview");

			const float availableWidth = (std::max)(1.0f, ImGui::GetContentRegionAvail().x);
			//dynamic resolution renders only the top-left view fraction of a full-size scene buffer; show just that part.
			const float viewFractionX = (std::clamp)(preview.viewFractionX, 1.0e-3f, 1.0f);
			const float viewFractionY = (std::clamp)(preview.viewFractionY, 1.0e-3f, 1.0f);
			float aspect = 9.0f / 16.0f;
			if (preview.previewWidth && preview.previewHeight)
				aspect = (static_cast<float>(preview.previewHeight) * viewFractionY) / (static_cast<float>(preview.previewWidth) * viewFractionX);

			//fit the image to the section width, but never taller than about half the display.
			const float maximumHeight = (std::max)(64.0f, ImGui::GetIO().DisplaySize.y * 0.5f);
			float width = availableWidth;
			float height = width * aspect;
			if (height > maximumHeight)
			{
				height = maximumHeight;
				width = height / aspect;
			}

			const ImGuiWindowFlags childFlags = ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse;
			if (ImGui::BeginChild("##DebugPreviewImage", ImVec2(availableWidth, height + ImGui::GetStyle().WindowPadding.y * 2.0f), ImGuiChildFlags_Borders, childFlags))
			{
				const ImVec2 origin = ImGui::GetCursorScreenPos();
				const float offsetX = (std::max)(0.0f, (ImGui::GetContentRegionAvail().x - width) * 0.5f);
				const ImVec2 imageMin(origin.x + offsetX, origin.y);
				const ImVec2 imageMax(imageMin.x + width, imageMin.y + height);

				//black backing so a texture's alpha (RGBA view) reads against a known color.
				ImGui::GetWindowDrawList()->AddRectFilled(imageMin, imageMax, IM_COL32(0, 0, 0, 255));

				if (preview.textureId)
				{
					ImGui::SetCursorScreenPos(imageMin);
					ImGui::Image(ImTextureRef(static_cast<ImTextureID>(preview.textureId)), ImVec2(width, height), ImVec2(0.0f, 0.0f), ImVec2(viewFractionX, viewFractionY));

					if (ImGui::IsItemHovered() && preview.previewWidth && preview.previewHeight)
					{
						const ImVec2 mouse = ImGui::GetIO().MousePos;
						const float u = (std::clamp)((mouse.x - imageMin.x) / width, 0.0f, 1.0f);
						const float v = (std::clamp)((mouse.y - imageMin.y) / height, 0.0f, 1.0f);
						ImGui::SetTooltip("Mip %u pixel %u, %u", preview.capturedFirstMip + preview.previewMip, static_cast<unsigned>(u * viewFractionX * (preview.previewWidth - 1)), static_cast<unsigned>(v * viewFractionY * (preview.previewHeight - 1)));
					}
				}
				else
				{
					const char* emptyText = "No capture yet";
					const ImVec2 textSize = ImGui::CalcTextSize(emptyText);
					ImGui::SetCursorScreenPos(ImVec2(imageMin.x + (width - textSize.x) * 0.5f, imageMin.y + (height - textSize.y) * 0.5f));
					ImGui::TextDisabled("%s", emptyText);
				}
			}
			ImGui::EndChild();
		}
	} //namespace

	void DrawDebug()
	{
		//keep the header visible while capture is off, and remember whether it was open.
		const bool debugViewsEnabled = Globals::gDebugViewsEnabled.load(std::memory_order_acquire);

		ImGui::BeginDisabled(!debugViewsEnabled);
		const bool debugViewsOpen = ImGui::CollapsingHeader("Debug Views###DebugTexturePreview");
		ImGui::EndDisabled();

		if (!debugViewsEnabled || !debugViewsOpen)
			return;

		ImGui::Indent(indentSpace);
		ImGui::Spacing();

		DebugTextureCapture::Selection selection = DebugTextureCapture::GetSelection();
		bool selectionChanged = false;

		//===================== source =====================
		int kindIndex = static_cast<int>(selection.kind);
		if (PropertyWidgets::Combo("View", "##DebugSourceKind", &kindIndex, "None\0Shader Target\0Render Pass\0Render Texture\0"))
		{
			selection.kind = static_cast<DebugTextureCapture::SourceKind>(kindIndex);
			selection.id.clear();
			selection.outputIndex = 0;
			selectionChanged = true;
		}

		std::vector<DebugSourceOption> options;
		const char* itemLabel = "Item";
		switch (selection.kind)
		{
		case DebugTextureCapture::SourceKind::ShaderTarget:
			options = BuildShaderTargetOptions();
			itemLabel = "Shader target";
			break;
		case DebugTextureCapture::SourceKind::RenderPass:
			options = BuildRenderPassOptions();
			itemLabel = "Render pass";
			break;
		case DebugTextureCapture::SourceKind::RenderTexture:
			options = BuildRenderTextureOptions();
			itemLabel = "Render texture";
			break;
		default:
			break;
		}

		if (selection.kind != DebugTextureCapture::SourceKind::None)
		{
			std::string preview = "Select...";
			for (const DebugSourceOption& option : options)
			{
				if (option.id == selection.id)
					preview = option.label;
			}
			if (options.empty())
				preview = "Nothing loaded";

			if (PropertyWidgets::BeginCombo(itemLabel, "##DebugSourceItem", preview.c_str()))
			{
				for (const DebugSourceOption& option : options)
				{
					const bool selected = option.id == selection.id;
					ImGui::BeginDisabled(!option.available);
					if (ImGui::Selectable(option.label.c_str(), selected) && !selected)
					{
						selection.id = option.id;
						selection.outputIndex = 0;
						selectionChanged = true;
					}
					ImGui::EndDisabled();
					if (selected)
						ImGui::SetItemDefaultFocus();
				}
				ImGui::EndCombo();
			}

			if (selection.kind == DebugTextureCapture::SourceKind::ShaderTarget)
			{
				int renderTargetSlot = static_cast<int>(selection.outputIndex);
				if (PropertyWidgets::SliderInt("Render target", "##DebugRenderTargetSlot", &renderTargetSlot, 0, D3D12_SIMULTANEOUS_RENDER_TARGET_COUNT - 1, "RT%d"))
				{
					selection.outputIndex = static_cast<uint32_t>(renderTargetSlot);
					selectionChanged = true;
				}
			}
			else if (selection.kind == DebugTextureCapture::SourceKind::RenderPass && !selection.id.empty())
			{
				const RenderPass::RenderPassDisk* renderPass = DatabaseRenderPasses::FindRenderPassByIdReadOnly(selection.id);
				if (renderPass)
				{
					const std::vector<DebugTextureCapture::OutputOption> outputs = DebugTextureCapture::GetRenderPassOutputs(*renderPass);
					std::string outputPreview = "Select...";
					if (selection.outputIndex < outputs.size())
						outputPreview = outputs[selection.outputIndex].label;

					if (PropertyWidgets::BeginCombo("Output", "##DebugRenderPassOutput", outputPreview.c_str()))
					{
						for (uint32_t outputIndex = 0; outputIndex < outputs.size(); ++outputIndex)
						{
							const bool selected = outputIndex == selection.outputIndex;
							if (ImGui::Selectable(outputs[outputIndex].label.c_str(), selected) && !selected)
							{
								selection.outputIndex = outputIndex;
								selectionChanged = true;
							}
						}
						ImGui::EndCombo();
					}
				}
			}

			int occurrence = static_cast<int>(selection.occurrence);
			ImGui::BeginDisabled(selection.everyOccurrence);
			if (PropertyWidgets::InputInt("Occurrence", "##DebugOccurrence", &occurrence))
			{
				selection.occurrence = static_cast<uint32_t>((std::max)(0, occurrence));
				selectionChanged = true;
			}
			ImGui::EndDisabled();
			if (ImGui::IsItemHovered(ImGuiHoveredFlags_AllowWhenDisabled))
				ImGui::SetTooltip("Which execution within a frame is copied; 0 is the first. Command lists recorded on several threads have no fixed order.");

			if (PropertyWidgets::Checkbox("Capture last", "##DebugEveryOccurrence", &selection.everyOccurrence))
				selectionChanged = true;
			if (ImGui::IsItemHovered())
				ImGui::SetTooltip("Copy every execution so the preview shows the last one of the frame. Costs one copy per execution.");

			if (PropertyWidgets::Checkbox("Live capture", "##DebugLiveCapture", &selection.live))
				selectionChanged = true;
			if (ImGui::IsItemHovered())
				ImGui::SetTooltip("Turn off to freeze the last captured image and stop recording copies.");
		}

		if (selectionChanged)
			DebugTextureCapture::SetSelection(selection);

		int channelIndex = static_cast<int>(DebugTextureCapture::GetChannelView());
		if (PropertyWidgets::Combo("Channels", "##DebugChannelView", &channelIndex, "RGBA\0RGB\0Red\0Green\0Blue\0Alpha\0"))
			DebugTextureCapture::SetChannelView(static_cast<DebugTextureCapture::ChannelView>(channelIndex));

		bool fullscreen = DebugTextureCapture::IsFullscreen();
		if (PropertyWidgets::Checkbox("Fullscreen preview", "##DebugFullscreenPreview", &fullscreen))
			DebugTextureCapture::SetFullscreen(fullscreen);
		if (ImGui::IsItemHovered())
			ImGui::SetTooltip("Draw the preview over the whole screen, behind the menu. It stays visible while the menu is closed.");

		//===================== information =====================
		DebugTextureCapture::PreviewInfo preview = DebugTextureCapture::GetPreview();

		//the slider spans the mips the capture holds: a runtime texture's whole chain, or the one mip a game RTV writes.
		if (preview.capturedMipLevels > 1)
		{
			int mipLevel = static_cast<int>(preview.capturedFirstMip + preview.previewMip);
			const int firstMip = static_cast<int>(preview.capturedFirstMip);
			const int lastMip = firstMip + static_cast<int>(preview.capturedMipLevels) - 1;
			if (PropertyWidgets::SliderInt("Mip level", "##DebugPreviewMip", &mipLevel, firstMip, lastMip, "Mip %d", ImGuiSliderFlags_AlwaysClamp))
			{
				DebugTextureCapture::SetPreviewMip(static_cast<uint32_t>(mipLevel - firstMip));
				preview = DebugTextureCapture::GetPreview();
			}
		}
		else if (preview.available && preview.mipLevels > 1)
		{
			PropertyWidgets::ReadOnlyText("Mip level", "##DebugPreviewMipFixed", "Mip " + std::to_string(preview.capturedFirstMip) + " (the mip the bound RTV writes; other mips of a game texture are in unknown states)");
		}

		ImGui::SeparatorText("Texture");
		if (!preview.sourceLabel.empty())
		{
			PropertyWidgets::ReadOnlyText("Source", "##DebugInfoSource", preview.sourceLabel);
			PropertyWidgets::ReadOnlyText("Resource", "##DebugInfoResource", (preview.resourceName.empty() ? std::string("(unnamed)") : preview.resourceName) + "  " + StringHelper::FormatUnsignedHex(preview.resourcePointer));
			PropertyWidgets::ReadOnlyText("Size", "##DebugInfoSize", std::to_string(preview.width) + " x " + std::to_string(preview.height) + ", array/depth " + std::to_string(preview.depthOrArraySize) + ", mips " + std::to_string(preview.mipLevels) + ", samples " + std::to_string(preview.sampleCount));
			PropertyWidgets::ReadOnlyText("Shown mip", "##DebugInfoShownMip", "Mip " + std::to_string(preview.capturedFirstMip + preview.previewMip) + ": " + std::to_string(preview.previewWidth) + " x " + std::to_string(preview.previewHeight));
			if (preview.viewFractionX < 1.0f || preview.viewFractionY < 1.0f)
				PropertyWidgets::ReadOnlyText("View region", "##DebugInfoViewRegion", StringHelper::Format("%.0f%% x %.0f%% of the texture (dynamic resolution); the preview shows only this part", preview.viewFractionX * 100.0f, preview.viewFractionY * 100.0f));
			PropertyWidgets::ReadOnlyText("Resource format", "##DebugInfoResourceFormat", FormatName(preview.resourceFormat));
			PropertyWidgets::ReadOnlyText("View format", "##DebugInfoViewFormat", FormatName(preview.viewFormat));
			std::string copiedText = "mip " + std::to_string(preview.capturedFirstMip);
			if (preview.capturedMipLevels > 1)
				copiedText = "mips " + std::to_string(preview.capturedFirstMip) + "-" + std::to_string(preview.capturedFirstMip + preview.capturedMipLevels - 1);
			PropertyWidgets::ReadOnlyText("State", "##DebugInfoState", preview.sourceState + " (" + copiedText + ", slice 0 copied)");

			std::string captureText = std::to_string(preview.captureCount) + " captures";
			if (preview.lastCaptureFrame)
				captureText += ", last " + std::to_string(preview.currentFrame - preview.lastCaptureFrame) + " frames ago";
			PropertyWidgets::ReadOnlyText("Captures", "##DebugInfoCaptures", captureText);
		}
		else if (selection.kind != DebugTextureCapture::SourceKind::None && !selection.id.empty())
		{
			ImGui::TextDisabled("Waiting for the selected source to execute.");
		}
		else
		{
			ImGui::TextDisabled("Choose a shader target, render pass, or render texture to preview.");
		}

		if (selection.kind != DebugTextureCapture::SourceKind::None)
			PropertyWidgets::ReadOnlyText("Executions", "##DebugInfoExecutions", std::to_string(preview.occurrencesLastFrame) + " last frame");

		if (!preview.status.empty())
			ImGui::TextColored(ImVec4(1.0f, 0.7f, 0.3f, 1.0f), "%s", preview.status.c_str());

		//===================== preview =====================
		DrawPreviewImage(preview);

		ImGui::Unindent(indentSpace);
	}

	void DrawDebugFullscreenPreview()
	{
		if (!DebugTextureCapture::IsFullscreen())
			return;

		const DebugTextureCapture::PreviewInfo preview = DebugTextureCapture::GetPreview();
		if (!preview.textureId)
			return;

		//the background list draws under every window, so the menu stays usable on top.
		const ImVec2 displaySize = ImGui::GetIO().DisplaySize;
		ImDrawList* drawList = ImGui::GetBackgroundDrawList();
		drawList->AddRectFilled(ImVec2(0.0f, 0.0f), displaySize, IM_COL32(0, 0, 0, 255));
		drawList->AddImage(ImTextureRef(static_cast<ImTextureID>(preview.textureId)), ImVec2(0.0f, 0.0f), displaySize, ImVec2(0.0f, 0.0f),
			ImVec2((std::clamp)(preview.viewFractionX, 1.0e-3f, 1.0f), (std::clamp)(preview.viewFractionY, 1.0e-3f, 1.0f)));
	}
} //namespace ShaderInjectorGUI

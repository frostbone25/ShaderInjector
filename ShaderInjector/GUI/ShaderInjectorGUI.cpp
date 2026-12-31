//ShaderInjectorGUI.cpp
#include "ShaderInjectorGUI.h"

#include <algorithm>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <mutex>
#include <vector>

//3RD Party
#include "imgui.h"

//custom
#include "HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "Hash/Hash.h"
#include "Globals.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "ModifiedShader/ModifiedShaderCreation.h"
#include "DebugView/DebugTextureCapture.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "RenderPass/RenderPassRuntime.h"
#include "ShaderDiscovery/ShaderAutomaticDiscovery.h"
#include "StringHelper.h"
#include "GUI/ShaderInjectorGUITooltips.h"
#include "Input/Keycodes.h"
#include "Integration/reLink/sdk/ImGuiOverlay.hpp"
#include "ShaderInjectorVersion.h"

namespace
{
	bool DrawKeycodeCombo(const char* label, std::atomic<int>& binding)
	{
		const int keycode = binding.load();
		std::string preview;
		if (keycode & RF_KEY_CTRL) preview += "Ctrl + ";
		if (keycode & RF_KEY_SHIFT) preview += "Shift + ";
		if (keycode & RF_KEY_ALT) preview += "Alt + ";
		preview += keycode ? Keycodes::KeycodeToString(keycode & 255) : "Unassigned";
		bool changed = false;

		//scope the hidden combo ID by its label so the two hotkey controls stay independent.
		ImGui::PushID(label);
		if (PropertyWidgets::BeginCombo(label, "##Keycode", preview.c_str()))
		{
			for (const Keycodes::KeycodeOption& option : Keycodes::SelectableKeycodes())
			{
				const bool selected = keycode == option.value;
				const std::string optionLabel = option.name + " (" + std::to_string(option.value) + ")";

				if (ImGui::Selectable(optionLabel.c_str(), selected))
				{
					binding = option.value;
					changed = true;
				}

				if (selected)
					ImGui::SetItemDefaultFocus();
			}

			ImGui::EndCombo();
		}

		ImGui::PopID();

		return changed;
	}
} //namespace

namespace ShaderInjectorGUI
{
	std::string runtimeLogText;

	static bool injectorDeveloperSettings = false;

	void DrawMainWindow(const MainWindowContext& context)
	{
		if (!context.showWindow || !*context.showWindow)
			return;

		ImGuiWindowFlags flags = ImGuiWindowFlags_NoCollapse;

		ImGui::SetNextWindowSize(ImVec2(600, 600), ImGuiCond_FirstUseEver);
		ImGui::SetNextWindowPos(ImVec2(25, 25), ImGuiCond_FirstUseEver);

		std::string windowTitle = std::string("Shader Injector v") + SHADER_INJECTOR_VERSION_STRING;

		//shader injector window start
		if (ImGui::Begin(windowTitle.c_str(), context.showWindow, flags))
		{
			rf::ImGuiOverlay::CenterWindow();
			//fps counter
			if (context.framesPerSecondCounterActive)
				ImGui::Text("FPS: %.1f (%.4fms)", context.framesPerSecond, context.frameTimeMilliseconds);

			//injector enable checkbox
			bool injectorEnabled = Globals::gShaderInjectorEnabled.load(std::memory_order_acquire);

			if (PropertyWidgets::Checkbox("Injector Enabled", "##InjectorEnabled", &injectorEnabled))
				Globals::gShaderInjectorEnabled.store(injectorEnabled, std::memory_order_release);
			const char* injectorStatus = "Disabled!";

			if (context.injectorEnabled)
				injectorStatus = "Enabled!";

			ImGui::SameLine();
			ImGui::TextUnformatted(injectorStatus);

			//keep the mode selector available in both views, directly below injector status and fps.
			int menuModeIndex = 0;

			if (Globals::gShaderInjectorAdvancedMode)
				menuModeIndex = 1;

			//draw the label first and hide the combo's own label so the control sits on its right.
			if (PropertyWidgets::Combo("Mode", "##MenuMode", &menuModeIndex, "Basic\0Advanced\0"))
			{
				Globals::gShaderInjectorAdvancedMode = menuModeIndex == 1;

				//persist mode changes immediately so the next launch uses the selected view.
				if (!ShaderInjectorIO::WriteInjectorMenuMode(Globals::gShaderInjectorAdvancedMode))
					WriteToRuntimeLogError("Could not save MenuMode to ShaderInjector.ini.");
			}

			//keep injector settings first and available in both menu modes.
			if (ImGui::CollapsingHeader("Injector Settings"))
			{
				ImGui::Indent(indentSpace);
				ImGui::Spacing();

				DrawKeycodeCombo("Toggle Injector", Globals::keyToggleShaderInjector);
				DrawKeycodeCombo("Toggle Menu", Globals::keyOpenShaderInjectorGUI);

				if (PropertyWidgets::DragFloat("Menu Scale", "##MenuScale", &Globals::gShaderInjectorGUIScale, 0.05f, 0.5f, 4.0f, "%.2fx", ImGuiSliderFlags_AlwaysClamp))
					Globals::gShaderInjectorGUIScale = (std::clamp)(Globals::gShaderInjectorGUIScale, 0.5f, 4.0f);

				if (ImGui::IsItemDeactivatedAfterEdit() && !ShaderInjectorIO::WriteInjectorMenuScale(Globals::gShaderInjectorGUIScale))
					WriteToRuntimeLogError("Could not save MenuScale to ShaderInjector.ini.");

				bool instantTooltips = Globals::gInstantTooltips;

				if (PropertyWidgets::Checkbox("Instant Tooltips", "##InstantTooltips", &instantTooltips))
				{
					//apply the choice for this session even when the file cannot be written.
					Globals::gInstantTooltips = instantTooltips;

					if (!ShaderInjectorIO::WriteInjectorInstantTooltips(instantTooltips))
						WriteToRuntimeLogError("Could not save InstantTooltips to ShaderInjector.ini.");
				}
				if (ImGui::IsItemHovered())
					ImGui::SetTooltip("Shows setting descriptions as soon as the mouse is over them.\nTurn this off to wait a moment before they show.");

				if (PropertyWidgets::Checkbox("Fast Shader Compiling", "##FastShaderCompilation", &Globals::gFastShaderCompilation))
				{
					DatabaseModifiedShaders::RefreshCompileWorkerCount();

					if (!ShaderInjectorIO::WriteInjectorFastShaderCompilation(Globals::gFastShaderCompilation))
						WriteToRuntimeLogError("Could not save FastShaderCompilation to ShaderInjector.ini.");
				}
				if (ImGui::IsItemHovered())
					ImGui::SetTooltip("Uses more of your CPU to compile shaders sooner. The game can stutter while it is compiling.\nLeave this off if the game stutters or freezes when you change presets.");

				//advanced settings share the same values persisted by save settings.
				if (Globals::gShaderInjectorAdvancedMode)
				{
					ImGui::SeparatorText("RenderDoc");
					PropertyWidgets::Checkbox("Enabled", "##RenderDocIntegrationEnabled", &Globals::gRenderDocIntegrationEnabled);
					PropertyWidgets::Checkbox("Auto Attach", "##RenderDocAutoAttachEnabled", &Globals::gRenderDocAutoAttachEnabled);

					ImGui::SeparatorText("Performance Telemetry");
					PropertyWidgets::Checkbox("Enabled", "##PerformanceTelemetryEnabled", &Globals::gPerformanceTelemetryEnabled);

					ImGui::SeparatorText("Debug Views");
					bool debugViewsEnabled = Globals::gDebugViewsEnabled.load(std::memory_order_acquire);
					if (PropertyWidgets::Checkbox("Enabled", "##DebugViewsEnabled", &debugViewsEnabled))
					{
						Globals::gDebugViewsEnabled.store(debugViewsEnabled, std::memory_order_release);

						//turning it off stops capture hooks and closes the fullscreen preview.
						if (!debugViewsEnabled)
							DebugTextureCapture::Disable();
					}
					if (ImGui::IsItemHovered())
						ImGui::SetTooltip("Shows the Debug Views texture preview. Render targets the game created while this was off may not resolve until it recreates them; enable it and Save Settings to have it from startup.");
					ImGui::Spacing();
				}

				const float settingsButtonWidth = (ImGui::GetContentRegionAvail().x - ImGui::GetStyle().ItemSpacing.x) * 0.5f;

				if (ImGui::Button("Save Settings", ImVec2(settingsButtonWidth, 0)))
				{
					if (ShaderInjectorIO::WriteInjectorSettings())
						WriteToRuntimeLogSuccess("Saved ShaderInjector.ini.");
					else
						WriteToRuntimeLogError("Could not save ShaderInjector.ini.");
				}

				ImGui::SameLine();

				if (ImGui::Button("Open Settings File", ImVec2(settingsButtonWidth, 0)) && !ShaderInjectorIO::OpenFile(ShaderInjectorIO::GetInjectorSettingsPath()))
					WriteToRuntimeLogError("Could not open ShaderInjector.ini.");

				ImGui::Unindent(indentSpace);
			}

			//set in HookD3D12, wires up an event that calls DrawShaderInjectorMenu()
			if (context.drawMenu)
				context.drawMenu();

			//diagnostics stay available in advanced mode.
			if (Globals::gShaderInjectorAdvancedMode)
			{
				if (ImGui::CollapsingHeader("Runtime Log"))
				{
					ImGui::Indent(indentSpace);
					ImGui::Spacing();

					if (ImGui::Button("Clear Log"))
						ClearRuntimeLog();

					ImGui::SameLine();

					if (ImGui::Button("Open Logs Folder") && !ShaderInjectorIO::OpenDirectory(ShaderInjectorIO::GetLogsDirectory()))
						WriteToRuntimeLogError("Could not open the logs folder.");

					if (context.runtimeLogText)
					{
						const std::string runtimeLogSnapshot = GetRuntimeLogSnapshot();
						ImGui::TextUnformatted(runtimeLogSnapshot.c_str());
					}

					ImGui::Unindent(indentSpace);
				}
			}
		}
		//window end

		ImGui::End();
	}

	void DrawShaderInjectorMenu()
	{
		//reuse the existing editor so edits and pending changes survive switching between views.
		if (!Globals::gShaderInjectorAdvancedMode)
		{
			DrawShaderConfiguration();
			return;
		}

		DrawShaderConfiguration();

		//separate advanced tools from the configuration controls shared by both modes.
		ImGui::Spacing();
		ImGui::SeparatorText("Advanced");

		DrawModifiedShaders();
		DrawShaderTargets();
		DrawShaderPatches();
		DrawShaderResources();
		DrawRenderPasses();
		DrawShaderCompilerSettings();
		DrawShaderInspector();
		DrawDebug();
		DrawPerformanceMetrics();
		DrawRenderDoc();
	}
} //namespace ShaderInjectorGUI

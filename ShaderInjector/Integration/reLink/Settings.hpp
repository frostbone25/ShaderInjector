#pragma once

#include <atomic>

#include "sdk/ImGuiOverlay.hpp"
#include "Globals.h"
#include "HookD3D12/HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "ShaderInjectorVersion.h"

namespace ShaderInjectorSettings
{
	inline int Read(int* values, uint32_t count) noexcept
	{
		if (!values || count != 1) return 0;
		values[0] = Globals::gShaderInjectorEnabled.load();
		return 1;
	}

	inline int Save(const int*, const int* values, uint32_t count) noexcept
	{
		if (!values || count != 1 || (values[0] != 0 && values[0] != 1)) return 0;
		if (!ShaderInjectorIO::WriteInjectorEnabled(values[0] != 0)) return 0;
		HookD3D12::MarkShaderTargetApplyDirty();
		return 1;
	}

	inline std::atomic<bool> managedKeys{};
	inline std::atomic<unsigned> pendingMenu{};

	inline void ToggleInjection() noexcept
	{
		auto& enabled = Globals::gShaderInjectorEnabled;
		bool previous = enabled.load();
		while (!enabled.compare_exchange_weak(previous, !previous)) {}
		HookD3D12::MarkShaderTargetApplyDirty();
	}

	// Apply requests on the render thread, where ImGui owns the frame.
	inline void ProcessShortcut()
	{
		const auto request = pendingMenu.exchange(0);
		if (request == RF_PAGE_CONTROLLER)
		{
			Globals::gShowShaderInjectorGUI = true;
			rf::ImGuiOverlay::RequestCursor();
		}
		else if (request == RF_PAGE_KEYBOARD)
			Globals::gShowShaderInjectorGUI = !Globals::gShowShaderInjectorGUI;
	}

	// While the overlay cannot draw, a request can only close the menu. An open
	// menu keeps input away from the game, so it must not get stuck.
	inline void ProcessShortcutWithoutOverlay()
	{
		if (pendingMenu.exchange(0)) Globals::gShowShaderInjectorGUI = false;
	}

	template<auto& binding, auto save, auto press>
	inline int Shortcut(int code, const wchar_t*, wchar_t*, uint32_t) noexcept
	{
		if (code == RF_HOTKEY_READ) return binding.load();
		if (code == RF_HOTKEY_PRESS) { press(); return 0; }
		return code >= 0 && save(code) ? code : -1;
	}

	inline void ToggleMenu() { pendingMenu = RF_PAGE_KEYBOARD; }
	inline void OpenWithController() { pendingMenu = RF_PAGE_CONTROLLER; }

	inline bool Register(const RF_DualHost* host)
	{
		using Editor = rf::ImGuiOverlay;
		if (!Editor::Attach(host) || !host->registerPage) return false;
		static const wchar_t* const choices[] = {L"Off", L"On"};
		static const RF_PageField fields[] = {
			{L"injection", L"Shader Injection", L"Apply shader replacements and lighting changes. Turn off to see the original rendering while keeping the shader editor available.",
			 RF_PAGE_TOGGLE | RF_PAGE_SWITCH, choices, 2, 1},
			Editor::Button(L"overlay", L"Open Shader Editor", L"Open the editor with a controller or mouse."),
			{L"openMenuKey", L"Editor Keyboard Shortcut", L"Choose a key to open or close the shader editor. You can also hold Ctrl, Shift, or Alt.",
			 RF_PAGE_KEYBOARD, nullptr, 0, VK_INSERT,
			 Shortcut<Globals::keyOpenShaderInjectorGUI, ShaderInjectorIO::WriteInjectorMenuKey, ToggleMenu>},
			{L"openMenuPad", L"Editor Controller Shortcut", L"Choose one or two buttons to open the shader editor with the controller cursor.",
			 RF_PAGE_CONTROLLER, nullptr, 0, 0,
			 Shortcut<Globals::padOpenShaderInjectorGUI, ShaderInjectorIO::WriteInjectorMenuPad, OpenWithController>},
			{L"toggleKey", L"Injection Keyboard Shortcut", L"Choose a key to turn shader injection on or off during gameplay. Close the shader editor first.",
			 RF_PAGE_KEYBOARD, nullptr, 0, VK_DELETE,
			 Shortcut<Globals::keyToggleShaderInjector, ShaderInjectorIO::WriteInjectorToggleKey, ToggleInjection>},
			{L"rebuildCache", nullptr, nullptr, RF_PAGE_REBUILD_SHADER_CACHE}
		};
		static const RF_SettingsPage page{
			sizeof(RF_SettingsPage), RF_SETTINGS_PAGE_V1, L"shaderinjector", L"Shader Injector",
			L"Toggle shader injection, edit shortcuts, or open the shader editor.", L"frostbone25",
			L"" SHADER_INJECTOR_VERSION_STRING, L"graphics", fields, 1, 6, Read, Save};
		managedKeys = host->registerPage(&page) != 0;
		if (managedKeys) return true;

		static const auto shortcuts = [] {
			auto copy = page;
			copy.count = 5;
			return copy;
		}();
		managedKeys = host->registerPage(&shortcuts) != 0;
		if (managedKeys) return true;

		static const auto basic = [] {
			auto copy = page;
			copy.count = 2;
			copy.description = L"Toggle shader injection or open the shader editor.";
			return copy;
		}();
		if (host->registerPage(&basic)) return true;
		return Editor::Register(host, page.id, page.name, page.author, page.productVersion, page.icon, fields[1].label, fields[1].help);
	}
}

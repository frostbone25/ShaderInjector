#include "Integration/reLink/Settings.hpp"
#include <cassert>
#include <cstdio>
#include <filesystem>
#include "inicpp.h"

void ShaderInjectorIO::WriteToLogFile(const std::string&) {}
void ShaderInjectorIO::WriteToLogFileWarning(const std::string&) {}
void ShaderInjectorIO::WriteToLogFileError(const std::string&) {}

static int refreshes;
void HookD3D12::MarkShaderTargetApplyDirty() { ++refreshes; }
static std::string settingsPath = "test-settings.ini";
std::string ShaderInjectorIO::GetInjectorSettingsPath() { return settingsPath; }

// Install folders can hold any character or pass MAX_PATH. Defaults must seed there, load, and survive a save.
static void TestSettingsFolder(const std::filesystem::path& folder)
{
	using namespace ShaderInjectorIO;
	const auto previous = settingsPath;
	settingsPath = (std::filesystem::absolute(folder) / "ShaderInjector.ini").u8string();
	assert(std::filesystem::create_directories(FileSystemPath(settingsPath).parent_path()));
	assert(WriteTextFile(settingsPath + ".defaults", "[InjectorSettings]\r\nOpenMenuKey=70\r\nToggleInjectorKey=71\r\n[Other]\r\nKeep=123\r\n"));
	assert(ReadInjectorSettings() && FileExists(settingsPath));
	assert(Globals::keyOpenShaderInjectorGUI == 70 && Globals::keyToggleShaderInjector == 71);
	assert(Globals::gInstantTooltips && WriteInjectorInstantTooltips(false) && !Globals::gInstantTooltips);
	assert(WriteInjectorFastShaderCompilation(true) && WriteInjectorMenuKey(72));
	std::string text;
	ini::IniFile disk;
	assert(ReadTextFile(settingsPath, text));
	disk.decode(text);
	assert(disk["InjectorSettings"]["OpenMenuKey"].as<int>() == 72 && disk["InjectorSettings"]["ToggleInjectorKey"].as<int>() == 71);
	assert(disk["ShaderCompiler"]["FastShaderCompilation"].as<bool>() && disk["Other"]["Keep"].as<int>() == 123);
	assert(!disk["InjectorSettings"]["InstantTooltips"].as<bool>());
	Globals::gInstantTooltips = true;
	assert(ReadInjectorSettings() && !Globals::gInstantTooltips);
	settingsPath = previous;
	Globals::keyOpenShaderInjectorGUI = VK_INSERT;
	Globals::keyToggleShaderInjector = VK_DELETE;
	Globals::gFastShaderCompilation = false;
	Globals::gInstantTooltips = true;
}

static const RF_SettingsPage* registered;
void TestSettings(RF_DualHost host)
{
	using namespace ShaderInjectorIO;
	TestSettingsFolder(L"Spiele M\u00fcller \u30b2\u30fc\u30e0");
	TestSettingsFolder(std::filesystem::path(std::wstring(120, L'x')) / std::wstring(120, L'y'));
	const auto path = GetInjectorSettingsPath();
	assert(!FileExists(path));
	assert(WriteTextFile(path + ".defaults", "[InjectorSettings]\nOpenMenuKey=45\nMenuOpen=false\n[Other]\nKeep=123\n"));
	assert(ReadInjectorSettings() && FileExists(path));
	assert(WriteTextFile(path + ".defaults", "[InjectorSettings]\nOpenMenuKey=70\n"));
	assert(ReadInjectorSettings() && Globals::keyOpenShaderInjectorGUI == VK_INSERT);
	host.registerPage = [](const RF_SettingsPage* p) { registered = p; return 1; };
	assert(ShaderInjectorSettings::Register(&host));
	assert(registered && registered->version == RF_SETTINGS_PAGE_V1 && registered->preferences == 1);
	assert(registered->count == 6 && ShaderInjectorSettings::managedKeys);
	const auto& page = *registered;
	const auto& rebuild = page.fields[5];
	assert(rebuild.flags == RF_PAGE_REBUILD_SHADER_CACHE && !rebuild.action && !rebuild.choices);
	for (uint32_t i = 0; i < 5; ++i)
	{
		assert(wcslen(page.fields[i].label) <= 32);
		assert(!wcsstr(page.fields[i].label, L"ImGui"));
		assert(!wcsstr(page.fields[i].help, L"ImGui"));
	}
	assert(wcsstr(page.fields[2].help, L"open or close the shader editor"));
	const auto call = [&](int row, int code) { return page.fields[row].action(code, nullptr, nullptr, 0); };
	assert(page.fields[2].flags == RF_PAGE_KEYBOARD && call(2, RF_HOTKEY_READ) == VK_INSERT);
	assert(page.fields[3].flags == RF_PAGE_CONTROLLER && call(3, RF_HOTKEY_READ) == 0);
	assert(page.fields[4].flags == RF_PAGE_KEYBOARD && call(4, RF_HOTKEY_READ) == VK_DELETE);
	int on = 1, off = 0, invalid = 2, current = -1;
	assert(page.read(&current, 1) && current == on);
	assert(!page.save(&on, &invalid, 1));
	assert(page.save(&on, &off, 1) && !Globals::gShaderInjectorEnabled && refreshes == 1);
	rf::ImGuiOverlay::Ready(true);
	assert(page.fields[1].action(0, nullptr, nullptr, 0) == 0 && rf::ImGuiOverlay::Active());
	rf::ImGuiOverlay::Ready(false);
	assert(!rf::ImGuiOverlay::Active() && !Globals::gShaderInjectorEnabled);
	constexpr int key = RF_KEY_CTRL | RF_KEY_SHIFT | VK_F8;
	constexpr int pad = RF_PAD_L1 | RF_PAD_R3;
	assert(call(2, key) == key && call(3, pad) == pad && call(4, VK_F9) == VK_F9);
	ini::IniFile disk;
	disk.load(path);
	assert(!disk["InjectorSettings"]["InjectorEnabled"].as<bool>());
	assert(disk["InjectorSettings"]["OpenMenuKey"].as<int>() == key);
	assert(disk["InjectorSettings"]["OpenMenuController"].as<int>() == pad);
	assert(!disk["InjectorSettings"]["MenuOpen"].as<bool>() && disk["Other"]["Keep"].as<int>() == 123);
	Globals::gShaderInjectorEnabled = true;
	Globals::keyOpenShaderInjectorGUI = VK_INSERT;
	Globals::keyToggleShaderInjector = VK_DELETE;
	Globals::padOpenShaderInjectorGUI = 0;
	assert(ReadInjectorSettings() && !Globals::gShaderInjectorEnabled);
	assert(call(2, RF_HOTKEY_READ) == key && call(3, RF_HOTKEY_READ) == pad && call(4, RF_HOTKEY_READ) == VK_F9);
	assert(SetFileAttributesA(path.c_str(), FILE_ATTRIBUTE_READONLY));
	assert(!page.save(&off, &on, 1) && !Globals::gShaderInjectorEnabled && refreshes == 1);
	assert(call(2, VK_INSERT) == -1 && Globals::keyOpenShaderInjectorGUI == key);
	assert(call(3, 0) == -1 && Globals::padOpenShaderInjectorGUI == pad);
	assert(SetFileAttributesA(path.c_str(), FILE_ATTRIBUTE_NORMAL));
	assert(call(2, VK_INSERT) == VK_INSERT && call(4, VK_DELETE) == VK_DELETE);
	assert(page.save(&off, &on, 1) && Globals::gShaderInjectorEnabled && refreshes == 2);
	assert(call(4, RF_HOTKEY_PRESS) == 0 && !Globals::gShaderInjectorEnabled && refreshes == 3);
	Globals::gShowShaderInjectorGUI = false;
	assert(call(2, RF_HOTKEY_PRESS) == 0 && !Globals::gShowShaderInjectorGUI);
	ShaderInjectorSettings::ProcessShortcut();
	assert(Globals::gShowShaderInjectorGUI && !rf::ImGuiOverlay::Requested());
	// Without an overlay, both shortcuts close the menu and neither can open it.
	for (int row : {2, 3})
	{
		Globals::gShowShaderInjectorGUI = true;
		assert(call(row, RF_HOTKEY_PRESS) == 0);
		ShaderInjectorSettings::ProcessShortcutWithoutOverlay();
		assert(!Globals::gShowShaderInjectorGUI);
		assert(call(row, RF_HOTKEY_PRESS) == 0);
		ShaderInjectorSettings::ProcessShortcutWithoutOverlay();
		ShaderInjectorSettings::ProcessShortcut();
		assert(!Globals::gShowShaderInjectorGUI);
	}
	Globals::gShowShaderInjectorGUI = false;
	rf::ImGuiOverlay::Ready(true);
	assert(call(3, RF_HOTKEY_PRESS) == 0);
	ShaderInjectorSettings::ProcessShortcut();
	assert(Globals::gShowShaderInjectorGUI && rf::ImGuiOverlay::Active());
	rf::ImGuiOverlay::Ready(false);
	assert(call(3, 0) == 0 && !Globals::padOpenShaderInjectorGUI);
	host.registerPage = [](const RF_SettingsPage* p) { registered = p; return int(p->count <= 5); };
	assert(ShaderInjectorSettings::Register(&host));
	assert(registered->count == 5 && ShaderInjectorSettings::managedKeys);
	host.registerPage = [](const RF_SettingsPage* p) { registered = p; return int(p->count <= 2); };
	ShaderInjectorSettings::Register(&host);
	assert(registered->count == 2 && !ShaderInjectorSettings::managedKeys);
	host.registerPage = [](const RF_SettingsPage* p) { registered = p; return int(p->count == 1); };
	ShaderInjectorSettings::Register(&host);
	assert(registered->count == 1 && registered->fields[0].action && !ShaderInjectorSettings::managedKeys);
	host.registerPage = [](const RF_SettingsPage*) { return 0; };
	assert(!ShaderInjectorSettings::Register(&host));
	std::puts("Shader injection, keyboard and pad shortcuts, persistence, failed saves, and legacy fallback passed.");
}

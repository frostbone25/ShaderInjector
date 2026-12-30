#include "Integration/reLink/sdk/ImGuiOverlay.hpp"
#include <cassert>
#include <cstdio>

using Editor = rf::ImGuiOverlay;
static const RF_SettingsPage* page;
static RF_OverlayPointer pointer;
static bool owner;
static int state;
static int32_t wheelX;
static bool legacy;
extern "C" __declspec(dllexport) uint64_t RF_RequestOverlayCursor(uint32_t version)
{
	assert(version == RF_OVERLAY_UI_V1 && !owner);
	owner = true;
	return 7;
}
static int ReadFrame(uint64_t id, const RF_OverlayView* view, RF_OverlayPointer* out)
{
	assert(id == 7 && owner);
	*out = pointer;
	if (!view->focused) return int(RF_OVERLAY_CLOSED);
	return view->mouseUsed ? int(RF_OVERLAY_RELEASED) : state;
}

extern "C" __declspec(dllexport) const RF_OverlayUI* RF_GetOverlayUI(uint32_t version)
{
	static RF_OverlayUI api{
		sizeof(RF_OverlayUI), RF_OVERLAY_UI_V1,
		[]() -> uint64_t { owner = true; return 7; },
		ReadFrame,
		[](uint64_t id) { return int(owner && id == 7); },
		[](uint64_t id) { assert(id == 7); owner = false; },
		[](uint64_t id, const RF_OverlayView* view, RF_OverlayPointer* out, int32_t* horizontal) {
			assert(!legacy);
			*horizontal = wheelX;
			return ReadFrame(id, view, out);
		}
	};
	api.size = legacy ? offsetof(RF_OverlayUI, frame2D) : sizeof(api);
	return version == api.version ? &api : nullptr;
}

// Exercise the renderer contract without importing any reLink implementation.
static bool bridgeAvailable, malformed, extraInputs;
static uint32_t openCount;
static int draws, handoffs;
extern "C" __declspec(dllexport) const RF_OverlayBridge* RF_GetOverlayBridge(uint32_t version)
{
	static RF_OverlayBridge service{
		sizeof(RF_OverlayBridge), RF_OVERLAY_BRIDGE_V1,
		[](uint64_t id, const RF_OverlayView* view, const RF_OverlayTarget* t) {
			assert(t->version == RF_OVERLAY_TARGET_V1 && t->size >= sizeof(*t));
			assert(t->buttonCount == ImGuiMouseButton_COUNT && t->move && t->button && t->release);
			RF_OverlayPointer point{};
			const int result = ReadFrame(id, view, &point);
			if (result != RF_OVERLAY_CURSOR) {
				if (result != RF_OVERLAY_PENDING) t->release(t->context);
				return result;
			}
			auto ctx = t->context;
			t->showCursor(ctx, !point.visible);
			if (point.visible) t->move(ctx, point.x, point.y);
			for (uint32_t i = 0; i < t->buttonCount; ++i) {
				const auto bit = 1u << i;
				if ((point.pressed | point.released) & bit) t->button(ctx, i, (point.down & bit) != 0);
			}
			if (wheelX || point.wheel) t->wheel(ctx, float(wheelX), float(point.wheel));
			if (extraInputs) {
				assert(t->key(ctx, VK_CONTROL, 1) && t->key(ctx, 'K', 1));
				assert(!t->key(ctx, 999, 1));
				t->button(ctx, 4, 1);
				t->text(ctx, 'k');
				extraInputs = false;
			}
			return result;
		},
		[](uint64_t id, uint32_t count, const RF_OverlayTarget* t) {
			assert(id == 7 && owner);
			openCount = count;
			if (!count) { t->release(t->context); return 0; }
			t->circle(t->context, 100, 100, 7, 0xffff00ff, 2);
			t->line(t->context, 90, 100, 110, 100, 0xffffffff, 1);
			++draws;
			return 1;
		},
		[](uint64_t id, const RF_OverlayMouse* event) {
			assert(id == 7 && owner && event->size >= sizeof(*event));
			if (event->kind == RF_MOUSE_DOWN || event->wheelX || event->wheelY) {
				++handoffs;
				return int(RF_MOUSE_HANDOFF);
			}
			return int(RF_MOUSE_SUPPRESS);
		}
	};
	service.size = malformed ? 8 : sizeof(service);
	return bridgeAvailable && version == service.version ? &service : nullptr;
}

void TestSettings(RF_DualHost host);

int main()
{
	RF_DualHost host{sizeof(host), RF_DUAL_V1, nullptr, nullptr,
		[](const RF_SettingsPage* p) { page = p; return 1; }};
	assert(!Editor::Attach(&host));
	host.module = GetModuleHandleW(nullptr);
	TestSettings(host);
	assert(Editor::Register(&host, L"test", L"Test", L"Test", L"1", L"graphics", L"Open", L"Test"));
	auto launch = [] { return page->fields[0].action(0, nullptr, nullptr, 0) == 0; };
	assert(!launch());
	Editor::Ready(true);
	assert(launch() && !launch());
	bool visible = false;
	ImGui::CreateContext();
	auto& io = ImGui::GetIO();
	io.IniFilename = nullptr;
	io.DisplaySize = ImVec2(800, 600);
	io.DeltaTime = 1.f / 60;
	unsigned char* pixels;
	int width, height;
	io.Fonts->GetTexDataAsRGBA32(&pixels, &width, &height);
	int forwarded = 0;
	auto mouse = [&](UINT msg, WPARAM key = 0, LPARAM pos = 0) {
		LRESULT result{};
		return Editor::Handle(nullptr, msg, key, pos, VK_INSERT,
			[&](HWND, UINT event, WPARAM, LPARAM) {
				++forwarded;
				if (event == WM_LBUTTONDOWN || event == WM_LBUTTONUP)
					io.AddMouseButtonEvent(0, event == WM_LBUTTONDOWN);
			}, result);
	};
	bool checked = false;
	float value = 0, scroll = 0, scrollX = 0, wheelY = 0;
	auto frame = [&] {
		assert(Editor::BeginFrame(visible, true));
		ImGui::NewFrame();
		ImGui::SetNextWindowPos(ImVec2(0, 0));
		ImGui::SetNextWindowSize(io.DisplaySize);
		ImGui::Begin("Test", nullptr, ImGuiWindowFlags_HorizontalScrollbar);
		Editor::CenterWindow();
		ImGui::SetCursorScreenPos(ImVec2(392, 292));
		ImGui::Checkbox("Toggle", &checked);
		ImGui::SetCursorScreenPos(ImVec2(350, 350));
		ImGui::SetNextItemWidth(280);
		ImGui::SliderFloat("Value", &value, 0, 1);
		ImGui::Dummy(ImVec2(1500, 1100));
		scrollX = ImGui::GetScrollX();
		wheelY = io.MouseWheel;
		scroll = ImGui::GetScrollY();
		ImGui::End();
		Editor::EndFrame(true, visible);
		ImGui::Render();
	};
	state = RF_OVERLAY_PENDING;
	assert(!Editor::BeginFrame(visible, true) && owner);
	Editor::EndFrame(false, visible);
	state = RF_OVERLAY_CURSOR;
	pointer = {400, 300, 0, 1, 1};
	frame();
	frame();
	assert(!checked && !io.MouseDrawCursor);
	pointer.pressed = pointer.down = RF_POINTER_PRIMARY;
	frame();
	pointer.pressed = pointer.down = 0;
	pointer.released = RF_POINTER_PRIMARY;
	frame();
	assert(checked);
	pointer = {400, 360, 0, 1, 1};
	frame();
	pointer.pressed = pointer.down = RF_POINTER_PRIMARY;
	frame();
	const auto start = value;
	pointer.pressed = 0;
	pointer.x += 125;
	frame();
	assert(value > start + .25f && io.MouseDown[0]);
	const auto dragged = value;
	assert(mouse(WM_MOUSEMOVE, 0, MAKELPARAM(100, 100)));
	assert(mouse(WM_MOUSEMOVE, 0, MAKELPARAM(700, 550)));
	assert(mouse(WM_LBUTTONUP) && mouse(WM_MOUSELEAVE));
	frame();
	assert(owner && Editor::Requested() && !io.MouseDrawCursor && !forwarded);
	assert(io.MouseDown[0] && value == dragged && io.MousePos.x == pointer.x && io.MousePos.y == pointer.y);
	pointer = {};
	pointer.released = RF_POINTER_PRIMARY;
	frame();
	assert(!io.MouseDown[0]);
	pointer = {400, 360, -1, 1, 1};
	for (int i = 0; i < 8; ++i) frame();
	assert(scroll > 0);
	pointer.wheel = 0;
	frame();
	const float beforeY = scroll;
	wheelX = 1;
	for (int i = 0; i < 8; ++i) frame();
	assert(scrollX > 0 && scroll == beforeY);
	const float right = scrollX;
	wheelX = -1;
	for (int i = 0; i < 8; ++i) frame();
	assert(scrollX < right && scroll == beforeY);
	wheelX = 0;
	pointer = {400, 360, 0, 1, 1};
	pointer.down = pointer.pressed = RF_POINTER_MIDDLE;
	frame();
	assert(io.MouseClicked[ImGuiMouseButton_Middle] && !io.MouseDown[0] && !io.MouseDown[1]);
	pointer.pressed = 0;
	pointer.wheel = -1;
	frame();
	assert(io.MouseDown[ImGuiMouseButton_Middle] && !io.MouseClicked[ImGuiMouseButton_Middle] && wheelY < 0);
	pointer.down = 0;
	pointer.wheel = 0;
	pointer.released = RF_POINTER_MIDDLE;
	frame();
	assert(io.MouseReleased[ImGuiMouseButton_Middle] && !io.MouseDown[ImGuiMouseButton_Middle]);
	pointer = {400, 360, 0, 1, 1};
	assert(mouse(WM_MOUSEMOVE, 0, 11) && mouse(WM_MOUSEMOVE, 0, 11));
	frame();
	assert(mouse(WM_MOUSEMOVE, 0, 12) && mouse(WM_MOUSEWHEEL, 0));
	frame();
	assert(owner && !forwarded);
	// The click belongs at the physical mouse position, away from the virtual slider.
	assert(mouse(WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(400, 300)));
	frame();
	assert(!owner && visible && !Editor::Requested() && io.MouseDrawCursor);
	assert(forwarded == 1 && io.MouseDown[0] && io.MousePos.y == 300);
	assert(!mouse(WM_LBUTTONUP));
	io.AddMouseButtonEvent(0, false);
	frame();
	assert(!checked && !io.MouseDown[0]);
	for (UINT event : {WM_RBUTTONDOWN, WM_MBUTTONDOWN, WM_XBUTTONDOWN, WM_MOUSEWHEEL, WM_MOUSEHWHEEL})
	{
		assert(launch());
		frame();
		const auto count = forwarded;
		assert(mouse(event, MAKEWPARAM(0, WHEEL_DELTA), MAKELPARAM(110, 200)));
		frame();
		assert(!owner && visible && forwarded == count + 1);
	}
	// Release during a virtual drag and allow the physical press to stay down.
	assert(launch());
	frame();
	pointer.pressed = pointer.down = RF_POINTER_PRIMARY;
	frame();
	assert(io.MouseDown[0]);
	assert(mouse(WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(140, 160)));
	frame();
	frame();
	assert(!owner && visible && io.MouseDown[0] && io.MousePos.x == 140);
	io.AddMouseButtonEvent(0, false);
	pointer = {400, 360, 0, 1, 1};
	frame();
	assert(launch());
	frame();
	pointer.down = pointer.pressed = RF_POINTER_MIDDLE;
	frame();
	assert(io.MouseDown[ImGuiMouseButton_Middle]);
	assert(mouse(WM_RBUTTONDOWN, 0, MAKELPARAM(140, 160)));
	frame();
	assert(!owner && !io.MouseDown[ImGuiMouseButton_Middle]);
	assert(launch());
	frame();
	assert(io.MouseDown[ImGuiMouseButton_Middle]);
	Editor::EndFrame(false, visible);
	assert(!owner && !visible);
	pointer = {};
	ImGui::NewFrame();
	assert(!io.MouseDown[ImGuiMouseButton_Middle]);
	ImGui::EndFrame();
	assert(launch() && !Editor::BeginFrame(visible, false) && !owner);
	assert(launch());
	state = RF_OVERLAY_RELEASED;
	frame();
	assert(visible && !owner);
	// A single cursor spans independent windows. Closing the original
	// window must leave the remaining palette interactive, even collapsed.
	legacy = false;
	bridgeAvailable = malformed = true;
	assert(Editor::Attach(&host) && !Editor::HasBridge());
	malformed = false;
	assert(Editor::Attach(&host) && Editor::HasBridge());
	state = RF_OVERLAY_CURSOR;
	pointer = {100, 100, 0, 1, 1};
	assert(launch());
	bool mainOpen = true, paletteOpen = true;
	auto group = [&](bool collapse) {
		assert(Editor::BeginFrame(visible, true));
		ImGui::NewFrame();
		if (mainOpen) {
			ImGui::Begin("Main", &mainOpen);
			Editor::CenterWindow();
			ImGui::End();
		}
		if (paletteOpen) {
			ImGui::SetNextWindowCollapsed(collapse);
			ImGui::Begin("Palette", &paletteOpen);
			ImGui::End();
		}
		Editor::EndFrame({mainOpen, paletteOpen}, visible);
		ImGui::Render();
	};
	group(false);
	assert(owner && openCount == 2 && draws == 1 && !io.MouseDrawCursor);
	mainOpen = false;
	group(true);
	assert(owner && openCount == 1 && draws == 2);
	extraInputs = true;
	for (int i = 0; i < 4; ++i) group(false);
	assert(io.MouseDown[4] && ImGui::IsKeyDown(ImGuiKey_K) && io.KeyCtrl);
	paletteOpen = false;
	group(false);
	assert(!owner && !Editor::Requested() && !visible && !openCount);
	for (int i = 0; i < 3; ++i) { ImGui::NewFrame(); ImGui::EndFrame(); }
	assert(!io.MouseDown[4] && !ImGui::IsKeyDown(ImGuiKey_K) && !io.KeyCtrl);
	assert(launch());
	frame();
	pointer.down = pointer.pressed = RF_POINTER_MIDDLE;
	frame();
	assert(io.MouseDown[2] && mouse(WM_MOUSEMOVE) && !handoffs);
	assert(mouse(WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(210, 180)));
	frame();
	frame();
	assert(!owner && handoffs == 1 && !io.MouseDown[2] && io.MouseDown[0]);
	io.AddMouseButtonEvent(0, false);
	pointer = {100, 100, 0, 1, 1};
	frame();
	assert(launch());
	frame();
	Editor::EndFrame(false, visible);
	assert(!owner && !visible);
	assert(launch() && !Editor::BeginFrame(visible, false) && !owner);
	bridgeAvailable = false;
	// A V1 host without the optional callback still delivers vertical scrolling.
	legacy = true;
	assert(Editor::Attach(&host) && launch());
	state = RF_OVERLAY_CURSOR;
	pointer = {400, 300, 0, 1, 1};
	frame();
	pointer.wheel = -1;
	frame();
	assert(owner && wheelY < 0);
	Editor::Ready(false);
	assert(!launch());
	ImGui::DestroyContext();
	std::puts("ImGui checkbox, drag, two-axis scroll, middle-click, ignored mouse motion, click and wheel handoff, multiple windows, the host bridge, and closure passed.");
}

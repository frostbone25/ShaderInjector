#pragma once
#include "Overlay.hpp"
#include "imgui.h"
#include <algorithm>
#include <initializer_list>

namespace rf {
// Optional Win32 adapter for one ImGui context. The mod owns the backend,
// window, and draw loop. No gamepad polling or global mouse movement.
class ImGuiOverlay : public Overlay<ImGuiOverlay> {
    inline static std::atomic<bool> mouseUsed{}, cancel{}, intercept{};
    inline static RF_OverlayPointer cursor{};
    inline static bool session{}, centered{}, hasCenter{};
    inline static ImVec2 center{};

    // Track only inputs we injected. Cleanup must never release a real
    // button or modifier delivered after a handoff to the physical mouse.
    inline static std::atomic<uint32_t> heldButtons{};
    inline static std::atomic<bool> heldKeys[256]{};

    static ImGuiKey Key(uint32_t vk) {
        if (vk>='A' && vk<='Z') return ImGuiKey(ImGuiKey_A+(vk-'A'));
        if (vk>='0' && vk<='9') return ImGuiKey(ImGuiKey_0+(vk-'0'));
        if (vk>=VK_F1 && vk<=VK_F12) return ImGuiKey(ImGuiKey_F1+(vk-VK_F1));
        switch (vk) {
        case VK_CONTROL: return ImGuiKey(ImGuiMod_Ctrl);
        case VK_SHIFT: return ImGuiKey(ImGuiMod_Shift);
        case VK_MENU: return ImGuiKey(ImGuiMod_Alt);
        case VK_LWIN: return ImGuiKey(ImGuiMod_Super);
        case VK_TAB: return ImGuiKey_Tab;
        case VK_LEFT: return ImGuiKey_LeftArrow;
        case VK_RIGHT: return ImGuiKey_RightArrow;
        case VK_UP: return ImGuiKey_UpArrow;
        case VK_DOWN: return ImGuiKey_DownArrow;
        case VK_PRIOR: return ImGuiKey_PageUp;
        case VK_NEXT: return ImGuiKey_PageDown;
        case VK_HOME: return ImGuiKey_Home;
        case VK_END: return ImGuiKey_End;
        case VK_INSERT: return ImGuiKey_Insert;
        case VK_DELETE: return ImGuiKey_Delete;
        case VK_BACK: return ImGuiKey_Backspace;
        case VK_SPACE: return ImGuiKey_Space;
        case VK_RETURN: return ImGuiKey_Enter;
        case VK_ESCAPE: return ImGuiKey_Escape;
        default: return ImGuiKey_None;
        }
    }

    static void Release(void* context) {
        auto& io=*static_cast<ImGuiIO*>(context);
        const auto mask=heldButtons.exchange(0);
        for (int i=0;i<ImGuiMouseButton_COUNT;++i)
            if (mask&(1u<<i)) io.AddMouseButtonEvent(i,false);
        for (uint32_t vk=0;vk<256;++vk)
            if (heldKeys[vk] && heldKeys[vk].exchange(false)) io.AddKeyEvent(Key(vk),false);
    }

    static RF_OverlayTarget Target(ImGuiIO& io) {
        return {sizeof(RF_OverlayTarget),RF_OVERLAY_TARGET_V1,&io,ImGuiMouseButton_COUNT,
            [](void* p,float x,float y) { static_cast<ImGuiIO*>(p)->AddMousePosEvent(x,y); },
            [](void* p,uint32_t i,int down) {
                if (i>=ImGuiMouseButton_COUNT) return;
                if (down) heldButtons.fetch_or(1u<<i);
                else heldButtons.fetch_and(~(1u<<i));
                static_cast<ImGuiIO*>(p)->AddMouseButtonEvent(int(i),down!=0);
            },
            Release,
            [](void* p,float right,float up) { static_cast<ImGuiIO*>(p)->AddMouseWheelEvent(-right,up); },
            [](void* p,uint32_t vk,int down) {
                const auto key=Key(vk);
                if (vk>=256 || key==ImGuiKey_None) return 0;
                heldKeys[vk]=down!=0;
                static_cast<ImGuiIO*>(p)->AddKeyEvent(key,down!=0);
                return 1;
            },
            [](void* p,uint32_t c) { static_cast<ImGuiIO*>(p)->AddInputCharacter(c); },
            [](void* p,int show) { static_cast<ImGuiIO*>(p)->MouseDrawCursor=show!=0; },
            [](void*,float x,float y,float radius,uint32_t color,float thickness) {
                auto* draw=ImGui::GetForegroundDrawList();
                const auto ink=Color(color);
                if (thickness>0) draw->AddCircle({x,y},radius,ink,40,thickness);
                else draw->AddCircleFilled({x,y},radius,ink);
            },
            [](void*,float x,float y,float x2,float y2,uint32_t color,float thickness) {
                ImGui::GetForegroundDrawList()->AddLine({x,y},{x2,y2},Color(color),thickness);
            }
        };
    }

    static ImU32 Color(uint32_t c) {
        return IM_COL32(c&255,(c>>8)&255,(c>>16)&255,c>>24);
    }

    static RF_OverlayMouse MouseEvent(HWND window,UINT msg,WPARAM key,LPARAM data) {
        RF_OverlayMouse event{sizeof(RF_OverlayMouse),RF_MOUSE_MOVE};
        if (msg==WM_MOUSELEAVE) { event.kind=RF_MOUSE_LEAVE; return event; }
        const bool wheel=msg==WM_MOUSEWHEEL || msg==WM_MOUSEHWHEEL;
        POINT pos{short(LOWORD(data)),short(HIWORD(data))};
        event.hasPosition=!wheel || ScreenToClient(window,&pos);
        event.x=float(pos.x);
        event.y=float(pos.y);
        if (wheel) {
            event.kind=RF_MOUSE_WHEEL;
            (msg==WM_MOUSEWHEEL ? event.wheelY : event.wheelX)=float(GET_WHEEL_DELTA_WPARAM(key))/WHEEL_DELTA;
        } else if (msg!=WM_MOUSEMOVE) {
            event.kind=(msg==WM_LBUTTONUP || msg==WM_RBUTTONUP || msg==WM_MBUTTONUP ||
                        msg==WM_XBUTTONUP) ? RF_MOUSE_UP : RF_MOUSE_DOWN;
            if (msg>=WM_XBUTTONDOWN && msg<=WM_XBUTTONDBLCLK) event.button=GET_XBUTTON_WPARAM(key)==XBUTTON1 ? 3 : 4;
            else if (msg>=WM_MBUTTONDOWN && msg<=WM_MBUTTONDBLCLK) event.button=2;
            else if (msg>=WM_RBUTTONDOWN && msg<=WM_RBUTTONDBLCLK) event.button=1;
        }
        return event;
    }

    // Compatibility for hosts with only RF_OverlayUI.
    static void Buttons(ImGuiIO& io,uint32_t changed,uint32_t down) {
        if (changed & RF_POINTER_PRIMARY) io.AddMouseButtonEvent(ImGuiMouseButton_Left,(down & RF_POINTER_PRIMARY)!=0);
        if (changed & RF_POINTER_SECONDARY) io.AddMouseButtonEvent(ImGuiMouseButton_Right,(down & RF_POINTER_SECONDARY)!=0);
        if (changed & RF_POINTER_MIDDLE) io.AddMouseButtonEvent(ImGuiMouseButton_Middle,(down & RF_POINTER_MIDDLE)!=0);
    }

    static void Reset(ImGuiIO& io) {
        // A mouse handoff already released the virtual buttons before the
        // physical press. Releasing them again would end the new drag.
        if (HasBridge()) Release(&io);
        else if (!mouseUsed) Buttons(io,cursor.down,0);
        cursor={};
        intercept=false;
        session=centered=hasCenter=false;
        mouseUsed=cancel=false;
        Close();
    }

public:
    // Call on the drawing thread. Keep the existing window visible while
    // the game thread prepares capture, even if it declines the request.
    static bool RequestCursor() {
        return !session && Overlay<ImGuiOverlay>::RequestCursor();
    }
    static bool CursorButton(const char* label="Use Controller Cursor") {
        return CanRequestCursor() && ImGui::Button(label) && RequestCursor();
    }

    // Call before the mod's hotkeys. Forward unrelated messages normally.
    template<class Handler>
    static bool Handle(HWND window,UINT msg,WPARAM key,LPARAM data,WPARAM toggle,Handler handler,LRESULT& result) {
        if (!Requested() || !Active()) return false;
        if (msg==WM_KILLFOCUS || msg==WM_DESTROY) cancel=true;
        result=TRUE;
        if ((msg==WM_KEYDOWN || msg==WM_SYSKEYDOWN) && (key==VK_ESCAPE || key==toggle)) {
            if (!(data & (1LL<<30))) cancel=true;
            return true;
        }
        if (msg==WM_INPUT) { result=DefWindowProcW(window,msg,key,data); return true; }
        const bool mouse=msg>=WM_MOUSEFIRST && msg<=WM_MOUSELAST;
        if (!mouse && msg!=WM_KEYDOWN && msg!=WM_KEYUP && msg!=WM_CHAR &&
            msg!=WM_SETCURSOR && msg!=WM_MOUSELEAVE) return false;
        if (intercept && !mouseUsed && (mouse || msg==WM_MOUSELEAVE)) {
            const auto event=MouseEvent(window,msg,key,data);
            const int action=HasBridge() ? Mouse(event) :
                (OverlayMouseAction(msg,key) ? RF_MOUSE_HANDOFF : RF_MOUSE_SUPPRESS);
            if (action==RF_MOUSE_SUPPRESS) return true;
            if (action==RF_MOUSE_HANDOFF) {
                if (ImGui::GetCurrentContext()) {
                    auto& io=ImGui::GetIO();
                    if (HasBridge()) Release(&io);
                    else Buttons(io,RF_POINTER_PRIMARY|RF_POINTER_SECONDARY|RF_POINTER_MIDDLE,0);
                    if (event.hasPosition) io.AddMousePosEvent(event.x,event.y);
                }
                mouseUsed=true;
            }
        }
        if (ImGui::GetCurrentContext()) handler(window,msg,key,data);
        return true;
    }

    // After the backends' NewFrame calls and before ImGui::NewFrame.
    // Use the returned visibility for the editor's bool* open argument.
    static bool BeginFrame(bool& visible,bool focused) {
        auto& io=ImGui::GetIO();
        if (!Requested()) {
            if (session) Reset(io);
            io.MouseDrawCursor=visible;
            return visible;
        }
        if (!session) {
            session=true;
            io.ClearInputMouse();
        }
        const RF_OverlayView view{io.DisplaySize.x,io.DisplaySize.y,io.DeltaTime,
            focused && !cancel,mouseUsed.load(),hasCenter,center.x,center.y};
        hasCenter=false;
        RF_OverlayPointer next{};
        int32_t wheelX{};
        const int state=HasBridge() ? Input(view,Target(io)) : Frame(view,next,&wheelX);
        if (state==RF_OVERLAY_PENDING) return InPlace();
        if (state!=RF_OVERLAY_CURSOR) {
            Reset(io);
            visible=state==RF_OVERLAY_RELEASED;
            io.MouseDrawCursor=visible;
            return visible;
        }
        intercept=true;
        if (HasBridge()) return true;
        cursor=next;
        io.MouseDrawCursor=!cursor.visible;
        if (cursor.visible) io.AddMousePosEvent(cursor.x,cursor.y);
        Buttons(io,cursor.pressed|cursor.released,cursor.down);
        // ImGui subtracts positive horizontal wheel input from the scroll offset.
        if (wheelX || cursor.wheel) io.AddMouseWheelEvent(-float(wheelX),float(cursor.wheel));
        return true;
    }

    // Optional, inside the main window's Begin/End pair.
    static void CenterWindow() {
        if (!session || centered || !intercept) return;
        const auto pos=ImGui::GetWindowPos(),size=ImGui::GetWindowSize();
        center={pos.x+size.x*.5f,pos.y+size.y*.5f};
        hasCenter=centered=true;
    }

    // Submit the open flags after drawing all windows in the same context.
    // A collapsed window still counts. Never use ImGui::Begin's return value.
    static void EndWindows(uint32_t count,bool& visible) {
        if (InPlace() && !count) { Reset(ImGui::GetIO()); visible=false; return; }
        if (!session) { visible=count!=0; return; }
        if (!intercept) return; // menu teardown still pending
        if (HasBridge()) {
            auto& io=ImGui::GetIO();
            if (!Finish(count,Target(io))) { Reset(io); visible=false; }
            return;
        }
        if (!count) {
            Reset(ImGui::GetIO());
            visible=false;
            return;
        }
        if (!cursor.visible) return;
        // Draw above popups. The dot is the exact hit point.
        auto* draw = ImGui::GetForegroundDrawList();
        const ImVec2 pos(cursor.x, cursor.y);
        const float scale = std::clamp(ImGui::GetIO().DisplaySize.y / 1080.f, .85f, 3.f);
        const bool held = cursor.down != 0;
        const float radius = (held ? 8.f : 12.f) * scale;
        const ImU32 color = held ? IM_COL32(100,220,255,255) : IM_COL32(245,250,255,255);
        draw->AddCircle(pos, radius, IM_COL32(0,0,0,200), 40, 4 * scale);
        draw->AddCircle(pos, radius, color, 40, 2 * scale);
        draw->AddCircleFilled(pos, 3 * scale, IM_COL32(0,0,0,220));
        draw->AddCircleFilled(pos, 2 * scale, color);
    }

    static void EndFrame(std::initializer_list<bool> windows,bool& visible) {
        EndWindows(uint32_t(std::count(windows.begin(),windows.end(),true)),visible);
    }
    static void EndFrame(bool open,bool& visible) { EndWindows(open ? 1u : 0u,visible); }
};
}

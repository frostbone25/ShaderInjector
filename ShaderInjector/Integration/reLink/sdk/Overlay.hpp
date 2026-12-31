#pragma once
#include <windows.h>
#include <atomic>
#include <cstddef>
#include "DualMode.h"
#include "OverlayUI.h"

namespace rf {
// Set RF_OverlayView::mouseUsed only for a deliberate mouse action.
// A button released after opening the menu must not take the cursor.
inline bool OverlayMouseAction(UINT msg,WPARAM key) {
    switch (msg) {
    case WM_LBUTTONDOWN: case WM_LBUTTONDBLCLK:
    case WM_RBUTTONDOWN: case WM_RBUTTONDBLCLK:
    case WM_MBUTTONDOWN: case WM_MBUTTONDBLCLK:
    case WM_XBUTTONDOWN: case WM_XBUTTONDBLCLK:
        return true;
    case WM_MOUSEWHEEL: case WM_MOUSEHWHEEL:
        return GET_WHEEL_DELTA_WPARAM(key)!=0;
    default:
        return false;
    }
}

// One tag per independent editor. Attach at startup, before publishing the
// static page. Only the host owns mappings, capture, and menu transitions.
template<class Tag>
class Overlay {
    // Standalone render and input callbacks may already be running at Attach.
    inline static std::atomic<const RF_OverlayUI*> api{};
    inline static std::atomic<const RF_OverlayBridge*> bridge{};
    struct SessionState {
        std::atomic<uint64_t> token{};
        std::atomic<bool> inPlace{}, ready{};
    };
    inline static SessionState sessionState{};
    inline static std::atomic<RF_RequestOverlayCursorFn> requestCursor{};

    static int Complete(uint64_t id,int result) {
        if (result!=RF_OVERLAY_PENDING && result!=RF_OVERLAY_CURSOR && sessionState.token.compare_exchange_strong(id,0))
            api.load()->end(id);
        return result;
    }

    static int Launch(int choice,const wchar_t*,wchar_t*,uint32_t) noexcept {
        if (choice==-1) return 0;
        if (choice!=0 || !sessionState.ready || !api || Active()) return -1;
        const auto id=api.load()->begin();
        if (!id) return -1;
        sessionState.inPlace=false;
        sessionState.token=id;
        if (!sessionState.ready) { Close(); return -1; }
        return 0;
    }
public:
    static bool Attach(const RF_DualHost* host) {
        if (!host || host->size<sizeof(*host) || host->version!=RF_DUAL_V1 || !host->module) return false;
        const auto get=reinterpret_cast<RF_GetOverlayUIFn>(
            GetProcAddress(static_cast<HMODULE>(host->module),"RF_GetOverlayUI"));
        const auto service=get ? get(RF_OVERLAY_UI_V1) : nullptr;
        if (!service || service->size<offsetof(RF_OverlayUI,frame2D) || service->version!=RF_OVERLAY_UI_V1 ||
            !service->begin || !service->frame || !service->end || !service->active) return false;
        const auto cursor=reinterpret_cast<RF_RequestOverlayCursorFn>(
            GetProcAddress(static_cast<HMODULE>(host->module),"RF_RequestOverlayCursor"));

        const auto findBridge=reinterpret_cast<RF_GetOverlayBridgeFn>(
            GetProcAddress(static_cast<HMODULE>(host->module),"RF_GetOverlayBridge"));
        const auto extra=findBridge ? findBridge(RF_OVERLAY_BRIDGE_V1) : nullptr;
        bridge=extra && extra->size>=sizeof(*extra) && extra->version==RF_OVERLAY_BRIDGE_V1 &&
               extra->input && extra->finish && extra->mouse ? extra : nullptr;
        api=service;
        requestCursor=cursor;
        return true;
    }

    static RF_PageField Button(const wchar_t* id,const wchar_t* label,const wchar_t* help) {
        static constexpr const wchar_t* choices[]={L"Open"};
        return {id,label,help,RF_PAGE_DROPDOWN|RF_PAGE_BUTTON,choices,1,0,Launch,0,1};
    }

    // Standalone launcher for an editor without native settings. Pass
    // process-lifetime strings. On older hosts the ordinary hotkey still works.
    static bool Register(const RF_DualHost* host,const wchar_t* id,const wchar_t* name,
                         const wchar_t* author,const wchar_t* version,const wchar_t* icon,
                         const wchar_t* label,const wchar_t* help) {
        if (!Attach(host) || !host->registerPage) return false;
        static const auto button=Button(L"overlay",label,help);
        static const RF_SettingsPage page{sizeof(RF_SettingsPage),RF_SETTINGS_PAGE_V1,
            id,name,help,author,version,icon,&button,0,1,
            [](int*,uint32_t n){return int(n==0);},
            [](const int*,const int*,uint32_t n){return int(n==0);}};
        return host->registerPage(&page)!=0;
    }

    static bool CanRequestCursor() { return requestCursor && sessionState.ready && !Requested(); }
    static bool RequestCursor() {
        if (!CanRequestCursor()) return false;
        const auto id=requestCursor.load()(RF_OVERLAY_UI_V1);
        if (!id) return false;
        uint64_t empty{};
        if (!sessionState.token.compare_exchange_strong(empty,id)) { api.load()->end(id); return false; }
        sessionState.inPlace=true;
        if (!sessionState.ready) { Close(); return false; }
        return true;
    }

protected:
    static bool InPlace() { return sessionState.inPlace && Requested(); }
public:
    static bool Requested() { return sessionState.token.load()!=0; }
    static bool Active() {
        const auto id=sessionState.token.load();
        return id && api.load()->active(id);
    }
    static void Close() {
        if (const auto id=sessionState.token.exchange(0)) api.load()->end(id);
    }
    static void Ready(bool available) {
        sessionState.ready=available;
        if (!available) Close();
    }
    static int Frame(const RF_OverlayView& view,RF_OverlayPointer& out,int32_t* wheelX=nullptr) {
        if (wheelX) *wheelX=0;
        auto id=sessionState.token.load();
        if (!id) return RF_OVERLAY_CLOSED;
        const int result=wheelX && api.load()->size>=sizeof(RF_OverlayUI) && api.load()->frame2D ?
            api.load()->frame2D(id,&view,&out,wheelX) : api.load()->frame(id,&view,&out);
        return Complete(id,result);
    }

    // Renderers can use this path instead of decoding pointer snapshots.
    // The target is borrowed only for the duration of each call.
    static bool HasBridge() { return bridge!=nullptr; }
    static int Input(const RF_OverlayView& view,const RF_OverlayTarget& target) {
        const auto id=sessionState.token.load();
        if (!id || !bridge) return RF_OVERLAY_CLOSED;
        return Complete(id,bridge.load()->input(id,&view,&target));
    }
    static bool Finish(uint32_t openWindows,const RF_OverlayTarget& target) {
        const auto id=sessionState.token.load();
        if (!id || !bridge) return false;
        if (bridge.load()->finish(id,openWindows,&target)) return true;
        Complete(id,RF_OVERLAY_CLOSED);
        return false;
    }
    static int Mouse(const RF_OverlayMouse& event) {
        const auto id=sessionState.token.load();
        return id && bridge ? bridge.load()->mouse(id,&event) : RF_MOUSE_FORWARD;
    }
};
}

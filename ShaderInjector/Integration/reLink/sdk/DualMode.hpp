#pragma once
#include <windows.h>
#include "DualMode.h"
#include <atomic>
#include <type_traits>

namespace rf {
namespace detail {
// One managed start per client DLL, shared by all callback types and
// translation units. Reject recursive calls instead of waiting on them.
inline std::atomic_flag dualStarted = ATOMIC_FLAG_INIT;
}

// Call from the exported RF_StartDual, outside DllMain. A failed callback
// must leave the mod safe to retry. The host rolls back registrations.
template<class Start>
int StartDual(const RF_DualHost* host, HMODULE self, Start&& start) noexcept {
    if (!host || host->size<sizeof(*host) || host->version!=RF_DUAL_V1 ||
        !host->module || !self || self==host->module || RF_IsStandalone(self)) return 0;
    if constexpr (std::is_pointer_v<std::decay_t<Start>>) {
        if (!start) return 0;
    }
    if (detail::dualStarted.test_and_set()) return 0;
    try {
        if (start()) return 1;
    } catch (...) {
        // No C++ exceptions may cross the exported C entry point.
    }
    detail::dualStarted.clear();
    return 0;
}

// Overlay::Register retains the strings. Supply literals or other
// process-lifetime storage, including for the version and help text.
struct DualEditor {
    const wchar_t *id, *name, *author, *version, *icon, *label;
    const wchar_t* help=L"Open the editor with a controller or mouse.";
};

// Optional launcher for rf::Overlay<Tag>, rf::ImGuiOverlay, or another
// compatible adapter. The mod's own hotkey still works without a page.
template<class Editor>
int StartDual(const RF_DualHost* host, HMODULE self, bool (*start)(), const DualEditor& editor) noexcept {
    if (!start) return 0;
    return StartDual(host,self,[&] {
        if (host->registerPage)
            Editor::Register(host,editor.id,editor.name,editor.author,editor.version,
                             editor.icon,editor.label,editor.help);
        return start();
    });
}
}

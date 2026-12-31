#pragma once
#include "Archives.h"
#include "SettingsPage.h"

#ifdef __cplusplus
extern "C" {
#endif

// Borrowed for the duration of RF_StartDual. The archive service and the
// framework module remain resident. Register at most one static page.
enum { RF_DUAL_V1 = 1 };
typedef struct RF_DualHost {
    uint32_t size, version;
    void* module;
    const RF_Archives* archives;
    RF_RegisterPage registerPage;
} RF_DualHost;
typedef int (*RF_StartDualFn)(const RF_DualHost*);
// Optional RF_Attach export for an already running standalone proxy. The
// borrowed host has no archive service. Register one static settings page
// synchronously, return 1 on success, and never start a second worker.
typedef int (*RF_AttachFn)(const RF_DualHost*);

#ifdef __cplusplus
}
#endif

#if defined(_WIN32) && defined(_WINDOWS_)
// Only the executable's sibling can act as a standalone proxy. An unknown
// or truncated path must never enable independent startup.
static inline int RF_IsStandalone(HMODULE self) {
    wchar_t exe[1024], dll[1024];
    DWORD a=GetModuleFileNameW(NULL,exe,1024), b=GetModuleFileNameW(self,dll,1024);
    if (!self || !a || !b || a>=1024 || b>=1024) return 0;
    while (a && exe[a-1]!=L'\\') --a;
    while (b && dll[b-1]!=L'\\') --b;
    return a && a==b && CompareStringOrdinal(exe,(int)a,dll,(int)b,TRUE)==CSTR_EQUAL;
}
#endif

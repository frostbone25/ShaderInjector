#pragma once
#include <stdint.h>
#include <wchar.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { RF_ARCHIVES_V1 = 1 };
enum RF_Phase { RF_BOOTSTRAP, RF_PRE_MOUNT, RF_POST_MOUNT, RF_GAME_READY, RF_UI_READY, RF_RUNTIME };
enum RF_Origin { RF_PLUGIN_ARCHIVE, RF_LOOSE_ARCHIVE, RF_MANAGED_ARCHIVE };
enum RF_Action { RF_PASS, RF_OBSERVE, RF_REPLACE, RF_SKIP, RF_ERROR };
enum RF_Outcome { RF_MOUNTED, RF_REJECTED, RF_SKIPPED, RF_CONFLICT, RF_INVALID };

typedef struct RF_Request {
    uint32_t size, origin, priority, ioStore;
    const wchar_t* source;        // absolute, as deployed
    const wchar_t* originalName;  // filename before managed staging
    uint64_t container;           // zero when unavailable
} RF_Request;

typedef struct RF_Choice {
    const wchar_t* replacement;   // absolute .pak, lives through completed()
    void* ticket;                 // per-request state owned by this handler
} RF_Choice;

typedef struct RF_Handler {
    uint32_t size;
    const char* id;
    int32_t priority;             // low first, then ID
    uint32_t required;            // an error must block the original
    void* user;
    int (*prepare)(void*, const RF_Request*, RF_Choice*);
    void (*completed)(void*, const RF_Request*, void* ticket, int outcome, const wchar_t* selected);
    void (*phase)(void*, uint32_t);
} RF_Handler;

// Host owns the native routes. Linked copies may offer a compatible
// implementation before first use. No STL object crosses a DLL boundary.
typedef uintptr_t (*RF_LoadArchive)(void* context, const wchar_t* replacement);
typedef void (*RF_Report)(const char* event, const char* id, const wchar_t* source);
typedef struct RF_ArchiveEngine {
    uint32_t abi, size, version;
    uintptr_t (*dispatch)(const RF_Request*, const RF_Handler*, uint32_t,
                          RF_LoadArchive, void*, RF_Report, int* outcome);
} RF_ArchiveEngine;

typedef struct RF_Archives {
    uint32_t abi, size;
    int (*offer)(const RF_ArchiveEngine*);
    int (*add)(const RF_Handler*);
    uint32_t (*phase)(void);
    uint32_t (*version)(void);
} RF_Archives;

const RF_Archives* RF_GetArchives(uint32_t abi);
typedef int (*RF_PreMountFn)(const RF_Archives* host);

#ifdef __cplusplus
}
#endif

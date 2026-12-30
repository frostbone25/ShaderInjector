#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// For process-lifetime native modules. Register an immutable static descriptor
// once at startup. Registration retains pointers but never invokes callbacks.
// Indices are zero-based. All callbacks run synchronously and must not throw.
enum { RF_SETTINGS_PAGE_V1 = 1, RF_PAGE_TOGGLE = 1, RF_PAGE_DROPDOWN = 2,
       RF_PAGE_RESTART = 4, RF_PAGE_TITLE_LAST = 8,
       RF_PAGE_CHECKBOX = 16, RF_PAGE_SWITCH = 32, RF_PAGE_RADIO = 64,
       RF_PAGE_BUTTON = 128, RF_PAGE_CONFIRM_NONDEFAULT = 256 };

// -1 queries the displayed index. Other inputs execute the selected action.
// Return the new displayed index or -1 on failure. Optional help is UTF-16.
typedef int (*RF_PageAction)(int choice, const wchar_t* folder, wchar_t* help, uint32_t capacity);
typedef struct RF_PageField {
    const wchar_t *id, *label, *help;
    uint32_t flags;
    const wchar_t* const* choices;
    uint32_t count, initial;
    RF_PageAction action;
    uint32_t folderMask, immediateMask; // bit i selects choice i
} RF_PageField;

typedef struct RF_SettingsPage {
    uint32_t size, version;
    const wchar_t *id, *name, *description, *author, *productVersion, *icon;
    const RF_PageField* fields; // preferences first, then actions
    uint32_t preferences, count;
    int (*read)(int* values, uint32_t count);
    int (*save)(const int* before, const int* after, uint32_t count);
} RF_SettingsPage;

// V2 adds an optional on-demand tree to the V1 preferences. Pass &page.base
// with size=sizeof(RF_SettingsPageV2), version=RF_SETTINGS_PAGE_V2.
// The host copies each row during emit. All calls are synchronous on the
// menu thread. Path components are stable IDs separated by '/', root is "".
enum { RF_SETTINGS_PAGE_V2=2, RF_NODE_LINK=1, RF_NODE_CHECK=2,
       RF_NODE_SLIDER=3, RF_NODE_SEARCH=4, RF_NODE_CHOICE=5, RF_NODE_ICON_SEARCH=6,
       RF_TREE_OK=1, RF_TREE_RESET=2 };
typedef struct RF_TreeRow {
    const wchar_t *id, *label, *help;
    uint32_t kind, count;
    const wchar_t* const* choices;
    uint32_t initial, saved, active;
} RF_TreeRow;
// For RF_NODE_ICON_SEARCH only, emit &row.base. Icons are optional native:
// catalog keys aligned with the choices. A null element omits that icon.
typedef struct RF_IconSearchRow {
    RF_TreeRow base;
    const wchar_t* const* icons;
} RF_IconSearchRow;
typedef int (*RF_EmitRow)(void* context, const RF_TreeRow* row);
typedef struct RF_SettingsPageV2 {
    RF_SettingsPage base;
    const wchar_t* treeLabel;
    // Return RF_TREE_OK or RF_TREE_OK | RF_TREE_RESET for scoped Reset All.
    int (*describe)(const wchar_t* path, RF_EmitRow emit, void* context);
    // Null id resets this subtree. Index -1 resets one value.
    int (*change)(const wchar_t* path, const wchar_t* id, int index);
    // Optional for live providers. A restart provider retains its active snapshot.
    int (*pending)(void);
} RF_SettingsPageV2;

// Optional V2 extension. Set base.base.size to sizeof(RF_StyledSettingsPage).
// A host that declines it can still be offered a plain V2 descriptor.
enum { RF_ROW_LIVE = 1, RF_ROW_DIVIDER_BEFORE = 2, RF_ROW_SWITCH = 4 };
typedef struct RF_RowStyle {
    const wchar_t* icon; // optional native: catalog key, valid through emit
    uint32_t flags;      // RF_ROW_LIVE requires saved == active on a value row
} RF_RowStyle;
typedef struct RF_StyledSettingsPage {
    RF_SettingsPageV2 base;
    // Called synchronously during emit with a zero-initialized style.
    void (*style)(const wchar_t* path, const wchar_t* id, RF_RowStyle* out);
} RF_StyledSettingsPage;

typedef int (*RF_RegisterPage)(const RF_SettingsPage* page);
int RF_RegisterSettingsPage(const RF_SettingsPage* page);

#ifdef __cplusplus
}
#endif

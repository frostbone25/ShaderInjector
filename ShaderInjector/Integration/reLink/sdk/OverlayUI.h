#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { RF_OVERLAY_UI_V1 = 1, RF_POINTER_PRIMARY = 1, RF_POINTER_SECONDARY = 2, RF_POINTER_MIDDLE = 4 };

// RELEASED leaves the editor open for normal mouse input. CLOSED dismisses it.
enum { RF_OVERLAY_CLOSED = 0, RF_OVERLAY_CURSOR = 1, RF_OVERLAY_PENDING = 2, RF_OVERLAY_RELEASED = 3 };

// Coordinates and dimensions are in the renderer's logical display units.
// Optionally supply the center of the first window once it has a layout.
typedef struct RF_OverlayView {
    float width, height, seconds;
    // Set mouseUsed on button press or scroll only. Ignore motion and button release.
    uint32_t focused, mouseUsed, center;
    float centerX, centerY;
} RF_OverlayView;

typedef struct RF_OverlayPointer {
    float x, y;
    int32_t wheel;
    uint32_t visible, connected;
    uint32_t down, pressed, released; // RF_POINTER_* masks
} RF_OverlayPointer;

typedef struct RF_OverlayUI {
    uint32_t size, version;
    uint64_t (*begin)(void); // game thread, from the launch action only
    // Once per render frame. Consume pointer data only for RF_OVERLAY_CURSOR.
    int (*frame)(uint64_t token, const RF_OverlayView* view, RF_OverlayPointer* out);
    int (*active)(uint64_t token);
    void (*end)(uint64_t token);
    // Optional V1 extension. Check size before use. Call instead of frame
    // for horizontal wheel steps (positive right) alongside wheel (positive up).
    int (*frame2D)(uint64_t token, const RF_OverlayView* view, RF_OverlayPointer* out, int32_t* wheelX);
} RF_OverlayUI;
typedef const RF_OverlayUI* (*RF_GetOverlayUIFn)(uint32_t version);

// Optional RF_RequestOverlayCursor export. Pass RF_OVERLAY_UI_V1 from a
// user action in an open editor, including on the rendering thread. Zero
// means unavailable. Use the existing frame and end calls with the token.
typedef uint64_t (*RF_RequestOverlayCursorFn)(uint32_t version);

// Optional companion to RF_OverlayUI. Use the same begin/active/end token.
// All target callbacks run synchronously on the calling thread. reLink
// never stores the target, its context, or any renderer data.
enum { RF_OVERLAY_BRIDGE_V1 = 1, RF_OVERLAY_TARGET_V1 = 1 };
enum { RF_MOUSE_MOVE, RF_MOUSE_DOWN, RF_MOUSE_UP, RF_MOUSE_WHEEL, RF_MOUSE_LEAVE };
enum { RF_MOUSE_SUPPRESS, RF_MOUSE_HANDOFF, RF_MOUSE_FORWARD };

typedef struct RF_OverlayMouse {
    uint32_t size, kind, button, hasPosition;
    float x, y, wheelX, wheelY;
} RF_OverlayMouse;

typedef struct RF_OverlayTarget {
    uint32_t size, version;
    void* context;
    // Indices start at zero for left, right, middle, and additional buttons.
    uint32_t buttonCount;
    void (*move)(void*, float x, float y);
    void (*button)(void*, uint32_t index, int down);
    // Release only inputs delivered by this session. Must be idempotent.
    void (*release)(void*);
    // Optional capabilities. Null callbacks opt out of a feature.
    void (*wheel)(void*, float right, float up);
    int (*key)(void*, uint32_t virtualKey, int down); // Win32 VK, zero if unsupported
    void (*text)(void*, uint32_t codepoint);
    void (*showCursor)(void*, int visible); // toolkit's ordinary pointer
    // Colors are 0xAABBGGRR. Zero thickness fills a circle.
    void (*circle)(void*, float x, float y, float radius, uint32_t color, float thickness);
    void (*line)(void*, float x1, float y1, float x2, float y2, uint32_t color, float thickness);
} RF_OverlayTarget;

typedef struct RF_OverlayBridge {
    uint32_t size, version;
    // Call instead of frame/frame2D before the toolkit processes input.
    int (*input)(uint64_t token, const RF_OverlayView*, const RF_OverlayTarget*);
    // After drawing all windows, before presenting. Zero open windows ends
    // the session immediately. Returns nonzero while still capturing.
    int (*finish)(uint64_t token, uint32_t openWindows, const RF_OverlayTarget*);
    // Classify physical mouse input before forwarding it to the renderer.
    int (*mouse)(uint64_t token, const RF_OverlayMouse*);
} RF_OverlayBridge;
typedef const RF_OverlayBridge* (*RF_GetOverlayBridgeFn)(uint32_t version);

#ifdef __cplusplus
}
#endif

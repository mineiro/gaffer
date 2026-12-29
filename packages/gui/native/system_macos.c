// Live macOS preferences, native Menu Bar items, and optional NSStatusBar Menu Bar Extra.
#include <CoreFoundation/CoreFoundation.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);

typedef struct {
    double x;
    double y;
} GafferPoint;

static const uint64_t MOD_SHIFT = 1ULL << 17; // NSEventModifierFlagShift
static const uint64_t MOD_CMD   = 1ULL << 20; // NSEventModifierFlagCommand

static int32_t channel(id color, const char *name) {
#if defined(__x86_64__)
    double v = ((double(*)(id, SEL))objc_msgSend_fpret)(color, sel_registerName(name));
#else
    double v = ((double(*)(id, SEL))objc_msgSend)(color, sel_registerName(name));
#endif
    return v <= 0.0 ? 0 : v >= 1.0 ? 255 : (int32_t)(v * 255.0 + 0.5);
}

// The user's live macOS accent colour as 0xRRGGBB, or -1 if AppKit is unavailable.
int32_t gaffer_sys_accent(void) {
    void *pool = objc_autoreleasePoolPush();
    int32_t out = -1;
    Class color_cls = objc_getClass("NSColor");
    Class space_cls = objc_getClass("NSColorSpace");
    if (color_cls && space_cls) {
        id color = ((id(*)(id, SEL))objc_msgSend)((id)color_cls, sel_registerName("controlAccentColor"));
        id space = ((id(*)(id, SEL))objc_msgSend)((id)space_cls, sel_registerName("sRGBColorSpace"));
        if (color && space) {
            color = ((id(*)(id, SEL, id))objc_msgSend)(color, sel_registerName("colorUsingColorSpace:"), space);
            if (color) {
                out = channel(color, "redComponent") << 16 | channel(color, "greenComponent") << 8 |
                      channel(color, "blueComponent");
            }
        }
    }
    objc_autoreleasePoolPop(pool);
    return out;
}

// Whether the system is in dark mode now.
int32_t gaffer_sys_dark(void) {
    CFPropertyListRef style = CFPreferencesCopyAppValue(CFSTR("AppleInterfaceStyle"), kCFPreferencesAnyApplication);
    if (!style) return 0;
    int32_t dark = CFEqual(style, CFSTR("Dark"));
    CFRelease(style);
    return dark;
}

// Whether the user asked the OS to reduce motion.
int32_t gaffer_sys_reduce_motion(void) {
    void *pool = objc_autoreleasePoolPush();
    int32_t out = 0;
    Class c = objc_getClass("NSWorkspace");
    if (c) {
        id workspace = ((id(*)(id, SEL))objc_msgSend)((id)c, sel_registerName("sharedWorkspace"));
        if (workspace) {
            out = ((BOOL(*)(id, SEL))objc_msgSend)(workspace, sel_registerName("accessibilityDisplayShouldReduceMotion"))
                      ? 1
                      : 0;
        }
    }
    objc_autoreleasePoolPop(pool);
    return out;
}

// ---------------------------------------------------------------------------
// Native macOS Menu Bar (Desk, Cue, View) + NSStatusBar Menu Bar Extra
// ---------------------------------------------------------------------------

enum {
    ACT_UNDO          = 1,
    ACT_BLACKOUT      = 2,
    ACT_ADD_DEVICE    = 3,
    ACT_CREATE_GANG   = 4,
    ACT_RESCAN        = 5,
    ACT_SAVE_CUE      = 6,
    ACT_INSPECTOR     = 7,
    ACT_MINI_DESK     = 8,
    ACT_PRO_MODE      = 9,
    ACT_HAND_CURVES   = 10,
    ACT_SETTINGS      = 11,
    ACT_DEMO_TOGGLE   = 12,
    ACT_SHOW_MAIN     = 13,
    ACT_MENUBAR_TOG   = 14,
    ACT_QUIT          = 15,
    ACT_ABOUT         = 16,
    ACT_LOGIN_TOG     = 17,
    ACT_MASTER_BASE   = 100,  // 100 + pct (0..100)
    ACT_CUE_BASE      = 1000, // 1000 + idx
};

#define ACT_RING_CAP 32
static pthread_mutex_t g_act_mu = PTHREAD_MUTEX_INITIALIZER;
static int32_t g_act_ring[ACT_RING_CAP];
static uint32_t g_act_head = 0;
static uint32_t g_act_tail = 0;

static id g_bridge = nil;
static id g_host_delegate = nil;
static id g_quit_item = nil;
static int g_menus_installed = 0;
static _Atomic int32_t g_prefs_dirty = 0;
static id g_desk_menu = nil;
static id g_cue_menu = nil;
static id g_view_insp_item = nil;
static id g_view_mini_item = nil;
static id g_view_pro_item = nil;
static id g_view_mb_item = nil;
static id g_desk_blackout_item = nil;
static id g_desk_demo_item = nil;
static id g_status_item = nil;
static id g_status_menu = nil;
static int g_last_blackout = -1;

static id nsstr_n(const uint8_t *bytes, uint64_t len) {
    Class cls = objc_getClass("NSString");
    if (!cls) return nil;
    if (!bytes || len == 0) {
        return ((id(*)(id, SEL, const char *))objc_msgSend)((id)cls, sel_registerName("stringWithUTF8String:"), "");
    }
    id alloced = ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("alloc"));
    // NSUTF8StringEncoding = 4
    id s = ((id(*)(id, SEL, const void *, uint64_t, uint64_t))objc_msgSend)(
        alloced, sel_registerName("initWithBytes:length:encoding:"), bytes, len, 4ULL);
    return ((id(*)(id, SEL))objc_msgSend)(s, sel_registerName("autorelease"));
}

static id nsstr(const char *cstr) {
    return nsstr_n((const uint8_t *)cstr, (uint64_t)strlen(cstr));
}

static id shared_app(void) {
    Class cls = objc_getClass("NSApplication");
    if (!cls) return nil;
    return ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("sharedApplication"));
}

static void wake_appkit(void) {
    id app = shared_app();
    Class ev_cls = objc_getClass("NSEvent");
    if (!app || !ev_cls) return;
    GafferPoint zero = { 0.0, 0.0 };
    // NSEventTypeApplicationDefined = 15
    id ev = ((id(*)(id, SEL, uint64_t, GafferPoint, uint64_t, double, int64_t, id, short, int64_t, int64_t))objc_msgSend)(
        (id)ev_cls,
        sel_registerName("otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:"),
        15ULL, zero, 0ULL, 0.0, 0LL, nil, (short)0, 0LL, 0LL);
    if (ev) {
        ((void(*)(id, SEL, id, BOOL))objc_msgSend)(app, sel_registerName("postEvent:atStart:"), ev, NO);
    }
}

static void push_action(int32_t act) {
    if (act == 0) return;
    pthread_mutex_lock(&g_act_mu);
    uint32_t next = (g_act_tail + 1u) % ACT_RING_CAP;
    if (next != g_act_head) {
        g_act_ring[g_act_tail] = act;
        g_act_tail = next;
    }
    pthread_mutex_unlock(&g_act_mu);
    wake_appkit();
}

// Launch at Login via SMAppService.mainAppService (macOS 13+).
// Codes match packages/gui/state.blood: 0=unavailable, 1=off, 2=on, 3=waiting, 4=failed.
enum {
    LOGIN_UNAVAILABLE = 0,
    LOGIN_OFF         = 1,
    LOGIN_ON          = 2,
    LOGIN_WAITING     = 3,
    LOGIN_FAILED      = 4,
};

static int is_bundled_app(void) {
    Class b_cls = objc_getClass("NSBundle");
    if (!b_cls) return 0;
    id mb = ((id(*)(id, SEL))objc_msgSend)((id)b_cls, sel_registerName("mainBundle"));
    if (!mb) return 0;
    id path = ((id(*)(id, SEL))objc_msgSend)(mb, sel_registerName("bundlePath"));
    if (!path) return 0;
    return ((BOOL(*)(id, SEL, id))objc_msgSend)(path, sel_registerName("hasSuffix:"), nsstr(".app")) ? 1 : 0;
}

static id main_app_service(void) {
    if (!is_bundled_app()) return nil;
    Class cls = objc_getClass("SMAppService");
    if (!cls) return nil;
    return ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("mainAppService"));
}

int32_t gaffer_sys_login_state(void) {
    void *pool = objc_autoreleasePoolPush();
    int32_t out = LOGIN_UNAVAILABLE;
    id svc = main_app_service();
    if (svc) {
        int64_t st = ((int64_t(*)(id, SEL))objc_msgSend)(svc, sel_registerName("status"));
        if (st == 1) out = LOGIN_ON;            // SMAppServiceStatusEnabled
        else if (st == 2) out = LOGIN_WAITING;  // SMAppServiceStatusRequiresApproval
        else out = LOGIN_OFF;
    }
    objc_autoreleasePoolPop(pool);
    return out;
}

int32_t gaffer_sys_login_set(int32_t on) {
    void *pool = objc_autoreleasePoolPush();
    int32_t was = gaffer_sys_login_state();
    if (was == LOGIN_UNAVAILABLE || was == (on ? LOGIN_ON : LOGIN_OFF)) {
        objc_autoreleasePoolPop(pool);
        return was;
    }
    id svc = main_app_service();
    int32_t out = LOGIN_FAILED;
    if (svc) {
        id err = nil;
        SEL sel = on ? sel_registerName("registerAndReturnError:") : sel_registerName("unregisterAndReturnError:");
        BOOL ok = ((BOOL(*)(id, SEL, id *))objc_msgSend)(svc, sel, &err);
        int32_t now = gaffer_sys_login_state();
        if (on && now == LOGIN_WAITING) {
            Class cls = objc_getClass("SMAppService");
            if (cls) {
                ((void(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("openSystemSettingsLoginItems"));
            }
            out = LOGIN_WAITING;
        } else if (ok) {
            out = now;
        }
    }
    objc_autoreleasePoolPop(pool);
    return out;
}

void gaffer_sys_show_about(void) {
    void *pool = objc_autoreleasePoolPush();
    id app = shared_app();
    if (app) {
        ((void(*)(id, SEL, BOOL))objc_msgSend)(app, sel_registerName("activateIgnoringOtherApps:"), YES);
        ((void(*)(id, SEL, id))objc_msgSend)(app, sel_registerName("orderFrontStandardAboutPanel:"), nil);
    }
    objc_autoreleasePoolPop(pool);
}

void gaffer_sys_show_main(void) {
    void *pool = objc_autoreleasePoolPush();
    id app = shared_app();
    id windows = ((id(*)(id, SEL))objc_msgSend)(app, sel_registerName("windows"));
    uint64_t count = ((uint64_t(*)(id, SEL))objc_msgSend)(windows, sel_registerName("count"));
    for (uint64_t i = 0; i < count; i++) {
        id win = ((id(*)(id, SEL, uint64_t))objc_msgSend)(windows, sel_registerName("objectAtIndex:"), i);
        id title = ((id(*)(id, SEL))objc_msgSend)(win, sel_registerName("title"));
        if (!((BOOL(*)(id, SEL, id))objc_msgSend)(title, sel_registerName("isEqualToString:"), nsstr("Gaffer"))) continue;
        if (((BOOL(*)(id, SEL))objc_msgSend)(win, sel_registerName("isMiniaturized"))) {
            ((void(*)(id, SEL, id))objc_msgSend)(win, sel_registerName("deminiaturize:"), nil);
        }
        // Hidden or missing windows are revealed by Runner after it has drawn the desk.
        if (((BOOL(*)(id, SEL))objc_msgSend)(win, sel_registerName("isVisible"))) {
            ((void(*)(id, SEL, id))objc_msgSend)(win, sel_registerName("makeKeyAndOrderFront:"), nil);
        }
        break;
    }
    ((void(*)(id, SEL, BOOL))objc_msgSend)(app, sel_registerName("activateIgnoringOtherApps:"), YES);
    objc_autoreleasePoolPop(pool);
}

// ui.app 0.0.25 discards the distinction between application quit and
// window close, and doesn't dispatch reopen. Keep NSWindow delegates intact
// and send the application-level requests through the menu queue instead.
static BOOL bridge_reopen(id self, SEL cmd, id app, BOOL visible) {
    (void)self; (void)cmd; (void)app; (void)visible;
    push_action(ACT_SHOW_MAIN);
    return NO;
}

static uint64_t bridge_terminate(id self, SEL cmd, id app) {
    (void)self; (void)cmd; (void)app;
    push_action(ACT_QUIT);
    return 0; // NSTerminateCancel: the Blood loop owns teardown.
}

static void bridge_quit(id self, SEL cmd, id sender) {
    (void)self; (void)cmd; (void)sender;
    push_action(ACT_QUIT);
}

static void bridge_quit_event(id self, SEL cmd, id event, id reply) {
    (void)reply;
    bridge_quit(self, cmd, event);
}

static void set_lifecycle_delegate(id app, id delegate) {
    ((void(*)(id, SEL, id))objc_msgSend)(app, sel_registerName("setDelegate:"), delegate);
    ((void(*)(id, SEL, id))objc_msgSend)(g_quit_item, sel_registerName("setTarget:"), delegate);
    id manager = ((id(*)(id, SEL))objc_msgSend)((id)objc_getClass("NSAppleEventManager"),
                                                sel_registerName("sharedAppleEventManager"));
    ((void(*)(id, SEL, id, SEL, uint32_t, uint32_t))objc_msgSend)(
        manager, sel_registerName("setEventHandler:andSelector:forEventClass:andEventID:"),
        delegate, sel_registerName("handleQuitAppleEvent:withReplyEvent:"),
        0x61657674u, 0x71756974u); // kCoreEventClass, kAEQuitApplication
}

static void bridge_on_menu_item(id self, SEL _cmd, id sender) {
    (void)self;
    (void)_cmd;
    if (!sender) return;
    int64_t tag = ((int64_t(*)(id, SEL))objc_msgSend)(sender, sel_registerName("tag"));
    if (tag == ACT_ABOUT) {
        gaffer_sys_show_about();
        return;
    }
    push_action((int32_t)tag);
}

static void bridge_on_prefs_changed(id self, SEL _cmd, id note) {
    (void)self;
    (void)_cmd;
    (void)note;
    atomic_store(&g_prefs_dirty, 1);
    wake_appkit();
}

static id ensure_bridge(void) {
    if (g_bridge) return g_bridge;
    Class cls = objc_getClass("GafferMenuBridge");
    if (!cls) {
        Class base = objc_getClass("NSObject");
        if (!base) return nil;
        cls = objc_allocateClassPair(base, "GafferMenuBridge", 0);
        if (!cls) return nil;
        class_addMethod(cls, sel_registerName("onMenuItem:"), (IMP)bridge_on_menu_item, "v@:@");
        class_addMethod(cls, sel_registerName("onPrefsChanged:"), (IMP)bridge_on_prefs_changed, "v@:@");
        class_addMethod(cls, sel_registerName("applicationShouldHandleReopen:hasVisibleWindows:"),
                        (IMP)bridge_reopen, OBJC_BOOL_IS_BOOL ? "B@:@B" : "c@:@c");
        class_addMethod(cls, sel_registerName("applicationShouldTerminate:"), (IMP)bridge_terminate, "Q@:@");
        class_addMethod(cls, sel_registerName("cmdQuit:"), (IMP)bridge_quit, "v@:@");
        class_addMethod(cls, sel_registerName("handleQuitAppleEvent:withReplyEvent:"), (IMP)bridge_quit_event, "v@:@@");
        objc_registerClassPair(cls);
    }
    id inst = ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("alloc"));
    g_bridge = ((id(*)(id, SEL))objc_msgSend)(inst, sel_registerName("init"));
    return g_bridge;
}

static id make_menu(const char *title) {
    Class cls = objc_getClass("NSMenu");
    if (!cls) return nil;
    id m = ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("alloc"));
    m = ((id(*)(id, SEL, id))objc_msgSend)(m, sel_registerName("initWithTitle:"), nsstr(title));
    ((void(*)(id, SEL, BOOL))objc_msgSend)(m, sel_registerName("setAutoenablesItems:"), NO);
    return m; // retained (+1)
}

static id add_item(id menu, id title, const char *key_eq, uint64_t mod_mask, int32_t tag, int enabled) {
    if (!menu || !title) return nil;
    id bridge = ensure_bridge();
    SEL action = enabled ? sel_registerName("onMenuItem:") : (SEL)0;
    id item = ((id(*)(id, SEL, id, SEL, id))objc_msgSend)(
        menu,
        sel_registerName("addItemWithTitle:action:keyEquivalent:"),
        title,
        action,
        nsstr(key_eq ? key_eq : ""));
    if (!item) return nil;
    if (enabled && bridge) {
        ((void(*)(id, SEL, id))objc_msgSend)(item, sel_registerName("setTarget:"), bridge);
    }
    if (key_eq && key_eq[0] != '\0') {
        ((void(*)(id, SEL, uint64_t))objc_msgSend)(item, sel_registerName("setKeyEquivalentModifierMask:"), mod_mask);
    }
    ((void(*)(id, SEL, int64_t))objc_msgSend)(item, sel_registerName("setTag:"), (int64_t)tag);
    ((void(*)(id, SEL, BOOL))objc_msgSend)(item, sel_registerName("setEnabled:"), enabled ? YES : NO);
    return item;
}

static void add_sep(id menu) {
    Class cls = objc_getClass("NSMenuItem");
    if (!menu || !cls) return;
    id sep = ((id(*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("separatorItem"));
    if (sep) ((void(*)(id, SEL, id))objc_msgSend)(menu, sel_registerName("addItem:"), sep);
}

static void set_item_state(id item, int on) {
    if (!item) return;
    ((void(*)(id, SEL, int64_t))objc_msgSend)(item, sel_registerName("setState:"), on ? 1LL : 0LL);
}

static void set_item_title(id item, const char *title) {
    if (!item) return;
    ((void(*)(id, SEL, id))objc_msgSend)(item, sel_registerName("setTitle:"), nsstr(title));
}

static id find_top_submenu(id bar, const char *name) {
    if (!bar) return nil;
    id arr = ((id(*)(id, SEL))objc_msgSend)(bar, sel_registerName("itemArray"));
    uint64_t n = ((uint64_t(*)(id, SEL))objc_msgSend)(arr, sel_registerName("count"));
    id want = nsstr(name);
    for (uint64_t i = 0; i < n; i++) {
        id top = ((id(*)(id, SEL, uint64_t))objc_msgSend)(arr, sel_registerName("objectAtIndex:"), i);
        id sub = ((id(*)(id, SEL))objc_msgSend)(top, sel_registerName("submenu"));
        if (!sub) continue;
        id t = ((id(*)(id, SEL))objc_msgSend)(sub, sel_registerName("title"));
        if (t && ((BOOL(*)(id, SEL, id))objc_msgSend)(t, sel_registerName("isEqualToString:"), want)) {
            return sub;
        }
    }
    return nil;
}

static void insert_top_menu(id bar, id submenu, int64_t at_index) {
    Class mi_cls = objc_getClass("NSMenuItem");
    if (!bar || !submenu || !mi_cls) return;
    id top = ((id(*)(id, SEL))objc_msgSend)((id)mi_cls, sel_registerName("alloc"));
    top = ((id(*)(id, SEL))objc_msgSend)(top, sel_registerName("init"));
    ((void(*)(id, SEL, id))objc_msgSend)(top, sel_registerName("setSubmenu:"), submenu);
    int64_t count = ((int64_t(*)(id, SEL))objc_msgSend)(bar, sel_registerName("numberOfItems"));
    if (at_index > count) at_index = count;
    ((void(*)(id, SEL, id, int64_t))objc_msgSend)(bar, sel_registerName("insertItem:atIndex:"), top, at_index);
    ((void(*)(id, SEL))objc_msgSend)(top, sel_registerName("release"));
}

static void set_status_icon(int blackout) {
    if (!g_status_item || g_last_blackout == blackout) return;
    id btn = ((id(*)(id, SEL))objc_msgSend)(g_status_item, sel_registerName("button"));
    Class img_cls = objc_getClass("NSImage");
    if (!btn || !img_cls) return;
    const char *sym = blackout ? "lightbulb.slash.fill" : "sun.max.fill";
    id img = ((id(*)(id, SEL, id, id))objc_msgSend)(
        (id)img_cls,
        sel_registerName("imageWithSystemSymbolName:accessibilityDescription:"),
        nsstr(sym),
        nsstr("Gaffer"));
    if (img) {
        ((void(*)(id, SEL, BOOL))objc_msgSend)(img, sel_registerName("setTemplate:"), YES);
        ((void(*)(id, SEL, id))objc_msgSend)(btn, sel_registerName("setImage:"), img);
    } else {
        ((void(*)(id, SEL, id))objc_msgSend)(btn, sel_registerName("setTitle:"), nsstr(blackout ? "G·Off" : "G"));
    }
    g_last_blackout = blackout;
}

static void ensure_status_item(int enabled, int blackout) {
    Class sb_cls = objc_getClass("NSStatusBar");
    if (!sb_cls) return;
    id bar = ((id(*)(id, SEL))objc_msgSend)((id)sb_cls, sel_registerName("systemStatusBar"));
    if (!bar) return;
    if (!enabled) {
        if (g_status_item) {
            ((void(*)(id, SEL, id))objc_msgSend)(bar, sel_registerName("removeStatusItem:"), g_status_item);
            ((void(*)(id, SEL))objc_msgSend)(g_status_item, sel_registerName("release"));
            g_status_item = nil;
            g_last_blackout = -1;
        }
        return;
    }
    if (!g_status_item) {
        // NSVariableStatusItemLength = -1.0
        id item = ((id(*)(id, SEL, double))objc_msgSend)(bar, sel_registerName("statusItemWithLength:"), -1.0);
        if (!item) return;
        g_status_item = ((id(*)(id, SEL))objc_msgSend)(item, sel_registerName("retain"));
        if (!g_status_menu) g_status_menu = make_menu("Gaffer");
        ((void(*)(id, SEL, id))objc_msgSend)(g_status_item, sel_registerName("setMenu:"), g_status_menu);
        g_last_blackout = -1;
    }
    set_status_icon(blackout);
}

void gaffer_sys_menu_install(void) {
    if (g_menus_installed) return;
    void *pool = objc_autoreleasePoolPush();
    id app = shared_app();
    if (!app) {
        objc_autoreleasePoolPop(pool);
        return;
    }
    id bar = ((id(*)(id, SEL))objc_msgSend)(app, sel_registerName("mainMenu"));
    if (!bar) {
        objc_autoreleasePoolPop(pool);
        return;
    }
    g_menus_installed = 1;

    // 1. Add About Gaffer (index 0) and Settings… (⌘,, index 2) to the App menu.
    id arr = ((id(*)(id, SEL))objc_msgSend)(bar, sel_registerName("itemArray"));
    uint64_t top_n = ((uint64_t(*)(id, SEL))objc_msgSend)(arr, sel_registerName("count"));
    if (top_n > 0) {
        id app_top = ((id(*)(id, SEL, uint64_t))objc_msgSend)(arr, sel_registerName("objectAtIndex:"), 0);
        id app_sub = ((id(*)(id, SEL))objc_msgSend)(app_top, sel_registerName("submenu"));
        if (app_sub) {
            Class mi_cls = objc_getClass("NSMenuItem");
            id bridge = ensure_bridge();
            id host = ((id(*)(id, SEL))objc_msgSend)(app, sel_registerName("delegate"));
            int64_t n = ((int64_t(*)(id, SEL))objc_msgSend)(app_sub, sel_registerName("numberOfItems"));
            for (int64_t i = 0; i < n && host && bridge; i++) {
                id item = ((id(*)(id, SEL, int64_t))objc_msgSend)(app_sub, sel_registerName("itemAtIndex:"), i);
                SEL action = ((SEL(*)(id, SEL))objc_msgSend)(item, sel_registerName("action"));
                if (action == sel_registerName("cmdQuit:") &&
                    ((id(*)(id, SEL))objc_msgSend)(item, sel_registerName("target")) == host) {
                    g_host_delegate = ((id(*)(id, SEL))objc_msgSend)(host, sel_registerName("retain"));
                    g_quit_item = item;
                    set_lifecycle_delegate(app, bridge);
                    break;
                }
            }
            id about = ((id(*)(id, SEL))objc_msgSend)((id)mi_cls, sel_registerName("alloc"));
            about = ((id(*)(id, SEL, id, SEL, id))objc_msgSend)(
                about,
                sel_registerName("initWithTitle:action:keyEquivalent:"),
                nsstr("About Gaffer"),
                sel_registerName("orderFrontStandardAboutPanel:"),
                nsstr(""));
            ((void(*)(id, SEL, id))objc_msgSend)(about, sel_registerName("setTarget:"), app);
            id sep0 = ((id(*)(id, SEL))objc_msgSend)((id)mi_cls, sel_registerName("separatorItem"));

            id prefs = ((id(*)(id, SEL))objc_msgSend)((id)mi_cls, sel_registerName("alloc"));
            prefs = ((id(*)(id, SEL, id, SEL, id))objc_msgSend)(
                prefs,
                sel_registerName("initWithTitle:action:keyEquivalent:"),
                nsstr("Settings…"),
                sel_registerName("onMenuItem:"),
                nsstr(","));
            ((void(*)(id, SEL, id))objc_msgSend)(prefs, sel_registerName("setTarget:"), bridge);
            ((void(*)(id, SEL, uint64_t))objc_msgSend)(prefs, sel_registerName("setKeyEquivalentModifierMask:"), MOD_CMD);
            ((void(*)(id, SEL, int64_t))objc_msgSend)(prefs, sel_registerName("setTag:"), (int64_t)ACT_SETTINGS);
            id sep1 = ((id(*)(id, SEL))objc_msgSend)((id)mi_cls, sel_registerName("separatorItem"));

            ((void(*)(id, SEL, id, int64_t))objc_msgSend)(app_sub, sel_registerName("insertItem:atIndex:"), about, 0);
            ((void(*)(id, SEL, id, int64_t))objc_msgSend)(app_sub, sel_registerName("insertItem:atIndex:"), sep0, 1);
            ((void(*)(id, SEL, id, int64_t))objc_msgSend)(app_sub, sel_registerName("insertItem:atIndex:"), prefs, 2);
            ((void(*)(id, SEL, id, int64_t))objc_msgSend)(app_sub, sel_registerName("insertItem:atIndex:"), sep1, 3);
            ((void(*)(id, SEL))objc_msgSend)(about, sel_registerName("release"));
            ((void(*)(id, SEL))objc_msgSend)(prefs, sel_registerName("release"));
        }
    }

    // 2. Desk menu (inserted after Edit).
    g_desk_menu = make_menu("Desk");
    add_item(g_desk_menu, nsstr("Add Light by IP…"), "n", MOD_CMD, ACT_ADD_DEVICE, 1);
    add_item(g_desk_menu, nsstr("Create New Gang…"), "", 0ULL, ACT_CREATE_GANG, 1);
    add_item(g_desk_menu, nsstr("Rescan LAN"), "r", MOD_CMD, ACT_RESCAN, 1);
    add_sep(g_desk_menu);
    g_desk_blackout_item = add_item(g_desk_menu, nsstr("Blackout"), "", 0ULL, ACT_BLACKOUT, 1);
    g_desk_demo_item = add_item(g_desk_menu, nsstr("Try Demo Studio"), "", 0ULL, ACT_DEMO_TOGGLE, 1);
    insert_top_menu(bar, g_desk_menu, 2);

    // 3. Cue menu (inserted after Desk; populated dynamically by gaffer_sys_menu_sync).
    g_cue_menu = make_menu("Cue");
    add_item(g_cue_menu, nsstr("Save Cue…"), "s", MOD_CMD, ACT_SAVE_CUE, 1);
    insert_top_menu(bar, g_cue_menu, 3);

    // 4. Extend existing View menu cleanly.
    id view_menu = find_top_submenu(bar, "View");
    if (view_menu) {
        ((void(*)(id, SEL, BOOL))objc_msgSend)(view_menu, sel_registerName("setAutoenablesItems:"), NO);
        add_sep(view_menu);
        g_view_insp_item = add_item(view_menu, nsstr("Inspector"), "i", MOD_CMD, ACT_INSPECTOR, 1);
        g_view_mini_item = add_item(view_menu, nsstr("Pop-Out Mini Desk"), "m", MOD_CMD | MOD_SHIFT, ACT_MINI_DESK, 1);
        g_view_pro_item  = add_item(view_menu, nsstr("Pro Readouts"), "/", MOD_CMD, ACT_PRO_MODE, 1);
        add_item(view_menu, nsstr("The Hand Curves…"), "", 0ULL, ACT_HAND_CURVES, 1);
        add_sep(view_menu);
        g_view_mb_item = add_item(view_menu, nsstr("Show in Menu Bar"), "", 0ULL, ACT_MENUBAR_TOG, 1);
    }

    // 5. Event-driven observers for Appearance, Accent Color, and Reduce Motion so the
    //    app reacts immediately without needing a 1 Hz polling timer at idle.
    id bridge = ensure_bridge();
    if (bridge) {
        SEL on_prefs = sel_registerName("onPrefsChanged:");
        Class dnc_cls = objc_getClass("NSDistributedNotificationCenter");
        if (dnc_cls) {
            id dnc = ((id(*)(id, SEL))objc_msgSend)((id)dnc_cls, sel_registerName("defaultCenter"));
            if (dnc) {
                ((void(*)(id, SEL, id, SEL, id, id))objc_msgSend)(
                    dnc, sel_registerName("addObserver:selector:name:object:"),
                    bridge, on_prefs, nsstr("AppleInterfaceThemeChangedNotification"), nil);
                ((void(*)(id, SEL, id, SEL, id, id))objc_msgSend)(
                    dnc, sel_registerName("addObserver:selector:name:object:"),
                    bridge, on_prefs, nsstr("AppleColorPreferencesChangedNotification"), nil);
            }
        }
        Class ws_cls = objc_getClass("NSWorkspace");
        if (ws_cls) {
            id ws = ((id(*)(id, SEL))objc_msgSend)((id)ws_cls, sel_registerName("sharedWorkspace"));
            id nc = ws ? ((id(*)(id, SEL))objc_msgSend)(ws, sel_registerName("notificationCenter")) : nil;
            if (nc) {
                ((void(*)(id, SEL, id, SEL, id, id))objc_msgSend)(
                    nc, sel_registerName("addObserver:selector:name:object:"),
                    bridge, on_prefs, nsstr("NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification"), nil);
            }
        }
    }

    objc_autoreleasePoolPop(pool);
}

static void populate_cue_items(id menu, const uint8_t *cues, uint64_t len, int32_t active_idx, int with_keys) {
    if (!menu || !cues || len == 0) return;
    uint64_t start = 0;
    int32_t idx = 0;
    while (start < len && idx < 64) {
        uint64_t end = start;
        while (end < len && cues[end] != '\n') end++;
        if (end > start) {
            char keybuf[2] = { 0, 0 };
            if (with_keys && idx < 9) {
                keybuf[0] = (char)('1' + idx);
            }
            id it = add_item(
                menu,
                nsstr_n(cues + start, end - start),
                keybuf,
                keybuf[0] ? MOD_CMD : 0ULL,
                ACT_CUE_BASE + idx,
                1);
            set_item_state(it, idx == active_idx);
            idx++;
        }
        start = end + 1;
    }
}

void gaffer_sys_menu_sync(
    const uint8_t *status_utf8,
    uint64_t status_len,
    const uint8_t *cues_nl_utf8,
    uint64_t cues_len,
    int32_t active_cue_idx,
    int32_t flags
) {
    if (!g_menus_installed) return;
    void *pool = objc_autoreleasePoolPush();
    int blackout     = (flags & 1) != 0;
    int demo         = (flags & 2) != 0;
    int mini_open    = (flags & 4) != 0;
    int insp_open    = (flags & 8) != 0;
    int pro_mode     = (flags & 16) != 0;
    int menubar_on   = (flags & 32) != 0;
    int studio       = (flags & 256) != 0;

    set_item_title(g_desk_blackout_item, blackout ? "Restore Lights" : "Blackout");
    set_item_title(g_desk_demo_item, demo ? "Exit Demo Studio" : "Try Demo Studio");
    set_item_state(g_view_insp_item, insp_open);
    set_item_state(g_view_mini_item, mini_open);
    set_item_state(g_view_pro_item, pro_mode);
    set_item_state(g_view_mb_item, menubar_on);

    // Rebuild Cue submenu dynamically so ⌘1..⌘9 always match saved cues.
    if (g_cue_menu) {
        set_item_title(g_cue_menu, studio ? "Scene" : "Cue");
        ((void(*)(id, SEL))objc_msgSend)(g_cue_menu, sel_registerName("removeAllItems"));
        add_item(g_cue_menu, nsstr(studio ? "Save Scene…" : "Save Cue…"), "s", MOD_CMD, ACT_SAVE_CUE, 1);
        if (cues_nl_utf8 && cues_len > 0) {
            add_sep(g_cue_menu);
            populate_cue_items(g_cue_menu, cues_nl_utf8, cues_len, active_cue_idx, 1);
        }
    }

    // Sync macOS Menu Bar Extra (NSStatusItem).
    ensure_status_item(menubar_on, blackout);
    if (menubar_on && g_status_menu) {
        ((void(*)(id, SEL))objc_msgSend)(g_status_menu, sel_registerName("removeAllItems"));
        add_item(g_status_menu, nsstr_n(status_utf8, status_len), "", 0ULL, 0, 0);
        add_sep(g_status_menu);
        add_item(g_status_menu, nsstr(blackout ? "Restore Lights" : "Blackout"), "", 0ULL, ACT_BLACKOUT, 1);
        add_sep(g_status_menu);
        add_item(g_status_menu, nsstr("Master 100%"), "", 0ULL, ACT_MASTER_BASE + 100, 1);
        add_item(g_status_menu, nsstr("Master 75%"),  "", 0ULL, ACT_MASTER_BASE + 75,  1);
        add_item(g_status_menu, nsstr("Master 50%"),  "", 0ULL, ACT_MASTER_BASE + 50,  1);
        add_item(g_status_menu, nsstr("Master 25%"),  "", 0ULL, ACT_MASTER_BASE + 25,  1);
        add_item(g_status_menu, nsstr("Master Off"),  "", 0ULL, ACT_MASTER_BASE + 0,   1);
        if (cues_nl_utf8 && cues_len > 0) {
            add_sep(g_status_menu);
            populate_cue_items(g_status_menu, cues_nl_utf8, cues_len, active_cue_idx, 0);
        }
        add_sep(g_status_menu);
        id mini_it = add_item(g_status_menu, nsstr("Pop-Out Mini Desk"), "", 0ULL, ACT_MINI_DESK, 1);
        set_item_state(mini_it, mini_open);
        add_item(g_status_menu, nsstr("Show Gaffer"), "", 0ULL, ACT_SHOW_MAIN, 1);
        int32_t login_st = gaffer_sys_login_state();
        if (login_st != LOGIN_UNAVAILABLE) {
            id login_it = add_item(g_status_menu, nsstr("Open at Login"), "", 0ULL, ACT_LOGIN_TOG, 1);
            if (login_it) {
                int64_t ns_st = login_st == LOGIN_ON ? 1LL : (login_st == LOGIN_WAITING ? -1LL : 0LL);
                ((void(*)(id, SEL, int64_t))objc_msgSend)(login_it, sel_registerName("setState:"), ns_st);
            }
        }
        add_item(g_status_menu, nsstr("About Gaffer"), "", 0ULL, ACT_ABOUT, 1);
        add_sep(g_status_menu);
        add_item(g_status_menu, nsstr("Quit Gaffer"), "", 0ULL, ACT_QUIT, 1);
    }

    objc_autoreleasePoolPop(pool);
}

int32_t gaffer_sys_poll_action(void) {
    int32_t out = 0;
    pthread_mutex_lock(&g_act_mu);
    if (g_act_head != g_act_tail) {
        out = g_act_ring[g_act_head];
        g_act_head = (g_act_head + 1u) % ACT_RING_CAP;
    }
    pthread_mutex_unlock(&g_act_mu);
    return out;
}

int32_t gaffer_sys_take_prefs_dirty(void) {
    return atomic_exchange(&g_prefs_dirty, 0);
}

void gaffer_sys_menu_teardown(void) {
    void *pool = objc_autoreleasePoolPush();
    if (g_host_delegate) {
        set_lifecycle_delegate(shared_app(), g_host_delegate);
        ((void(*)(id, SEL))objc_msgSend)(g_host_delegate, sel_registerName("release"));
        g_host_delegate = nil;
        g_quit_item = nil;
    }
    if (g_bridge) {
        Class dnc_cls = objc_getClass("NSDistributedNotificationCenter");
        if (dnc_cls) {
            id dnc = ((id(*)(id, SEL))objc_msgSend)((id)dnc_cls, sel_registerName("defaultCenter"));
            if (dnc) ((void(*)(id, SEL, id))objc_msgSend)(dnc, sel_registerName("removeObserver:"), g_bridge);
        }
        Class ws_cls = objc_getClass("NSWorkspace");
        if (ws_cls) {
            id ws = ((id(*)(id, SEL))objc_msgSend)((id)ws_cls, sel_registerName("sharedWorkspace"));
            id nc = ws ? ((id(*)(id, SEL))objc_msgSend)(ws, sel_registerName("notificationCenter")) : nil;
            if (nc) ((void(*)(id, SEL, id))objc_msgSend)(nc, sel_registerName("removeObserver:"), g_bridge);
        }
    }
    ensure_status_item(0, 0);
    if (g_status_menu) {
        ((void(*)(id, SEL))objc_msgSend)(g_status_menu, sel_registerName("release"));
        g_status_menu = nil;
    }
    g_menus_installed = 0;
    objc_autoreleasePoolPop(pool);
}

const std = @import("std");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const updater = @import("../core/updater.zig");
const macos_settings = @import("macos_settings.zig");

const Sel = *const anyopaque;
const Imp = ?*const anyopaque;

const icon_on_png = @embedFile("iconon.png");
const icon_off_png = @embedFile("iconoff.png");

const cg_event_mouse_moved: u32 = 5;
const cg_hid_event_tap: u32 = 0;
const k_event_class_keyboard: u32 = 0x6B657962;
const k_event_hot_key_pressed: u32 = 5;
const key_code_j: u32 = 38;
/// Carbon modifier masks: cmdKey | shiftKey => Cmd+Shift+J.
const cmd_key: u32 = 0x0100;
const shift_key: u32 = 0x0200;
const hotkey_modifiers: u32 = cmd_key | shift_key;
const hotkey_signature: u32 = 0x5A617741;
const no_err: i32 = 0;
const event_not_handled: i32 = -9874;

/// NSVariableStatusItemLength: size the menu bar item to its content.
const ns_variable_status_item_length: f64 = -1.0;

const CGPoint = extern struct { x: f64, y: f64 };
const EventTypeSpec = extern struct { event_class: u32, event_kind: u32 };
const EventHotKeyID = extern struct { signature: u32, id: u32 };

extern fn objc_getClass(name: [*:0]const u8) ?*anyopaque;
extern fn sel_registerName(name: [*:0]const u8) Sel;
extern fn objc_allocateClassPair(superclass: ?*anyopaque, name: [*:0]const u8, extra_bytes: usize) ?*anyopaque;
extern fn objc_registerClassPair(cls: ?*anyopaque) void;
extern fn class_addMethod(cls: ?*anyopaque, name: Sel, imp: Imp, types: [*:0]const u8) bool;

extern "Carbon" fn RegisterEventHotKey(key_code: u32, modifiers: u32, hot_key_id: EventHotKeyID, target: ?*anyopaque, options: u32, out_ref: *?*anyopaque) i32;
extern "Carbon" fn UnregisterEventHotKey(ref: ?*anyopaque) i32;
extern "Carbon" fn GetApplicationEventTarget() ?*anyopaque;
extern "Carbon" fn InstallEventHandler(target: ?*anyopaque, handler_proc: HotkeyEventHandler, num_types: u32, types: [*]const EventTypeSpec, user_data: ?*anyopaque, out_ref: *?*anyopaque) i32;
extern "Carbon" fn RemoveEventHandler(handler: ?*anyopaque) i32;
extern "Carbon" fn GetEventKind(event: ?*anyopaque) u32;

const HotkeyEventHandler = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) i32;

extern "CoreGraphics" fn CGEventCreate(source: ?*anyopaque) ?*anyopaque;
extern "CoreGraphics" fn CGEventGetLocation(event: ?*anyopaque) CGPoint;
extern "CoreGraphics" fn CGEventCreateMouseEvent(source: ?*anyopaque, mouse_type: u32, cursor_position: CGPoint, button: u32) ?*anyopaque;
extern "CoreGraphics" fn CGEventPost(tap: u32, event: ?*anyopaque) void;

extern "CoreFoundation" fn CFRelease(cf: ?*anyopaque) void;
extern "CoreFoundation" fn CFDictionaryCreate(
    allocator: ?*anyopaque,
    keys: [*]const ?*const anyopaque,
    values: [*]const ?*const anyopaque,
    num_values: isize,
    key_callbacks: ?*const anyopaque,
    value_callbacks: ?*const anyopaque,
) ?*anyopaque;
extern const kCFBooleanTrue: *const anyopaque;
extern const kCFTypeDictionaryKeyCallBacks: opaque {};
extern const kCFTypeDictionaryValueCallBacks: opaque {};

/// Moving the cursor via CGEventPost requires the Accessibility (AX) trust.
/// Without it events are dropped silently, so on startup we ask the system
/// to prompt the user when the grant is missing (ad-hoc signatures change
/// on every build, which invalidates previous grants).
extern "ApplicationServices" fn AXIsProcessTrustedWithOptions(options: ?*anyopaque) bool;
extern "ApplicationServices" const kAXTrustedCheckOptionPrompt: *const anyopaque;

fn ensureAccessibilityPrompt() void {
    const keys = [_]?*const anyopaque{kAXTrustedCheckOptionPrompt};
    const values = [_]?*const anyopaque{kCFBooleanTrue};
    const options = CFDictionaryCreate(
        null,
        &keys,
        &values,
        1,
        @ptrCast(&kCFTypeDictionaryKeyCallBacks),
        @ptrCast(&kCFTypeDictionaryValueCallBacks),
    ) orelse return;
    defer CFRelease(options);
    _ = AXIsProcessTrustedWithOptions(options);
}

/// libdispatch (in libSystem): used to marshal tray updates to the main
/// thread, honoring the TrayController contract. `dispatch_get_main_queue`
/// is a macro in the headers, so the underlying queue global is declared
/// directly.
extern var _dispatch_main_q: anyopaque;
extern fn dispatch_async_f(queue: ?*anyopaque, context: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
const rtld_now: c_int = 2;
const appkit_path = "/System/Library/Frameworks/AppKit.framework/AppKit";

const sendId = @extern(*const fn (?*anyopaque, Sel) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendVoid = @extern(*const fn (?*anyopaque, Sel) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendObj = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendObjVoid = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendF64 = @extern(*const fn (?*anyopaque, Sel, f64) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendBytesLen = @extern(*const fn (?*anyopaque, Sel, [*]const u8, usize) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendUtf8 = @extern(*const fn (?*anyopaque, Sel, [*:0]const u8) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendMenuItem = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendPolicy = @extern(*const fn (?*anyopaque, Sel, i64) callconv(.c) i8, .{ .name = "objc_msgSend" });
const sendBoolArg = @extern(*const fn (?*anyopaque, Sel, i8) callconv(.c) void, .{ .name = "objc_msgSend" });

const Size = extern struct { width: f64, height: f64 };
const sendSizeVoid = @extern(*const fn (?*anyopaque, Sel, Size) callconv(.c) void, .{ .name = "objc_msgSend" });

const menu_bar_icon_pt: f64 = 18.0;

var g_on_toggle: types.HotkeyCallback = undefined;
var g_on_quit: *const fn () void = undefined;
var g_on_settings: *const fn () void = undefined;
var g_on_check_updates: *const fn () void = undefined;
var g_on_open_releases: *const fn () void = undefined;
var g_settings_host: ?types.SettingsHost = null;
var g_ns_app: ?*anyopaque = null;
var g_autorelease_pool: ?*anyopaque = null;
var g_status_item: ?*anyopaque = null;
var g_tray_button: ?*anyopaque = null;
var g_menu: ?*anyopaque = null;
var g_handler: ?*anyopaque = null;
var g_icon_on: ?*anyopaque = null;
var g_icon_off: ?*anyopaque = null;
var g_tooltip_on: ?*anyopaque = null;
var g_tooltip_off: ?*anyopaque = null;
var g_hotkey_ref: ?*anyopaque = null;
var g_event_handler: ?*anyopaque = null;
/// Update-notice menu item; hidden until a newer release is detected.
var g_notice_item: ?*anyopaque = null;
/// Text for the notice row, copied by `noticeSet` before dispatch. Written
/// only from the update thread, applied on the main thread; length 0 means
/// hidden. The buffer always keeps a NUL sentinel in place.
var g_notice_buf: [80]u8 = undefined;
var g_notice_len = std.atomic.Value(usize).init(0);

var mover_ctx_slot: u8 = 0;
var tray_ctx_slot: u8 = 0;

/// Last requested tray state; read on the main thread after dispatch so
/// rapid toggles coalesce instead of racing.
var g_tray_enabled: std.atomic.Value(bool) = std.atomic.Value(bool).init(false);

pub const InitOptions = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    on_settings: *const fn () void,
    on_check_updates: *const fn () void,
    on_open_releases: *const fn () void,
    settings_host: types.SettingsHost,
};

pub const Platform = struct {
    gpa: std.mem.Allocator,
    mover: types.MouseMover,
    tray: types.TrayController,
    notice: types.MenuNotice,

    pub fn init(opts: InitOptions) !Platform {
        g_on_toggle = opts.on_toggle;
        g_on_quit = opts.on_quit;
        g_on_settings = opts.on_settings;
        g_on_check_updates = opts.on_check_updates;
        g_on_open_releases = opts.on_open_releases;
        g_settings_host = opts.settings_host;

        if (dlopen(appkit_path, rtld_now) == null) return error.CocoaUnavailable;

        ensureAccessibilityPrompt();

        try installTray();

        var spec = [1]EventTypeSpec{.{ .event_class = k_event_class_keyboard, .event_kind = k_event_hot_key_pressed }};
        var handler_ref: ?*anyopaque = null;
        if (InstallEventHandler(GetApplicationEventTarget(), carbonHotkeyEventHandler, 1, &spec, null, &handler_ref) != no_err) {
            return error.EventHandlerInstallFailed;
        }
        g_event_handler = handler_ref;

        var hotkey_ref: ?*anyopaque = null;
        const hot_key_id = EventHotKeyID{ .signature = hotkey_signature, .id = 1 };
        if (RegisterEventHotKey(key_code_j, hotkey_modifiers, hot_key_id, GetApplicationEventTarget(), 0, &hotkey_ref) != no_err) {
            return error.HotkeyRegisterFailed;
        }
        g_hotkey_ref = hotkey_ref;

        return .{
            .gpa = opts.gpa,
            .mover = .{ .ctx = @ptrCast(&mover_ctx_slot), .getPosFn = getPointerPos, .moveToFn = movePointerTo },
            .tray = .{ .ctx = @ptrCast(&tray_ctx_slot), .setEnabledFn = traySetEnabled },
            .notice = .{ .ctx = @ptrCast(&tray_ctx_slot), .setNoticeFn = noticeSet },
        };
    }

    pub fn deinit(self: *Platform) void {
        _ = self;
        if (g_status_item) |item| {
            if (objc_getClass("NSStatusBar")) |cls| {
                if (sendId(cls, sel_registerName("systemStatusBar"))) |bar| {
                    sendObjVoid(bar, sel_registerName("removeStatusItem:"), item);
                }
            }
        }
        if (g_hotkey_ref) |ref| _ = UnregisterEventHotKey(ref);
        if (g_event_handler) |handler| _ = RemoveEventHandler(handler);
        if (g_autorelease_pool) |pool| sendVoid(pool, sel_registerName("drain"));
        g_ns_app = null;
        g_autorelease_pool = null;
        g_status_item = null;
        g_tray_button = null;
        g_menu = null;
        g_handler = null;
        g_icon_on = null;
        g_icon_off = null;
        g_tooltip_on = null;
        g_tooltip_off = null;
        g_hotkey_ref = null;
        g_event_handler = null;
        g_notice_item = null;
        g_notice_len.store(0, .seq_cst);
    }

    pub fn run(self: *Platform) void {
        _ = self;
        const cls = objc_getClass("NSApplication") orelse return;
        const app = sendId(cls, sel_registerName("sharedApplication")) orelse return;
        g_ns_app = app;
        _ = sendPolicy(app, sel_registerName("setActivationPolicy:"), 1);
        sendBoolArg(app, sel_registerName("activateIgnoringOtherApps:"), 1);
        sendVoid(app, sel_registerName("finishLaunching"));
        g_autorelease_pool = allocInit("NSAutoreleasePool");
        sendVoid(app, sel_registerName("run"));
    }
};

fn installTray() !void {
    _ = installHandlerClass() orelse return error.CocoaUnavailable;
    const handler = allocInit("ZigAwayHandler") orelse return error.CocoaUnavailable;
    g_handler = handler;

    const status_bar_cls = objc_getClass("NSStatusBar") orelse return error.CocoaUnavailable;
    const status_bar = sendId(status_bar_cls, sel_registerName("systemStatusBar")) orelse return error.CocoaUnavailable;
    const item = sendF64(status_bar, sel_registerName("statusItemWithLength:"), ns_variable_status_item_length) orelse return error.CocoaUnavailable;
    g_status_item = item;

    const button = sendId(item, sel_registerName("button")) orelse return error.CocoaUnavailable;
    g_tray_button = button;

    g_icon_off = loadPngImage(icon_off_png);
    g_icon_on = loadPngImage(icon_on_png);
    g_tooltip_off = nsString(config.tooltip_disabled.ptr);
    g_tooltip_on = nsString(config.tooltip_enabled.ptr);

    if (g_icon_off) |img| sendObjVoid(button, sel_registerName("setImage:"), img);
    if (g_tooltip_off) |tip| sendObjVoid(button, sel_registerName("setToolTip:"), tip);

    const menu = buildMenu(handler) orelse return error.CocoaUnavailable;
    g_menu = menu;
    sendObjVoid(item, sel_registerName("setMenu:"), menu);
}

fn installHandlerClass() ?*anyopaque {
    const super_cls = objc_getClass("NSObject") orelse return null;
    const cls = objc_allocateClassPair(super_cls, "ZigAwayHandler", 0) orelse return null;
    _ = class_addMethod(cls, sel_registerName("toggleClicked:"), @ptrCast(&toggleClickedImp), "v@:");
    _ = class_addMethod(cls, sel_registerName("quitClicked:"), @ptrCast(&quitClickedImp), "v@:");
    _ = class_addMethod(cls, sel_registerName("noticeClicked:"), @ptrCast(&noticeClickedImp), "v@:");
    _ = class_addMethod(cls, sel_registerName("checkUpdatesClicked:"), @ptrCast(&checkUpdatesClickedImp), "v@:");
    _ = class_addMethod(cls, sel_registerName("settingsClicked:"), @ptrCast(&settingsClickedImp), "v@:");
    objc_registerClassPair(cls);
    return objc_getClass("ZigAwayHandler");
}

fn buildMenu(handler: ?*anyopaque) ?*anyopaque {
    const cls = objc_getClass("NSMenu") orelse return null;
    const raw = sendId(cls, sel_registerName("alloc")) orelse return null;
    const menu = sendObj(raw, sel_registerName("initWithTitle:"), nsString("")) orelse return null;
    g_notice_item = appendMenuItem(menu, handler, "New version", "noticeClicked:") orelse return null;
    if (g_notice_item) |item| sendBoolArg(item, sel_registerName("setHidden:"), 1);
    appendSeparator(menu);
    _ = appendMenuItem(menu, handler, config.menu_toggle_label.ptr, "toggleClicked:") orelse return null;
    appendSeparator(menu);
    _ = appendMenuItem(menu, handler, config.menu_check_updates_label.ptr, "checkUpdatesClicked:") orelse return null;
    _ = appendMenuItem(menu, handler, config.menu_settings_label.ptr, "settingsClicked:") orelse return null;
    appendSeparator(menu);
    _ = appendMenuItem(menu, handler, config.menu_quit_label.ptr, "quitClicked:") orelse return null;
    return menu;
}

fn appendSeparator(menu: ?*anyopaque) void {
    const cls = objc_getClass("NSMenuItem") orelse return;
    if (sendId(cls, sel_registerName("separatorItem"))) |sep| {
        sendObjVoid(menu, sel_registerName("addItem:"), sep);
    }
}

fn appendMenuItem(menu: ?*anyopaque, handler: ?*anyopaque, title: [*:0]const u8, action: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSMenuItem") orelse return null;
    const raw = sendId(cls, sel_registerName("alloc")) orelse return null;
    const item = sendMenuItem(
        raw,
        sel_registerName("initWithTitle:action:keyEquivalent:"),
        nsString(title),
        @ptrCast(@constCast(sel_registerName(action))),
        nsString(""),
    ) orelse return null;
    sendObjVoid(item, sel_registerName("setTarget:"), handler);
    sendObjVoid(menu, sel_registerName("addItem:"), item);
    return item;
}

fn allocInit(class_name: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass(class_name) orelse return null;
    const raw = sendId(cls, sel_registerName("alloc")) orelse return null;
    return sendId(raw, sel_registerName("init"));
}

fn nsString(utf8: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSString") orelse return null;
    return sendUtf8(cls, sel_registerName("stringWithUTF8String:"), utf8);
}

fn loadPngImage(png: []const u8) ?*anyopaque {
    const data_cls = objc_getClass("NSData") orelse return null;
    const data_raw = sendId(data_cls, sel_registerName("alloc")) orelse return null;
    const data = sendBytesLen(data_raw, sel_registerName("initWithBytes:length:"), png.ptr, png.len) orelse return null;
    defer CFRelease(data);
    const image_cls = objc_getClass("NSImage") orelse return null;
    const image_raw = sendId(image_cls, sel_registerName("alloc")) orelse return null;
    const image = sendObj(image_raw, sel_registerName("initWithData:"), data) orelse return null;
    sendSizeVoid(image, sel_registerName("setSize:"), .{ .width = menu_bar_icon_pt, .height = menu_bar_icon_pt });
    sendBoolArg(image, sel_registerName("setTemplate:"), 1);
    return image;
}

fn toggleClickedImp(_: ?*anyopaque, _: Sel) callconv(.c) void {
    g_on_toggle.fire();
}

fn quitClickedImp(_: ?*anyopaque, _: Sel) callconv(.c) void {
    g_on_quit();
    if (g_ns_app) |app| sendObjVoid(app, sel_registerName("terminate:"), null);
}

fn noticeClickedImp(_: ?*anyopaque, _: Sel) callconv(.c) void {
    g_on_open_releases();
}

fn checkUpdatesClickedImp(_: ?*anyopaque, _: Sel) callconv(.c) void {
    g_on_check_updates();
}

fn settingsClickedImp(_: ?*anyopaque, _: Sel) callconv(.c) void {
    g_on_settings();
}

fn carbonHotkeyEventHandler(_: ?*anyopaque, event: ?*anyopaque, _: ?*anyopaque) callconv(.c) i32 {
    if (event == null) return event_not_handled;
    if (GetEventKind(event) == k_event_hot_key_pressed) {
        g_on_toggle.fire();
        return no_err;
    }
    return event_not_handled;
}

fn traySetEnabled(_: *anyopaque, enabled: bool) void {
    g_tray_enabled.store(enabled, .seq_cst);
    dispatch_async_f(@ptrCast(&_dispatch_main_q), null, applyTrayEnabledIdle);
}

fn applyTrayEnabledIdle(_: ?*anyopaque) callconv(.c) void {
    applyTrayEnabled(g_tray_enabled.load(.seq_cst));
}

/// Shows the settings window on the main thread.
pub fn showSettings() void {
    dispatch_async_f(@ptrCast(&_dispatch_main_q), null, showSettingsIdle);
}

/// Status line in the settings window ("Checking...", "Up to date", ...).
pub fn setUpdateStatus(text: ?[]const u8) void {
    macos_settings.setStatus(text);
}

fn showSettingsIdle(_: ?*anyopaque) callconv(.c) void {
    if (g_settings_host) |*host| macos_settings.showWindow(host);
}

/// Opens the releases page in the default browser.
pub fn openReleasesPage(io: std.Io) void {
    var url_buf: [256]u8 = undefined;
    const url = std.fmt.bufPrintZ(&url_buf, "{s}", .{updater.releases_page_url}) catch return;
    var child = std.process.spawn(io, .{
        .argv = &.{ "/usr/bin/open", url },
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return;
    _ = child.wait(io) catch {};
}

fn noticeSet(_: *anyopaque, text: ?[]const u8) void {
    if (text) |t| {
        const n = @min(t.len, g_notice_buf.len - 1);
        @memcpy(g_notice_buf[0..n], t[0..n]);
        g_notice_buf[n] = 0;
        g_notice_len.store(n, .seq_cst);
    } else {
        g_notice_len.store(0, .seq_cst);
    }
    dispatch_async_f(@ptrCast(&_dispatch_main_q), null, applyNoticeIdle);
}

fn applyNoticeIdle(_: ?*anyopaque) callconv(.c) void {
    applyNotice(g_notice_len.load(.seq_cst));
}

/// Must run on the main/AppKit thread.
fn applyNotice(len: usize) void {
    const item = g_notice_item orelse return;
    if (len == 0) {
        sendBoolArg(item, sel_registerName("setHidden:"), 1);
        return;
    }
    if (nsString(@ptrCast(&g_notice_buf))) |title| {
        sendObjVoid(item, sel_registerName("setTitle:"), title);
    }
    sendBoolArg(item, sel_registerName("setHidden:"), 0);
}

/// Must run on the main/AppKit thread.
fn applyTrayEnabled(enabled: bool) void {
    const button = g_tray_button orelse return;
    if (enabled) {
        if (g_icon_on) |img| sendObjVoid(button, sel_registerName("setImage:"), img);
        if (g_tooltip_on) |tip| sendObjVoid(button, sel_registerName("setToolTip:"), tip);
    } else {
        if (g_icon_off) |img| sendObjVoid(button, sel_registerName("setImage:"), img);
        if (g_tooltip_off) |tip| sendObjVoid(button, sel_registerName("setToolTip:"), tip);
    }
}

fn cgPointToPoint(p: CGPoint) types.Point {
    const lo = @as(f64, @floatFromInt(std.math.minInt(i32)));
    const hi = @as(f64, @floatFromInt(std.math.maxInt(i32)));
    return .{
        .x = @intFromFloat(std.math.clamp(@round(p.x), lo, hi)),
        .y = @intFromFloat(std.math.clamp(@round(p.y), lo, hi)),
    };
}

fn getPointerPos(_: *anyopaque) types.Point {
    const probe = CGEventCreate(null) orelse return .{ .x = 0, .y = 0 };
    const current = CGEventGetLocation(probe);
    CFRelease(probe);
    return cgPointToPoint(current);
}

fn movePointerTo(_: *anyopaque, target: types.Point) void {
    const position = CGPoint{
        .x = @floatFromInt(target.x),
        .y = @floatFromInt(target.y),
    };
    const event = CGEventCreateMouseEvent(null, cg_event_mouse_moved, position, 0) orelse return;
    CGEventPost(cg_hid_event_tap, event);
    CFRelease(event);
}

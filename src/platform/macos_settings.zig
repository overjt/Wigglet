//! Native macOS settings window, built entirely through the Objective-C
//! runtime (same zero-dependency approach as `macos.zig`).
//!
//! Layout: NSVisualEffectView content + vertical NSStackView; dark vibrant
//! appearance for a modern look. Control callbacks live on a dedicated
//! handler class and funnel through `applyFromControls` into the
//! `types.SettingsHost`, which live-applies and persists the settings.

const std = @import("std");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const settings_mod = @import("../core/settings.zig");

const Sel = *const anyopaque;

extern fn objc_getClass(name: [*:0]const u8) ?*anyopaque;
extern fn sel_registerName(name: [*:0]const u8) Sel;
extern fn objc_allocateClassPair(superclass: ?*anyopaque, name: [*:0]const u8, extra_bytes: usize) ?*anyopaque;
extern fn objc_registerClassPair(cls: ?*anyopaque) void;
extern fn class_addMethod(cls: ?*anyopaque, name: Sel, imp: ?*const anyopaque, types: [*:0]const u8) bool;

const sendId = @extern(*const fn (?*anyopaque, Sel) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendVoid = @extern(*const fn (?*anyopaque, Sel) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendObj = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendObjVoid = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendUtf8 = @extern(*const fn (?*anyopaque, Sel, [*:0]const u8) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendUtf8Ret = @extern(*const fn (?*anyopaque, Sel) callconv(.c) ?[*:0]const u8, .{ .name = "objc_msgSend" });
const sendBoolArg = @extern(*const fn (?*anyopaque, Sel, i8) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendF64Ret = @extern(*const fn (?*anyopaque, Sel) callconv(.c) f64, .{ .name = "objc_msgSend" });
const sendI64Ret = @extern(*const fn (?*anyopaque, Sel) callconv(.c) i64, .{ .name = "objc_msgSend" });
const sendF64Void = @extern(*const fn (?*anyopaque, Sel, f64) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendI64Void = @extern(*const fn (?*anyopaque, Sel, i64) callconv(.c) void, .{ .name = "objc_msgSend" });

// Multi-argument / struct-argument message shapes used by this window.
const sendWindowInit = @extern(*const fn (?*anyopaque, Sel, NSRect, u64, u64, i8) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendRect = @extern(*const fn (?*anyopaque, Sel, NSRect) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendRectBool = @extern(*const fn (?*anyopaque, Sel, NSRect, i8) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendInsets = @extern(*const fn (?*anyopaque, Sel, NSEdgeInsets) callconv(.c) void, .{ .name = "objc_msgSend" });
const sendFont = @extern(*const fn (?*anyopaque, Sel, f64) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendTriple = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendVfl = @extern(*const fn (?*anyopaque, Sel, ?*anyopaque, u64, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendDict = @extern(*const fn (?*anyopaque, Sel, [*]const ?*anyopaque, [*]const ?*anyopaque, usize) callconv(.c) ?*anyopaque, .{ .name = "objc_msgSend" });
const sendErrRet = @extern(*const fn (?*anyopaque, Sel, ?*?*anyopaque) callconv(.c) i8, .{ .name = "objc_msgSend" });

const NSRect = extern struct { x: f64, y: f64, w: f64, h: f64 };
const NSEdgeInsets = extern struct { top: f64, left: f64, bottom: f64, right: f64 };

const zero_rect = NSRect{ .x = 0, .y = 0, .w = 0, .h = 0 };
const window_width: f64 = 440;
const window_height: f64 = 470;

const check_interval_choices = [_]u32{ 6, 12, 24, 48 };

var g_window: ?*anyopaque = null;
var g_handler: ?*anyopaque = null;
var g_host: ?*types.SettingsHost = null;

var g_interval_slider: ?*anyopaque = null;
var g_interval_value: ?*anyopaque = null;
var g_amplitude_slider: ?*anyopaque = null;
var g_amplitude_value: ?*anyopaque = null;
var g_check_updates_box: ?*anyopaque = null;
var g_interval_popup: ?*anyopaque = null;
var g_autostart_box: ?*anyopaque = null;
var g_start_enabled_box: ?*anyopaque = null;
var g_status_label: ?*anyopaque = null;
var g_autostart_supported = false;

/// Scratch buffers for live-updating value labels (main thread only).
var g_fmt_buf_a: [24]u8 = undefined;
var g_fmt_buf_b: [24]u8 = undefined;

/// Status line text; copied before marshalling to the main thread.
var g_status_buf: [96]u8 = undefined;
var g_status_len = std.atomic.Value(usize).init(0);

// ---------------------------------------------------------------------------
// Public entry points
// ---------------------------------------------------------------------------

/// Must be called on the main thread (macos.zig dispatches for us).
pub fn showWindow(host: *types.SettingsHost) void {
    g_host = host;
    if (g_window == null) {
        g_autostart_supported = autostartSupported();
        g_window = buildWindow();
    }
    if (g_window == null) return;
    syncControlsFromSettings();
    const cls = objc_getClass("NSApplication") orelse return;
    const app = sendId(cls, sel_registerName("sharedApplication")) orelse return;
    sendBoolArg(app, sel_registerName("activateIgnoringOtherApps:"), 1);
    sendObjVoid(g_window, sel_registerName("makeKeyAndOrderFront:"), null);
}

/// Updates the status line under the Check Now button. `text == null`
/// clears it. Safe to call from any thread (marshals to the main thread).
pub fn setStatus(text: ?[]const u8) void {
    if (text) |t| {
        const n = @min(t.len, g_status_buf.len - 1);
        @memcpy(g_status_buf[0..n], t[0..n]);
        g_status_buf[n] = 0;
        g_status_len.store(n, .seq_cst);
    } else {
        g_status_len.store(0, .seq_cst);
    }
    dispatchAsyncMain(applyStatusIdle);
}

// ---------------------------------------------------------------------------
// libdispatch marshalling
// ---------------------------------------------------------------------------

extern var _dispatch_main_q: anyopaque;
extern fn dispatch_async_f(queue: ?*anyopaque, context: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;

fn dispatchAsyncMain(work: *const fn (?*anyopaque) callconv(.c) void) void {
    dispatch_async_f(@ptrCast(&_dispatch_main_q), null, work);
}

// ---------------------------------------------------------------------------
// Window construction
// ---------------------------------------------------------------------------

fn buildWindow() ?*anyopaque {
    _ = installHandlerClass() orelse return null;
    g_handler = allocInit("ZigAwaySettingsHandler") orelse return null;

    const window_cls = objc_getClass("NSWindow") orelse return null;
    const raw = sendId(window_cls, sel_registerName("alloc")) orelse return null;
    const rect = NSRect{ .x = 0, .y = 0, .w = window_width, .h = window_height };
    // styleMask 3 = titled | closable; backing 2 = buffered.
    const window = sendWindowInit(raw, sel_registerName("initWithContentRect:styleMask:backing:defer:"), rect, 3, 2, 0) orelse return null;
    sendObjVoid(window, sel_registerName("setTitle:"), nsString(config.settings_window_title));
    sendBoolArg(window, sel_registerName("setReleasedWhenClosed:"), 0);

    const content = buildContentView() orelse return null;
    sendObjVoid(window, sel_registerName("setContentView:"), content);

    const appearance_cls = objc_getClass("NSAppearance") orelse return window;
    if (sendObj(appearance_cls, sel_registerName("appearanceNamed:"), nsString("NSAppearanceNameVibrantDark"))) |appearance| {
        sendObjVoid(window, sel_registerName("setAppearance:"), appearance);
    }
    return window;
}

fn buildContentView() ?*anyopaque {
    const vev_cls = objc_getClass("NSVisualEffectView") orelse return null;
    const vev_raw = sendId(vev_cls, sel_registerName("alloc")) orelse return null;
    const rect = NSRect{ .x = 0, .y = 0, .w = window_width, .h = window_height };
    const vev = sendRect(vev_raw, sel_registerName("initWithFrame:"), rect) orelse return null;
    sendI64Void(vev, sel_registerName("setBlendingMode:"), 1); // behind window
    sendI64Void(vev, sel_registerName("setMaterial:"), 21); // under-window background
    sendI64Void(vev, sel_registerName("setState:"), 1); // always active

    const stack = buildStack() orelse return null;
    sendObjVoid(vev, sel_registerName("addSubview:"), stack);
    sendInsets(stack, sel_registerName("setEdgeInsets:"), .{ .top = 20, .left = 20, .bottom = 20, .right = 20 });
    sendBoolArg(stack, sel_registerName("setTranslatesAutoresizingMaskIntoConstraints:"), 0);

    if (!pinToSuperview(vev, stack)) return null;
    return vev;
}

fn buildStack() ?*anyopaque {
    const stack = verticalStack() orelse return null;

    // --- Jiggler section -------------------------------------------------
    addArranged(stack, sectionTitle(config.settings_group_jiggler, 13));

    const interval_row = horizontalRow() orelse return null;
    addArranged(interval_row, label(config.settings_interval_label));
    g_interval_value = label("");
    addArranged(interval_row, g_interval_value);
    addArranged(stack, interval_row);
    g_interval_slider = addSlider(@floatFromInt(settings_mod.min_interval_ms), @floatFromInt(settings_mod.max_interval_ms), "intervalChanged:");
    addArranged(stack, g_interval_slider);

    const amp_row = horizontalRow() orelse return null;
    addArranged(amp_row, label(config.settings_amplitude_label));
    g_amplitude_value = label("");
    addArranged(amp_row, g_amplitude_value);
    addArranged(stack, amp_row);
    g_amplitude_slider = addSlider(@floatFromInt(settings_mod.min_amplitude_px), @floatFromInt(settings_mod.max_amplitude_px), "amplitudeChanged:");
    addArranged(stack, g_amplitude_slider);

    addArranged(stack, separatorLine());

    // --- Updates section -------------------------------------------------
    addArranged(stack, sectionTitle(config.settings_group_updates, 13));
    g_check_updates_box = addCheckbox(config.settings_check_updates_label, "checkUpdatesChanged:");
    addArranged(stack, g_check_updates_box);

    const freq_row = horizontalRow() orelse return null;
    addArranged(freq_row, label(config.settings_check_interval_label));
    g_interval_popup = buildIntervalPopup();
    addArranged(freq_row, g_interval_popup);
    addArranged(stack, freq_row);

    const check_row = horizontalRow() orelse return null;
    addArranged(check_row, button(config.settings_check_now_label, "checkNowClicked:"));
    g_status_label = label("");
    addArranged(check_row, g_status_label);
    addArranged(stack, check_row);

    addArranged(stack, separatorLine());

    // --- General section -------------------------------------------------
    addArranged(stack, sectionTitle(config.settings_group_general, 13));
    const autostart_title = if (g_autostart_supported) config.settings_autostart_label else config.settings_autostart_unavailable;
    g_autostart_box = addCheckbox(autostart_title, "autostartChanged:");
    if (!g_autostart_supported) {
        if (g_autostart_box) |b| sendBoolArg(b, sel_registerName("setEnabled:"), 0);
    }
    addArranged(stack, g_autostart_box);
    g_start_enabled_box = addCheckbox(config.settings_start_enabled_label, "startEnabledChanged:");
    addArranged(stack, g_start_enabled_box);

    return stack;
}

fn installHandlerClass() ?*anyopaque {
    const super_cls = objc_getClass("NSObject") orelse return null;
    const cls = objc_allocateClassPair(super_cls, "ZigAwaySettingsHandler", 0) orelse return null;
    _ = class_addMethod(cls, sel_registerName("intervalChanged:"), @ptrCast(&intervalChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("amplitudeChanged:"), @ptrCast(&amplitudeChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("checkUpdatesChanged:"), @ptrCast(&checkUpdatesChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("popupChanged:"), @ptrCast(&popupChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("autostartChanged:"), @ptrCast(&autostartChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("startEnabledChanged:"), @ptrCast(&startEnabledChangedImp), "v@:@");
    _ = class_addMethod(cls, sel_registerName("checkNowClicked:"), @ptrCast(&checkNowClickedImp), "v@:@");
    objc_registerClassPair(cls);
    return objc_getClass("ZigAwaySettingsHandler");
}

// ---------------------------------------------------------------------------
// Control factories
// ---------------------------------------------------------------------------

fn allocInit(class_name: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass(class_name) orelse return null;
    const raw = sendId(cls, sel_registerName("alloc")) orelse return null;
    return sendId(raw, sel_registerName("init"));
}

fn nsString(utf8: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSString") orelse return null;
    return sendUtf8(cls, sel_registerName("stringWithUTF8String:"), utf8);
}

fn label(text: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSTextField") orelse return null;
    return sendObj(cls, sel_registerName("labelWithString:"), nsString(text));
}

fn sectionTitle(text: [*:0]const u8, size: f64) ?*anyopaque {
    const l = label(text) orelse return null;
    const font_cls = objc_getClass("NSFont");
    if (font_cls) |cls| {
        if (sendFont(cls, sel_registerName("boldSystemFontOfSize:"), size)) |font| {
            sendObjVoid(l, sel_registerName("setFont:"), font);
        }
    }
    return l;
}

fn verticalStack() ?*anyopaque {
    const stack_cls = objc_getClass("NSStackView") orelse return null;
    const raw = sendId(stack_cls, sel_registerName("alloc")) orelse return null;
    const stack = sendRect(raw, sel_registerName("initWithFrame:"), zero_rect) orelse return null;
    sendI64Void(stack, sel_registerName("setOrientation:"), 1); // vertical
    sendF64Void(stack, sel_registerName("setSpacing:"), 10);
    return stack;
}

fn horizontalRow() ?*anyopaque {
    const stack_cls = objc_getClass("NSStackView") orelse return null;
    const raw = sendId(stack_cls, sel_registerName("alloc")) orelse return null;
    const row = sendRect(raw, sel_registerName("initWithFrame:"), zero_rect) orelse return null;
    sendI64Void(row, sel_registerName("setOrientation:"), 0); // horizontal
    sendF64Void(row, sel_registerName("setSpacing:"), 8);
    return row;
}

fn addArranged(stack: ?*anyopaque, view: ?*anyopaque) void {
    if (stack == null or view == null) return;
    sendObjVoid(stack, sel_registerName("addArrangedSubview:"), view);
}

fn addSlider(min_v: f64, max_v: f64, action: [*:0]const u8) ?*anyopaque {
    const slider_cls = objc_getClass("NSSlider") orelse return null;
    const raw = sendId(slider_cls, sel_registerName("alloc")) orelse return null;
    const slider = sendRect(raw, sel_registerName("initWithFrame:"), zero_rect) orelse return null;
    sendF64Void(slider, sel_registerName("setMinValue:"), min_v);
    sendF64Void(slider, sel_registerName("setMaxValue:"), max_v);
    sendObjVoid(slider, sel_registerName("setTarget:"), g_handler);
    sendObjVoid(slider, sel_registerName("setAction:"), @ptrCast(@constCast(sel_registerName(action))));
    return slider;
}

fn addCheckbox(text: [*:0]const u8, action: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSButton") orelse return null;
    return sendTriple(cls, sel_registerName("checkboxWithTitle:target:action:"), nsString(text), g_handler, @ptrCast(@constCast(sel_registerName(action))));
}

fn button(text: [*:0]const u8, action: [*:0]const u8) ?*anyopaque {
    const cls = objc_getClass("NSButton") orelse return null;
    return sendTriple(cls, sel_registerName("buttonWithTitle:target:action:"), nsString(text), g_handler, @ptrCast(@constCast(sel_registerName(action))));
}

fn buildIntervalPopup() ?*anyopaque {
    const cls = objc_getClass("NSPopUpButton") orelse return null;
    const raw = sendId(cls, sel_registerName("alloc")) orelse return null;
    const rect = NSRect{ .x = 0, .y = 0, .w = 120, .h = 24 };
    const popup = sendRectBool(raw, sel_registerName("initWithFrame:pullsDown:"), rect, 0) orelse return null;
    var buf: [32]u8 = undefined;
    for (check_interval_choices) |hours| {
        const text = std.fmt.bufPrintZ(&buf, "{d} h", .{hours}) catch continue;
        sendObjVoid(popup, sel_registerName("addItemWithTitle:"), nsString(text.ptr));
    }
    sendObjVoid(popup, sel_registerName("setTarget:"), g_handler);
    sendObjVoid(popup, sel_registerName("setAction:"), @ptrCast(@constCast(sel_registerName("popupChanged:"))));
    return popup;
}

fn separatorLine() ?*anyopaque {
    const box = allocInit("NSBox") orelse return null;
    sendI64Void(box, sel_registerName("setBoxType:"), 2); // NSBoxSeparator
    return box;
}

/// Activates "H:|[stack]|" and "V:|[stack]|" constraints.
fn pinToSuperview(container: ?*anyopaque, child: ?*anyopaque) bool {
    const dict_cls = objc_getClass("NSDictionary") orelse return false;
    const stack_str = nsString("stack") orelse return false;
    const keys = [_]?*anyopaque{stack_str};
    const objs = [_]?*anyopaque{child};
    const views = sendDict(dict_cls, sel_registerName("dictionaryWithObjects:forKeys:count:"), &objs, &keys, 1) orelse return false;

    const cls = objc_getClass("NSLayoutConstraint") orelse return false;
    var buf: [32]u8 = undefined;
    inline for (.{ "H:|[stack]|", "V:|[stack]|" }) |fmt| {
        const format = std.fmt.bufPrintZ(&buf, "{s}", .{fmt}) catch return false;
        const constraints = sendVfl(cls, sel_registerName("constraintsWithVisualFormat:options:metrics:views:"), nsString(format.ptr), 0, null, views) orelse return false;
        sendObjVoid(container, sel_registerName("addConstraints:"), constraints);
    }
    return true;
}

// ---------------------------------------------------------------------------
// Value plumbing
// ---------------------------------------------------------------------------

/// Formats into `buf` and NUL-terminates so the result can back an NSString.
fn formatMs(buf: []u8, ms: u64) [*:0]const u8 {
    const end = buf.len - 1;
    const text = std.fmt.bufPrint(buf[0..end], "{d} ms", .{ms}) catch return "";
    buf[text.len] = 0;
    return buf[0..text.len :0].ptr;
}

fn formatPx(buf: []u8, px: i32) [*:0]const u8 {
    const end = buf.len - 1;
    const text = std.fmt.bufPrint(buf[0..end], "{d} px", .{px}) catch return "";
    buf[text.len] = 0;
    return buf[0..text.len :0].ptr;
}

fn sliderDouble(slider: ?*anyopaque) f64 {
    const s = slider orelse return 0;
    return sendF64Ret(s, sel_registerName("doubleValue"));
}

fn checkboxOn(box: ?*anyopaque) bool {
    const b = box orelse return false;
    return sendI64Ret(b, sel_registerName("state")) == 1;
}

fn popupChoice(popup: ?*anyopaque) u32 {
    const p = popup orelse return check_interval_choices[defaultChoiceIndex()];
    const idx = sendI64Ret(p, sel_registerName("indexOfSelectedItem"));
    if (idx < 0 or idx >= check_interval_choices.len) return check_interval_choices[defaultChoiceIndex()];
    return check_interval_choices[@intCast(idx)];
}

fn defaultChoiceIndex() usize {
    for (check_interval_choices, 0..) |hours, i| {
        if (hours == settings_mod.default_check_interval_hours) return i;
    }
    return 0;
}

fn choiceIndex(hours: u32) usize {
    for (check_interval_choices, 0..) |h, i| {
        if (h == hours) return i;
    }
    return defaultChoiceIndex();
}

/// Pushes the current control values into the host (live apply + persist).
fn applyFromControls() void {
    const host = g_host orelse return;
    var autostart = checkboxOn(g_autostart_box);
    if (g_autostart_supported and autostart != autostartGet()) {
        if (!autostartSet(autostart)) {
            autostart = !autostart; // system refused; keep checkbox honest
            if (g_autostart_box) |b| sendI64Void(b, sel_registerName("setState:"), if (autostart) 1 else 0);
        }
    }
    const s = settings_mod.Settings{
        .interval_ms = @intFromFloat(@round(sliderDouble(g_interval_slider))),
        .amplitude_px = @intFromFloat(@round(sliderDouble(g_amplitude_slider))),
        .check_updates = checkboxOn(g_check_updates_box),
        .check_interval_hours = popupChoice(g_interval_popup),
        .autostart = autostart,
        .start_enabled = checkboxOn(g_start_enabled_box),
    };
    host.onApplyFn(host.ctx, s);
}

/// Reflects the current settings (and OS autostart state) into the controls.
fn syncControlsFromSettings() void {
    const host = g_host orelse return;
    const s = host.getSettingsFn(host.ctx);

    if (g_interval_slider) |sl| sendF64Void(sl, sel_registerName("setDoubleValue:"), @floatFromInt(s.interval_ms));
    if (g_amplitude_slider) |sl| sendF64Void(sl, sel_registerName("setDoubleValue:"), @floatFromInt(s.amplitude_px));
    if (g_check_updates_box) |b| sendI64Void(b, sel_registerName("setState:"), if (s.check_updates) 1 else 0);
    if (g_interval_popup) |p| sendI64Void(p, sel_registerName("selectItemAtIndex:"), @intCast(choiceIndex(s.check_interval_hours)));
    if (g_start_enabled_box) |b| sendI64Void(b, sel_registerName("setState:"), if (s.start_enabled) 1 else 0);
    if (g_autostart_box) |b| {
        const on = if (g_autostart_supported) autostartGet() else false;
        sendI64Void(b, sel_registerName("setState:"), if (on) 1 else 0);
    }
    updateValueLabels(s.interval_ms, s.amplitude_px);
}

fn updateValueLabels(interval_ms: u64, amplitude_px: i32) void {
    if (g_interval_value) |v| {
        sendObjVoid(v, sel_registerName("setStringValue:"), nsString(formatMs(&g_fmt_buf_a, interval_ms)));
    }
    if (g_amplitude_value) |v| {
        sendObjVoid(v, sel_registerName("setStringValue:"), nsString(formatPx(&g_fmt_buf_b, amplitude_px)));
    }
}

fn applyStatusIdle(_: ?*anyopaque) callconv(.c) void {
    const len = g_status_len.load(.seq_cst);
    const l = g_status_label orelse return;
    if (len == 0) {
        sendObjVoid(l, sel_registerName("setStringValue:"), nsString(""));
    } else {
        sendObjVoid(l, sel_registerName("setStringValue:"), nsString(@ptrCast(&g_status_buf)));
    }
}

// ---------------------------------------------------------------------------
// Handler IMPs
// ---------------------------------------------------------------------------

fn intervalChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    const host = g_host orelse return;
    const s = host.getSettingsFn(host.ctx);
    const ms: u64 = @intFromFloat(@round(sliderDouble(g_interval_slider)));
    updateValueLabels(ms, s.amplitude_px);
    applyFromControls();
}

fn amplitudeChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    const host = g_host orelse return;
    const s = host.getSettingsFn(host.ctx);
    const px: i32 = @intFromFloat(@round(sliderDouble(g_amplitude_slider)));
    updateValueLabels(s.interval_ms, px);
    applyFromControls();
}

fn checkUpdatesChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn popupChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn autostartChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn startEnabledChangedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn checkNowClickedImp(_: ?*anyopaque, _: Sel, _: ?*anyopaque) callconv(.c) void {
    const host = g_host orelse return;
    setStatus("Checking for updates...");
    host.onCheckUpdatesFn(host.ctx);
}

// ---------------------------------------------------------------------------
// Autostart via SMAppService (macOS 13+; requires an .app bundle)
// ---------------------------------------------------------------------------

fn autostartSupported() bool {
    if (objc_getClass("SMAppService") == null) return false;
    const bundle_cls = objc_getClass("NSBundle") orelse return false;
    const bundle = sendId(bundle_cls, sel_registerName("mainBundle")) orelse return false;
    const path = sendId(bundle, sel_registerName("bundlePath")) orelse return false;
    const utf8 = sendUtf8Ret(path, sel_registerName("UTF8String")) orelse return false;
    return std.mem.endsWith(u8, std.mem.span(utf8), ".app");
}

fn mainAppService() ?*anyopaque {
    const cls = objc_getClass("SMAppService") orelse return null;
    return sendId(cls, sel_registerName("mainAppService"));
}

fn autostartGet() bool {
    const svc = mainAppService() orelse return false;
    return sendI64Ret(svc, sel_registerName("status")) == 1; // SMAppServiceStatusEnabled
}

fn autostartSet(enable: bool) bool {
    const svc = mainAppService() orelse return false;
    if (enable) {
        return sendErrRet(svc, sel_registerName("registerAndReturnError:"), null) == 1;
    }
    return sendErrRet(svc, sel_registerName("unregisterAndReturnError:"), null) == 1;
}

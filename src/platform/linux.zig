const std = @import("std");
const types = @import("types.zig");

const app_name = "ZigAway";
const tooltip_enabled = "Enabled";
const tooltip_disabled = "Disabled";
const menu_toggle_label = "Toggle";
const menu_quit_label = "Quit";

pub const InitOptions = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
};

pub const Display = opaque {};

const Impl = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    mouse_display: ?*Display,
    hotkey_display: ?*Display,
    indicator: ?*anyopaque,
};

var shared_impl: ?*Impl = null;

const icon_off_png = @embedFile("iconoff-white.png");
const icon_on_png = @embedFile("iconon-white.png");

const icon_off_path = "/tmp/zigaway-icon-off.png";
const icon_on_path = "/tmp/zigaway-icon-on.png";

const key_press_event: c_int = 2;
const key_press_mask: c_long = 1;

const shift_mask: c_uint = 1;
const lock_mask: c_uint = 2;
const mod1_mask: c_uint = 8;
const mod2_mask: c_uint = 16;
const base_mods: c_uint = shift_mask | mod1_mask;

const grab_mode_async: c_int = 1;
const xk_j: c_ulong = 0x6A;

const indicator_category_application_status: c_uint = 1;
const indicator_status_active: c_uint = 1;
const g_priority_default_idle: c_int = 200;

const XEvent = extern union {
    type_: c_int,
    pad: [236]u8,
};

extern fn XOpenDisplay(display_name: ?[*:0]const u8) ?*Display;
extern fn XCloseDisplay(display: *Display) c_int;
extern fn XFlush(display: *Display) c_int;
extern fn XDefaultRootWindow(display: *Display) c_ulong;
extern fn XQueryPointer(
    display: *Display,
    w: c_ulong,
    root_return: *c_ulong,
    child_return: *c_ulong,
    root_x_return: *c_int,
    root_y_return: *c_int,
    win_x_return: *c_int,
    win_y_return: *c_int,
    mask_return: *c_uint,
) c_int;
extern fn XTestFakeMotionEvent(
    display: *Display,
    screen_number: c_int,
    x: c_int,
    y: c_int,
    delay: c_ulong,
) c_int;
extern fn XKeysymToKeycode(display: *Display, keysym: c_ulong) c_int;
extern fn XGrabKey(
    display: *Display,
    keycode: c_int,
    modifiers: c_uint,
    grab_window: c_ulong,
    owner_events: c_int,
    pointer_mode: c_int,
    keyboard_mode: c_int,
) c_int;
extern fn XSelectInput(display: *Display, w: c_ulong, event_mask: c_long) c_int;
extern fn XNextEvent(display: *Display, event_return: *XEvent) c_int;

extern fn gtk_init(argc: ?*c_int, argv: ?*?*?*u8) void;
extern fn gtk_main() void;
extern fn gtk_main_quit() void;
extern fn gtk_menu_new() ?*anyopaque;
extern fn gtk_menu_item_new_with_label(label: [*:0]const u8) ?*anyopaque;
extern fn gtk_menu_shell_append(menu_shell: *anyopaque, child: *anyopaque) void;
extern fn gtk_widget_show(widget: *anyopaque) void;

extern fn app_indicator_new(id: [*:0]const u8, icon_name: [*:0]const u8, category: c_uint) ?*anyopaque;
extern fn app_indicator_set_status(self_: *anyopaque, status: c_uint) void;
extern fn app_indicator_set_icon_full(self_: *anyopaque, icon_name: [*:0]const u8, icon_title: [*:0]const u8) void;
extern fn app_indicator_set_title(self_: *anyopaque, title: [*:0]const u8) void;
extern fn app_indicator_set_menu(self_: *anyopaque, menu: ?*anyopaque) void;

extern fn g_idle_add_full(
    priority: c_int,
    function: *const fn (?*anyopaque) callconv(.c) c_int,
    data: ?*anyopaque,
    notify: ?*const fn (?*anyopaque) callconv(.c) void,
) c_uint;
extern fn g_malloc(n_bytes: usize) ?*anyopaque;
extern fn g_free(mem: ?*anyopaque) void;
extern fn g_signal_connect_data(
    instance: *anyopaque,
    detailed_signal: [*:0]const u8,
    c_handler: *const anyopaque,
    data: ?*anyopaque,
    destroy_data: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    connect_flags: c_uint,
) c_ulong;

pub const Platform = struct {
    gpa: std.mem.Allocator,
    mover: types.MouseMover,
    tray: types.TrayController,

    pub fn init(opts: InitOptions) !Platform {
        var threaded_io: std.Io.Threaded = undefined;
        threaded_io = std.Io.Threaded.init(opts.gpa, .{});
        const io = threaded_io.io();
        try writeEmbeddedIcons(io);
        threaded_io.deinit();

        const impl = try opts.gpa.create(Impl);
        errdefer opts.gpa.destroy(impl);
        impl.* = .{
            .gpa = opts.gpa,
            .on_toggle = opts.on_toggle,
            .on_quit = opts.on_quit,
            .mouse_display = null,
            .hotkey_display = null,
            .indicator = null,
        };

        impl.mouse_display = XOpenDisplay(null) orelse return error.X11OpenDisplayFailed;
        errdefer _ = XCloseDisplay(impl.mouse_display.?);
        impl.hotkey_display = XOpenDisplay(null) orelse return error.X11OpenDisplayFailed;
        errdefer _ = XCloseDisplay(impl.hotkey_display.?);

        gtk_init(null, null);

        const ind = app_indicator_new(app_name, icon_off_path, indicator_category_application_status) orelse return error.AppIndicatorInitFailed;
        impl.indicator = ind;
        shared_impl = impl;
        app_indicator_set_status(ind, indicator_status_active);
        app_indicator_set_icon_full(ind, icon_off_path, tooltip_disabled);
        app_indicator_set_title(ind, app_name);

        const menu = gtk_menu_new() orelse return error.GtkMenuFailed;
        const toggle_item = gtk_menu_item_new_with_label(menu_toggle_label) orelse return error.GtkMenuFailed;
        const quit_item = gtk_menu_item_new_with_label(menu_quit_label) orelse return error.GtkMenuFailed;
        _ = g_signal_connect_data(toggle_item, "activate", @ptrCast(&toggleActivated), impl, null, 0);
        _ = g_signal_connect_data(quit_item, "activate", @ptrCast(&quitActivated), impl, null, 0);
        gtk_menu_shell_append(menu, toggle_item);
        gtk_menu_shell_append(menu, quit_item);
        gtk_widget_show(toggle_item);
        gtk_widget_show(quit_item);
        app_indicator_set_menu(ind, menu);

        const hotkey_thread = std.Thread.spawn(.{}, hotkeyLoop, .{impl}) catch return error.X11HotkeyThreadSpawnFailed;
        hotkey_thread.detach();

        return .{
            .gpa = opts.gpa,
            .mover = .{ .ctx = impl, .moveByFn = moveByTrampoline },
            .tray = .{ .ctx = impl, .setEnabledFn = setEnabledTrampoline },
        };
    }

    pub fn deinit(self: *Platform) void {
        const impl: *Impl = @ptrCast(@alignCast(self.mover.ctx));
        if (impl.mouse_display) |d| _ = XCloseDisplay(d);
        impl.mouse_display = null;
        if (shared_impl == impl) shared_impl = null;
        self.gpa.destroy(impl);
        self.mover = undefined;
        self.tray = undefined;
    }

    pub fn run(self: *Platform) void {
        _ = self;
        gtk_main();
    }
};

fn writeEmbeddedIcons(io: std.Io) !void {
    var tmp = try std.Io.Dir.openDirAbsolute(io, "/tmp", .{});
    defer tmp.close(io);
    try tmp.writeFile(io, .{ .sub_path = "zigaway-icon-off.png", .data = icon_off_png });
    try tmp.writeFile(io, .{ .sub_path = "zigaway-icon-on.png", .data = icon_on_png });
}

fn moveByTrampoline(ctx: *anyopaque, delta: types.Point) void {
    const impl: *Impl = @ptrCast(@alignCast(ctx));
    const d = impl.mouse_display orelse return;
    var root_return: c_ulong = undefined;
    var child_return: c_ulong = undefined;
    var root_x: c_int = undefined;
    var root_y: c_int = undefined;
    var win_x: c_int = undefined;
    var win_y: c_int = undefined;
    var mask: c_uint = undefined;
    if (XQueryPointer(d, XDefaultRootWindow(d), &root_return, &child_return, &root_x, &root_y, &win_x, &win_y, &mask) == 0) return;
    const target_x = clampCoord(@as(i64, root_x) + delta.x);
    const target_y = clampCoord(@as(i64, root_y) + delta.y);
    _ = XTestFakeMotionEvent(d, -1, target_x, target_y, 0);
    _ = XFlush(d);
}

fn clampCoord(v: i64) c_int {
    return @intCast(std.math.clamp(v, @as(i64, std.math.minInt(c_int)), @as(i64, std.math.maxInt(c_int))));
}

fn setEnabledTrampoline(ctx: *anyopaque, enabled: bool) void {
    _ = ctx;
    const slot_raw = g_malloc(1) orelse return;
    const slot: *[1]u8 = @ptrCast(slot_raw);
    slot[0] = @intFromBool(enabled);
    _ = g_idle_add_full(g_priority_default_idle, applyEnabledIdle, slot_raw, g_free);
}

fn applyEnabledIdle(data: ?*anyopaque) callconv(.c) c_int {
    const byte: *const u8 = @ptrCast(data orelse return 0);
    const enabled = byte.* != 0;
    const impl = shared_impl orelse return 0;
    const ind = impl.indicator orelse return 0;
    if (enabled) {
        app_indicator_set_icon_full(ind, icon_on_path, tooltip_enabled);
        app_indicator_set_title(ind, tooltip_enabled);
    } else {
        app_indicator_set_icon_full(ind, icon_off_path, tooltip_disabled);
        app_indicator_set_title(ind, tooltip_disabled);
    }
    return 0;
}

fn toggleActivated(widget: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = widget;
    const impl: *Impl = @ptrCast(@alignCast(data orelse return));
    impl.on_toggle.fire();
}

fn quitActivated(widget: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = widget;
    const impl: *Impl = @ptrCast(@alignCast(data orelse return));
    impl.on_quit();
    gtk_main_quit();
}

fn hotkeyLoop(impl: *Impl) void {
    const d = impl.hotkey_display orelse return;
    const root = XDefaultRootWindow(d);
    const keycode = XKeysymToKeycode(d, xk_j);
    if (keycode == 0) return;
    _ = XSelectInput(d, root, key_press_mask);
    for ([_]c_uint{
        base_mods,
        base_mods | lock_mask,
        base_mods | mod2_mask,
        base_mods | lock_mask | mod2_mask,
    }) |mods| {
        _ = XGrabKey(d, keycode, mods, root, 0, grab_mode_async, grab_mode_async);
    }
    _ = XFlush(d);
    var ev: XEvent = undefined;
    while (true) {
        _ = XNextEvent(d, &ev);
        if (ev.type_ == key_press_event) impl.on_toggle.fire();
    }
}

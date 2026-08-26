const std = @import("std");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const updater = @import("../core/updater.zig");
const linux_settings = @import("linux_settings.zig");

const app_name = "ZigAway";
const tooltip_enabled = "Enabled";
const tooltip_disabled = "Disabled";
const menu_toggle_label = "Toggle";
const menu_quit_label = "Quit";
const menu_check_updates_label = config.menu_check_updates_label;
const menu_settings_label = config.menu_settings_label;

pub const InitOptions = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    on_settings: *const fn () void,
    on_check_updates: *const fn () void,
    on_open_releases: *const fn () void,
    settings_host: types.SettingsHost,
};

pub const Display = opaque {};

const Impl = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    on_settings: *const fn () void,
    on_check_updates: *const fn () void,
    on_open_releases: *const fn () void,
    settings_host: types.SettingsHost,
    mouse_display: ?*Display,
    hotkey_display: ?*Display,
    indicator: ?*anyopaque,
    /// Update-notice row; hidden until a newer release is detected.
    notice_item: ?*anyopaque,
    /// Signals the hotkey thread to exit; joined in `deinit` so the display
    /// and this struct are never freed while the thread still uses them.
    hotkey_running: std.atomic.Value(bool),
    hotkey_thread: ?std.Thread,
    icon_on_buf: [160]u8 = undefined,
    icon_off_buf: [160]u8 = undefined,
    icon_on_path: [:0]const u8 = "",
    icon_off_path: [:0]const u8 = "",
};

/// Notice text staged by `noticeSetImpl` (update thread) and applied on the
/// GTK main loop thread via g_idle_add.
var g_notice_buf: [96]u8 = undefined;
var g_notice_len: usize = 0;

var shared_impl: ?*Impl = null;

const icon_off_png = @embedFile("iconoff-white.png");
const icon_on_png = @embedFile("iconon-white.png");

const key_press_event: c_int = 2;
const key_press_mask: c_long = 1;

const shift_mask: c_uint = 1;
const lock_mask: c_uint = 2;
const mod1_mask: c_uint = 8;
const mod2_mask: c_uint = 16;
const base_mods: c_uint = shift_mask | mod1_mask;

const grab_mode_async: c_int = 1;
const xk_j: c_ulong = 0x6A;

/// Wake up the hotkey loop at this cadence to re-check the running flag.
const hotkey_poll_ms: i32 = 200;

const indicator_category_application_status: c_uint = 1;
const indicator_status_active: c_uint = 1;
const g_priority_default_idle: c_int = 200;

const XKeyEvent = extern struct {
    type_: c_int,
    serial: c_ulong,
    send_event: c_int,
    display: ?*Display,
    window: c_ulong,
    root: c_ulong,
    subwindow: c_ulong,
    time: c_ulong,
    x: c_int,
    y: c_int,
    x_root: c_int,
    y_root: c_int,
    state: c_uint,
    keycode: c_uint,
    same_screen: c_int,
};

/// Big enough to hold any Xlib event; members overlay the raw bytes.
const XEvent = extern union {
    type_: c_int,
    xkey: XKeyEvent,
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
extern fn XKeysymToKeycode(display: *Display, keysym: c_ulong) c_uint;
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
extern fn XConnectionNumber(display: *Display) c_int;

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]u8;

extern fn gtk_init(argc: ?*c_int, argv: ?*?*?*u8) void;
extern fn gtk_main() void;
extern fn gtk_main_quit() void;
extern fn gtk_menu_new() ?*anyopaque;
extern fn gtk_menu_item_new_with_label(label: [*:0]const u8) ?*anyopaque;
extern fn gtk_menu_item_set_label(menu_item: *anyopaque, label: [*:0]const u8) void;
extern fn gtk_separator_menu_item_new() ?*anyopaque;
extern fn gtk_menu_shell_append(menu_shell: *anyopaque, child: *anyopaque) void;
extern fn gtk_widget_show(widget: *anyopaque) void;
extern fn gtk_widget_hide(widget: *anyopaque) void;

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
    notice: types.MenuNotice,

    pub fn init(opts: InitOptions) !Platform {
        const impl = try opts.gpa.create(Impl);
        errdefer opts.gpa.destroy(impl);
        impl.* = .{
            .gpa = opts.gpa,
            .on_toggle = opts.on_toggle,
            .on_quit = opts.on_quit,
            .on_settings = opts.on_settings,
            .on_check_updates = opts.on_check_updates,
            .on_open_releases = opts.on_open_releases,
            .settings_host = opts.settings_host,
            .mouse_display = null,
            .hotkey_display = null,
            .indicator = null,
            .notice_item = null,
            .hotkey_running = std.atomic.Value(bool).init(true),
            .hotkey_thread = null,
        };

        impl.mouse_display = XOpenDisplay(null) orelse return error.X11OpenDisplayFailed;
        errdefer _ = XCloseDisplay(impl.mouse_display.?);
        impl.hotkey_display = XOpenDisplay(null) orelse return error.X11OpenDisplayFailed;
        errdefer _ = XCloseDisplay(impl.hotkey_display.?);

        try setupIconFiles(opts.gpa, impl);

        gtk_init(null, null);

        // app_indicator takes icon paths (not pixbufs), so the embedded PNGs
        // were materialized to files above.
        const ind = app_indicator_new(app_name, impl.icon_off_path.ptr, indicator_category_application_status) orelse return error.AppIndicatorInitFailed;
        impl.indicator = ind;
        shared_impl = impl;
        app_indicator_set_status(ind, indicator_status_active);
        app_indicator_set_icon_full(ind, impl.icon_off_path.ptr, tooltip_disabled);
        app_indicator_set_title(ind, app_name);

        const menu = gtk_menu_new() orelse return error.GtkMenuFailed;
        const notice_item = gtk_menu_item_new_with_label("New version") orelse return error.GtkMenuFailed;
        _ = g_signal_connect_data(notice_item, "activate", @ptrCast(&noticeActivated), impl, null, 0);
        gtk_menu_shell_append(menu, notice_item);
        gtk_widget_hide(notice_item);
        impl.notice_item = notice_item;
        appendSeparator(menu);
        const toggle_item = gtk_menu_item_new_with_label(menu_toggle_label) orelse return error.GtkMenuFailed;
        const quit_item = gtk_menu_item_new_with_label(menu_quit_label) orelse return error.GtkMenuFailed;
        _ = g_signal_connect_data(toggle_item, "activate", @ptrCast(&toggleActivated), impl, null, 0);
        _ = g_signal_connect_data(quit_item, "activate", @ptrCast(&quitActivated), impl, null, 0);
        gtk_menu_shell_append(menu, toggle_item);
        gtk_widget_show(toggle_item);
        appendSeparator(menu);
        const check_item = gtk_menu_item_new_with_label(menu_check_updates_label) orelse return error.GtkMenuFailed;
        _ = g_signal_connect_data(check_item, "activate", @ptrCast(&checkUpdatesActivated), impl, null, 0);
        gtk_menu_shell_append(menu, check_item);
        gtk_widget_show(check_item);
        const settings_item = gtk_menu_item_new_with_label(menu_settings_label) orelse return error.GtkMenuFailed;
        _ = g_signal_connect_data(settings_item, "activate", @ptrCast(&settingsActivated), impl, null, 0);
        gtk_menu_shell_append(menu, settings_item);
        gtk_widget_show(settings_item);
        appendSeparator(menu);
        gtk_menu_shell_append(menu, quit_item);
        gtk_widget_show(quit_item);
        app_indicator_set_menu(ind, menu);
        impl.hotkey_thread = std.Thread.spawn(.{}, hotkeyLoop, .{impl}) catch return error.X11HotkeyThreadSpawnFailed;

        return .{
            .gpa = opts.gpa,
            .mover = .{ .ctx = impl, .getPosFn = getPosTrampoline, .moveToFn = moveToTrampoline },
            .tray = .{ .ctx = impl, .setEnabledFn = setEnabledTrampoline },
            .notice = .{ .ctx = impl, .setNoticeFn = noticeSetImpl },
        };
    }

    pub fn deinit(self: *Platform) void {
        const impl: *Impl = @ptrCast(@alignCast(self.mover.ctx));
        impl.hotkey_running.store(false, .seq_cst);
        if (impl.hotkey_thread) |t| t.join();
        if (impl.mouse_display) |d| _ = XCloseDisplay(d);
        impl.mouse_display = null;
        if (impl.hotkey_display) |d| _ = XCloseDisplay(d);
        impl.hotkey_display = null;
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

/// Writes the embedded tray icons to per-process files and records their
/// paths in `impl`. Prefers XDG_RUNTIME_DIR (tmpfs, per-user) and falls back
/// to /tmp; the PID in the name avoids collisions between users/instances
/// and symlink-squatting on predictable paths.
fn setupIconFiles(gpa: std.mem.Allocator, impl: *Impl) !void {
    const pid = std.os.linux.getpid();
    var on_name_buf: [48]u8 = undefined;
    var off_name_buf: [48]u8 = undefined;
    const on_name = std.fmt.bufPrint(&on_name_buf, "zigaway-{d}-on.png", .{pid}) catch unreachable;
    const off_name = std.fmt.bufPrint(&off_name_buf, "zigaway-{d}-off.png", .{pid}) catch unreachable;

    var dir: []const u8 = "/tmp";
    if (getenv("XDG_RUNTIME_DIR")) |xdg| {
        const xdg_slice: [:0]const u8 = std.mem.span(xdg);
        if (writeIconFiles(gpa, xdg_slice, on_name, off_name)) {
            dir = xdg_slice;
        } else |_| {
            try writeIconFiles(gpa, "/tmp", on_name, off_name);
        }
    } else {
        try writeIconFiles(gpa, "/tmp", on_name, off_name);
    }

    impl.icon_on_path = std.fmt.bufPrintZ(&impl.icon_on_buf, "{s}/{s}", .{ dir, on_name }) catch return error.IconPathTooLong;
    impl.icon_off_path = std.fmt.bufPrintZ(&impl.icon_off_buf, "{s}/{s}", .{ dir, off_name }) catch return error.IconPathTooLong;
}

fn writeIconFiles(gpa: std.mem.Allocator, dir_path: []const u8, on_name: []const u8, off_name: []const u8) !void {
    var threaded_io: std.Io.Threaded = undefined;
    threaded_io = std.Io.Threaded.init(gpa, .{});
    defer threaded_io.deinit();
    const io = threaded_io.io();
    var dir = try std.Io.Dir.openDirAbsolute(io, dir_path, .{});
    defer dir.close(io);
    try dir.writeFile(io, .{ .sub_path = on_name, .data = icon_on_png });
    try dir.writeFile(io, .{ .sub_path = off_name, .data = icon_off_png });
}

fn getPosTrampoline(ctx: *anyopaque) types.Point {
    const impl: *Impl = @ptrCast(@alignCast(ctx));
    const d = impl.mouse_display orelse return .{ .x = 0, .y = 0 };
    var root_return: c_ulong = undefined;
    var child_return: c_ulong = undefined;
    var root_x: c_int = undefined;
    var root_y: c_int = undefined;
    var win_x: c_int = undefined;
    var win_y: c_int = undefined;
    var mask: c_uint = undefined;
    if (XQueryPointer(d, XDefaultRootWindow(d), &root_return, &child_return, &root_x, &root_y, &win_x, &win_y, &mask) == 0) {
        return .{ .x = 0, .y = 0 };
    }
    return .{ .x = root_x, .y = root_y };
}

fn moveToTrampoline(ctx: *anyopaque, target: types.Point) void {
    const impl: *Impl = @ptrCast(@alignCast(ctx));
    const d = impl.mouse_display orelse return;
    _ = XTestFakeMotionEvent(d, -1, target.x, target.y, 0);
    _ = XFlush(d);
}

fn setEnabledTrampoline(ctx: *anyopaque, enabled: bool) void {
    _ = ctx;
    const slot_raw = g_malloc(1) orelse return;
    const slot: *[1]u8 = @ptrCast(slot_raw);
    slot[0] = @intFromBool(enabled);
    _ = g_idle_add_full(g_priority_default_idle, applyEnabledIdle, slot_raw, g_free);
}

/// Stages the notice text (any thread) and applies it on the GTK loop.
fn noticeSetImpl(ctx: *anyopaque, text: ?[]const u8) void {
    _ = ctx;
    if (text) |t| {
        const n = @min(t.len, g_notice_buf.len - 1);
        @memcpy(g_notice_buf[0..n], t[0..n]);
        g_notice_buf[n] = 0;
        g_notice_len = n;
    } else {
        g_notice_len = 0;
    }
    const slot_raw = g_malloc(1) orelse return;
    const slot: *[1]u8 = @ptrCast(slot_raw);
    slot[0] = 0;
    _ = g_idle_add_full(g_priority_default_idle, applyNoticeIdle, slot_raw, g_free);
}

fn applyNoticeIdle(data: ?*anyopaque) callconv(.c) c_int {
    _ = data;
    const impl = shared_impl orelse return 0;
    const item = impl.notice_item orelse return 0;
    if (g_notice_len == 0) {
        gtk_widget_hide(item);
    } else {
        gtk_menu_item_set_label(item, @ptrCast(&g_notice_buf));
        gtk_widget_show(item);
    }
    return 0;
}

/// Shows the settings window on the GTK main loop thread.
pub fn showSettings() void {
    _ = g_idle_add_full(g_priority_default_idle, showSettingsIdle, null, null);
}

fn showSettingsIdle(data: ?*anyopaque) callconv(.c) c_int {
    _ = data;
    const impl = shared_impl orelse return 0;
    linux_settings.show(&impl.settings_host);
    return 0;
}

/// Status line in the settings window. Safe from any thread.
pub fn setUpdateStatus(text: ?[]const u8) void {
    linux_settings.setStatus(text);
}

/// Opens the releases page with xdg-open.
pub fn openReleasesPage(io: std.Io) void {
    var url_buf: [256]u8 = undefined;
    const url = std.fmt.bufPrintZ(&url_buf, "{s}", .{updater.releases_page_url}) catch return;
    var child = std.process.spawn(io, .{
        .argv = &.{ "xdg-open", url },
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return;
    _ = child.wait(io) catch {};
}

fn applyEnabledIdle(data: ?*anyopaque) callconv(.c) c_int {
    const byte: *const u8 = @ptrCast(data orelse return 0);
    const enabled = byte.* != 0;
    const impl = shared_impl orelse return 0;
    const ind = impl.indicator orelse return 0;
    if (enabled) {
        app_indicator_set_icon_full(ind, impl.icon_on_path.ptr, tooltip_enabled);
        app_indicator_set_title(ind, tooltip_enabled);
    } else {
        app_indicator_set_icon_full(ind, impl.icon_off_path.ptr, tooltip_disabled);
        app_indicator_set_title(ind, tooltip_disabled);
    }
    return 0;
}

fn appendSeparator(menu: *anyopaque) void {
    if (gtk_separator_menu_item_new()) |sep| {
        gtk_menu_shell_append(menu, sep);
        gtk_widget_show(sep);
    }
}

fn noticeActivated(widget: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = widget;
    const impl: *Impl = @ptrCast(@alignCast(data orelse return));
    impl.on_open_releases();
}

fn checkUpdatesActivated(widget: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = widget;
    const impl: *Impl = @ptrCast(@alignCast(data orelse return));
    impl.on_check_updates();
}

fn settingsActivated(widget: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = widget;
    const impl: *Impl = @ptrCast(@alignCast(data orelse return));
    impl.on_settings();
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

/// Blocks on the hotkey X connection but wakes up periodically via poll() so
/// it can exit promptly when `hotkey_running` clears — no detached thread
/// outliving the display, no use-after-free at shutdown.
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
        _ = XGrabKey(d, @intCast(keycode), mods, root, 0, grab_mode_async, grab_mode_async);
    }
    _ = XFlush(d);

    const fd = XConnectionNumber(d);
    while (impl.hotkey_running.load(.seq_cst)) {
        var fds = [1]std.posix.pollfd{.{ .fd = fd, .events = std.posix.POLL.IN, .revents = 0 }};
        const ready = std.posix.poll(&fds, hotkey_poll_ms) catch break;
        if (ready == 0) continue;
        var ev: XEvent = undefined;
        _ = XNextEvent(d, &ev);
        // Only the grabbed combo toggles; ignore any other stray key events.
        if (ev.xkey.type_ == key_press_event and ev.xkey.keycode == keycode) {
            impl.on_toggle.fire();
        }
    }
}

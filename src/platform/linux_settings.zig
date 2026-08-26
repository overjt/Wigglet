//! GTK3 settings window: sliders, checkboxes, combo box, and a Check Now
//! button, dark-styled via a CSS provider.
//!
//! Control changes funnel through `applyFromControls` into the
//! `types.SettingsHost` (live apply + persist), mirroring macos_settings.zig.

const std = @import("std");
const builtin = @import("builtin");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const settings_mod = @import("../core/settings.zig");

const gtk_window_toplevel: c_int = 0;
const gtk_orientation_horizontal: c_int = 0;
const gtk_orientation_vertical: c_int = 1;
const gtk_pos_right: c_int = 1;

const check_interval_choices = [_]u32{ 6, 12, 24, 48 };

var g_window: ?*anyopaque = null;
var g_host: ?*types.SettingsHost = null;

var g_interval_scale: ?*anyopaque = null;
var g_interval_value: ?*anyopaque = null;
var g_amplitude_scale: ?*anyopaque = null;
var g_amplitude_value: ?*anyopaque = null;
var g_check_updates_btn: ?*anyopaque = null;
var g_interval_combo: ?*anyopaque = null;
var g_autostart_btn: ?*anyopaque = null;
var g_start_enabled_btn: ?*anyopaque = null;
var g_status_label: ?*anyopaque = null;

/// Scratch for the update-thread → GTK-loop status text handoff.
var g_status_buf: [96]u8 = undefined;
var g_status_len = std.atomic.Value(usize).init(0);

extern fn gtk_window_new(window_type: c_int) ?*anyopaque;
extern fn gtk_window_set_title(window: *anyopaque, title: [*:0]const u8) void;
extern fn gtk_window_set_default_size(window: *anyopaque, width: c_int, height: c_int) void;
extern fn gtk_window_present(window: *anyopaque) void;
extern fn gtk_box_new(orientation: c_int, spacing: c_int) ?*anyopaque;
extern fn gtk_grid_new() ?*anyopaque;
extern fn gtk_container_add(container: *anyopaque, widget: *anyopaque) void;
extern fn gtk_label_new(text: [*:0]const u8) ?*anyopaque;
extern fn gtk_label_set_text(label: *anyopaque, text: [*:0]const u8) void;
extern fn gtk_label_set_markup(label: *anyopaque, markup: [*:0]const u8) void;
extern fn gtk_widget_show(widget: *anyopaque) void;
extern fn gtk_widget_show_all(widget: *anyopaque) void;
extern fn gtk_widget_set_margin_start(widget: *anyopaque, margin: c_int) void;
extern fn gtk_widget_set_margin_end(widget: *anyopaque, margin: c_int) void;
extern fn gtk_widget_set_margin_top(widget: *anyopaque, margin: c_int) void;
extern fn gtk_widget_set_margin_bottom(widget: *anyopaque, margin: c_int) void;
extern fn gtk_scale_new_with_range(orientation: c_int, min: f64, max: f64, step: f64) ?*anyopaque;
extern fn gtk_scale_set_value_pos(scale: *anyopaque, pos: c_int) void;
extern fn gtk_range_set_value(range: *anyopaque, value: f64) void;
extern fn gtk_range_get_value(range: *anyopaque) f64;
extern fn gtk_check_button_new_with_label(label: [*:0]const u8) ?*anyopaque;
extern fn gtk_toggle_button_get_active(toggle_button: *anyopaque) c_int;
extern fn gtk_toggle_button_set_active(toggle_button: *anyopaque, is_active: c_int) void;
extern fn gtk_combo_box_text_new() ?*anyopaque;
extern fn gtk_combo_box_text_append_text(combo: *anyopaque, text: [*:0]const u8) void;
extern fn gtk_combo_box_get_active(combo: *anyopaque) c_int;
extern fn gtk_combo_box_set_active(combo: *anyopaque, index: c_int) void;
extern fn gtk_button_new_with_label(label: [*:0]const u8) ?*anyopaque;
extern fn gtk_separator_new(orientation: c_int) ?*anyopaque;

extern fn g_signal_connect_data(
    instance: *anyopaque,
    detailed_signal: [*:0]const u8,
    c_handler: *const anyopaque,
    data: ?*anyopaque,
    destroy_data: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    connect_flags: c_uint,
) c_ulong;
extern fn g_idle_add_full(
    priority: c_int,
    function: *const fn (?*anyopaque) callconv(.c) c_int,
    data: ?*anyopaque,
    notify: ?*const fn (?*anyopaque) callconv(.c) void,
) c_uint;

extern fn gtk_css_provider_new() ?*anyopaque;
extern fn gtk_css_provider_load_from_data(provider: *anyopaque, data: [*]const u8, length: isize) c_int;
extern fn gtk_style_context_add_provider_for_screen(screen: ?*anyopaque, provider: *anyopaque, priority: c_uint) void;
extern fn gdk_screen_get_default() ?*anyopaque;

const g_priority_default_idle: c_int = 200;
const gtk_style_provider_priority_application: c_uint = 600;

const dark_css =
    \\window { background-color: #1E1E1E; }
    \\label { color: #E6E6E6; }
    \\checkbutton { color: #E6E6E6; }
    \\combobox { color: #E6E6E6; }
    \\button { color: #E6E6E6; }
    \\scale { color: #E6E6E6; }
    \\separator { color: #3C3C3C; }
;

/// Shows (creating once) the settings window on the GTK main loop thread.
pub fn show(host: *types.SettingsHost) void {
    g_host = host;
    if (g_window == null) {
        g_window = buildWindow();
    }
    const window = g_window orelse return;
    syncFromSettings();
    gtk_widget_show_all(window);
    gtk_window_present(window);
}

/// Status line under Check Now; callable from any thread.
pub fn setStatus(text: ?[]const u8) void {
    if (text) |t| {
        const n = @min(t.len, g_status_buf.len - 1);
        @memcpy(g_status_buf[0..n], t[0..n]);
        g_status_buf[n] = 0;
        g_status_len.store(n, .seq_cst);
    } else {
        g_status_len.store(0, .seq_cst);
    }
    _ = g_idle_add_full(g_priority_default_idle, applyStatusIdle, null, null);
}

fn applyStatusIdle(data: ?*anyopaque) callconv(.c) c_int {
    _ = data;
    const l = g_status_label orelse return 0;
    const len = g_status_len.load(.seq_cst);
    if (len == 0) {
        gtk_label_set_text(l, "");
    } else {
        gtk_label_set_text(l, @ptrCast(&g_status_buf));
    }
    return 0;
}

fn buildWindow() ?*anyopaque {
    applyDarkStyle();

    const window = gtk_window_new(gtk_window_toplevel) orelse return null;
    gtk_window_set_title(window, config.settings_window_title);
    gtk_window_set_default_size(window, 440, 470);

    const root = gtk_box_new(gtk_orientation_vertical, 12) orelse return null;
    gtk_container_add(window, root);
    gtk_widget_set_margin_start(root, 20);
    gtk_widget_set_margin_end(root, 20);
    gtk_widget_set_margin_top(root, 16);
    gtk_widget_set_margin_bottom(root, 16);

    // --- Jiggler ----------------------------------------------------------
    addSectionTitle(root, config.settings_group_jiggler);

    const interval_row = gtk_box_new(gtk_orientation_horizontal, 8) orelse return null;
    if (gtk_label_new(config.settings_interval_label)) |l| gtk_container_add(interval_row, l);
    g_interval_value = gtk_label_new("");
    if (g_interval_value) |v| gtk_container_add(interval_row, v);
    gtk_container_add(root, interval_row);

    g_interval_scale = gtk_scale_new_with_range(gtk_orientation_horizontal, @floatFromInt(settings_mod.min_interval_ms), @floatFromInt(settings_mod.max_interval_ms), 10);
    if (g_interval_scale) |s| {
        gtk_scale_set_value_pos(s, gtk_pos_right);
        _ = g_signal_connect_data(s, "value-changed", @ptrCast(&valueChanged), null, null, 0);
        gtk_container_add(root, s);
    }

    const amp_row = gtk_box_new(gtk_orientation_horizontal, 8) orelse return null;
    if (gtk_label_new(config.settings_amplitude_label)) |l| gtk_container_add(amp_row, l);
    g_amplitude_value = gtk_label_new("");
    if (g_amplitude_value) |v| gtk_container_add(amp_row, v);
    gtk_container_add(root, amp_row);

    g_amplitude_scale = gtk_scale_new_with_range(gtk_orientation_horizontal, @floatFromInt(settings_mod.min_amplitude_px), @floatFromInt(settings_mod.max_amplitude_px), 1);
    if (g_amplitude_scale) |s| {
        gtk_scale_set_value_pos(s, gtk_pos_right);
        _ = g_signal_connect_data(s, "value-changed", @ptrCast(&valueChanged), null, null, 0);
        gtk_container_add(root, s);
    }

    if (gtk_separator_new(gtk_orientation_horizontal)) |sep| gtk_container_add(root, sep);

    // --- Updates ----------------------------------------------------------
    addSectionTitle(root, config.settings_group_updates);

    g_check_updates_btn = gtk_check_button_new_with_label(config.settings_check_updates_label);
    if (g_check_updates_btn) |b| {
        _ = g_signal_connect_data(b, "toggled", @ptrCast(&toggled), null, null, 0);
        gtk_container_add(root, b);
    }

    const freq_row = gtk_box_new(gtk_orientation_horizontal, 8) orelse return null;
    if (gtk_label_new(config.settings_check_interval_label)) |l| gtk_container_add(freq_row, l);
    g_interval_combo = gtk_combo_box_text_new();
    if (g_interval_combo) |c| {
        var buf: [32]u8 = undefined;
        for (check_interval_choices) |hours| {
            const text = std.fmt.bufPrintZ(&buf, "{d} h", .{hours}) catch continue;
            gtk_combo_box_text_append_text(c, text.ptr);
        }
        _ = g_signal_connect_data(c, "changed", @ptrCast(&comboChanged), null, null, 0);
        gtk_container_add(freq_row, c);
    }
    gtk_container_add(root, freq_row);

    const check_row = gtk_box_new(gtk_orientation_horizontal, 8) orelse return null;
    if (gtk_button_new_with_label(config.settings_check_now_label)) |b| {
        _ = g_signal_connect_data(b, "clicked", @ptrCast(&checkNowClicked), null, null, 0);
        gtk_container_add(check_row, b);
    }
    g_status_label = gtk_label_new("");
    if (g_status_label) |l| gtk_container_add(check_row, l);
    gtk_container_add(root, check_row);

    if (gtk_separator_new(gtk_orientation_horizontal)) |sep| gtk_container_add(root, sep);

    // --- General ----------------------------------------------------------
    addSectionTitle(root, config.settings_group_general);

    g_autostart_btn = gtk_check_button_new_with_label(config.settings_autostart_label);
    if (g_autostart_btn) |b| {
        _ = g_signal_connect_data(b, "toggled", @ptrCast(&toggled), null, null, 0);
        gtk_container_add(root, b);
    }
    g_start_enabled_btn = gtk_check_button_new_with_label(config.settings_start_enabled_label);
    if (g_start_enabled_btn) |b| {
        _ = g_signal_connect_data(b, "toggled", @ptrCast(&toggled), null, null, 0);
        gtk_container_add(root, b);
    }

    return window;
}

fn addSectionTitle(root: *anyopaque, text: []const u8) void {
    var buf: [96]u8 = undefined;
    const markup = std.fmt.bufPrintZ(&buf, "<b>{s}</b>", .{text}) catch return;
    if (gtk_label_new("")) |l| {
        gtk_label_set_markup(l, markup.ptr);
        gtk_widget_set_margin_top(l, 4);
        gtk_container_add(root, l);
    }
}

fn applyDarkStyle() void {
    const provider = gtk_css_provider_new() orelse return;
    _ = gtk_css_provider_load_from_data(provider, dark_css.ptr, dark_css.len);
    gtk_style_context_add_provider_for_screen(gdk_screen_get_default(), provider, gtk_style_provider_priority_application);
}

// ---------------------------------------------------------------------------
// GTK signals
// ---------------------------------------------------------------------------

fn valueChanged(widget: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    updateValueLabels();
    _ = widget;
    applyFromControls();
}

fn toggled(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn comboChanged(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    applyFromControls();
}

fn checkNowClicked(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    const host = g_host orelse return;
    setStatus("Checking for updates...");
    host.onCheckUpdatesFn(host.ctx);
}

// ---------------------------------------------------------------------------
// Value plumbing
// ---------------------------------------------------------------------------

fn rangeValue(scale: ?*anyopaque) f64 {
    const s = scale orelse return 0;
    return gtk_range_get_value(s);
}

fn toggleOn(btn: ?*anyopaque) bool {
    const b = btn orelse return false;
    return gtk_toggle_button_get_active(b) != 0;
}

fn comboChoice(combo: ?*anyopaque) u32 {
    const c = combo orelse return settings_mod.default_check_interval_hours;
    const idx = gtk_combo_box_get_active(c);
    if (idx < 0 or idx >= check_interval_choices.len) return settings_mod.default_check_interval_hours;
    return check_interval_choices[@intCast(idx)];
}

fn choiceIndex(hours: u32) c_int {
    for (check_interval_choices, 0..) |h, i| {
        if (h == hours) return @intCast(i);
    }
    return @intCast(defaultChoiceIndex());
}

fn defaultChoiceIndex() usize {
    for (check_interval_choices, 0..) |hours, i| {
        if (hours == settings_mod.default_check_interval_hours) return i;
    }
    return 0;
}

var g_fmt_a: [32]u8 = undefined;
var g_fmt_b: [32]u8 = undefined;

fn updateValueLabels() void {
    if (g_interval_value) |v| {
        const text = std.fmt.bufPrintZ(&g_fmt_a, "{d} ms", .{@as(u64, @intFromFloat(@round(rangeValue(g_interval_scale))))}) catch return;
        gtk_label_set_text(v, text.ptr);
    }
    if (g_amplitude_value) |v| {
        const text = std.fmt.bufPrintZ(&g_fmt_b, "{d} px", .{@as(i32, @intFromFloat(@round(rangeValue(g_amplitude_scale))))}) catch return;
        gtk_label_set_text(v, text.ptr);
    }
}

/// Pushes the current control values into the host (live apply + persist).
fn applyFromControls() void {
    const host = g_host orelse return;
    var autostart = toggleOn(g_autostart_btn);
    if (autostart != autostartGet()) {
        if (!autostartSet(autostart)) {
            autostart = !autostart;
            if (g_autostart_btn) |b| gtk_toggle_button_set_active(b, @intFromBool(autostart));
        }
    }
    const s = settings_mod.Settings{
        .interval_ms = @intFromFloat(@round(rangeValue(g_interval_scale))),
        .amplitude_px = @intFromFloat(@round(rangeValue(g_amplitude_scale))),
        .check_updates = toggleOn(g_check_updates_btn),
        .check_interval_hours = comboChoice(g_interval_combo),
        .autostart = autostart,
        .start_enabled = toggleOn(g_start_enabled_btn),
    };
    host.onApplyFn(host.ctx, s.clamp());
}

/// Reflects current settings (and OS autostart state) into the controls.
fn syncFromSettings() void {
    const host = g_host orelse return;
    const s = host.getSettingsFn(host.ctx);

    if (g_interval_scale) |c| gtk_range_set_value(c, @floatFromInt(s.interval_ms));
    if (g_amplitude_scale) |c| gtk_range_set_value(c, @floatFromInt(s.amplitude_px));
    if (g_check_updates_btn) |b| gtk_toggle_button_set_active(b, @intFromBool(s.check_updates));
    if (g_interval_combo) |c| gtk_combo_box_set_active(c, choiceIndex(s.check_interval_hours));
    if (g_autostart_btn) |b| gtk_toggle_button_set_active(b, @intFromBool(autostartGet()));
    if (g_start_enabled_btn) |b| gtk_toggle_button_set_active(b, @intFromBool(s.start_enabled));
    updateValueLabels();
}

// ---------------------------------------------------------------------------
// Autostart via ~/.config/autostart/zigaway.desktop
// ---------------------------------------------------------------------------

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]u8;

const desktop_file_name = "zigaway.desktop";

const desktop_entry_fmt =
    \\[Desktop Entry]
    \\Type=Application
    \\Name=ZigAway
    \\Exec={s}
    \\X-GNOME-Autostart-enabled=true
    \\
;

fn autostartDir(buf: []u8) ?[]const u8 {
    if (getenv("XDG_CONFIG_HOME")) |xdg| {
        const x: []const u8 = std.mem.span(xdg);
        if (x.len > 0) return std.fmt.bufPrint(buf, "{s}/autostart", .{x}) catch null;
    }
    const home = getenv("HOME") orelse return null;
    return std.fmt.bufPrint(buf, "{s}/.config/autostart", .{std.mem.span(home)}) catch null;
}

fn desktopFilePath(buf: []u8) ?[]const u8 {
    const dir = autostartDir(buf) orelse return null;
    return std.fmt.bufPrint(buf, "{s}/{s}", .{ dir, desktop_file_name }) catch null;
}

fn autostartGet() bool {
    var path_buf: [512]u8 = undefined;
    const path = desktopFilePath(&path_buf) orelse return false;
    var threaded: std.Io.Threaded = std.Io.Threaded.init(std.heap.page_allocator, .{});
    defer threaded.deinit();
    std.Io.Dir.accessAbsolute(threaded.io(), path, .{}) catch return false;
    return true;
}

fn autostartSet(enable: bool) bool {
    var path_buf: [512]u8 = undefined;
    const path = desktopFilePath(&path_buf) orelse return false;
    var threaded: std.Io.Threaded = std.Io.Threaded.init(std.heap.page_allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    if (!enable) {
        std.Io.Dir.deleteFileAbsolute(io, path) catch |err| switch (err) {
            error.FileNotFound => return true,
            else => return false,
        };
        return true;
    }

    var exe_buf: [512]u8 = undefined;
    const exe_len = std.Io.Dir.readLinkAbsolute(io, "/proc/self/exe", &exe_buf) catch return false;
    const exe = exe_buf[0..exe_len];

    var entry_buf: [1024]u8 = undefined;
    const entry = std.fmt.bufPrint(&entry_buf, desktop_entry_fmt, .{exe}) catch return false;

    var path_z_buf: [512]u8 = undefined;
    const path_z = std.fmt.bufPrintZ(&path_z_buf, "{s}", .{path}) catch return false;
    if (std.fs.path.dirname(path_z)) |parent| {
        var parent_buf: [512]u8 = undefined;
        const parent_z = std.fmt.bufPrintZ(&parent_buf, "{s}", .{parent}) catch return false;
        std.Io.Dir.cwd().createDirPath(io, parent_z) catch return false;
    }
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path_z, .data = entry }) catch return false;
    return true;
}

comptime {
    if (builtin.os.tag != .linux) @compileError("linux_settings.zig is Linux-only");
}

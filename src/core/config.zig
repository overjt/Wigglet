//! Shared application configuration: comptime defaults plus runtime options
//! parsed from the command line.

const std = @import("std");

/// Default scheduler tick interval in milliseconds.
pub const default_tick_interval_ms: u64 = 100;

/// Default cursor jitter amplitude in pixels: each movement lands within
/// [-amplitude, amplitude] of the anchor on both axes.
pub const default_max_delta_px: i32 = 5;

pub const app_name = "ZigAway";
pub const tooltip_enabled = "Enabled";
pub const tooltip_disabled = "Disabled";
pub const menu_toggle_label = "Toggle";
pub const menu_quit_label = "Quit";
pub const menu_check_updates_label = "Check for Updates...";
pub const menu_settings_label = "Settings...";
pub const notice_up_to_date = "Up to date";
pub const notice_check_failed = "Update check failed";
pub const settings_window_title = "ZigAway Settings";
pub const settings_group_jiggler = "Jiggler";
pub const settings_group_updates = "Updates";
pub const settings_group_general = "General";
pub const settings_interval_label = "Tick interval";
pub const settings_amplitude_label = "Jitter amplitude";
pub const settings_check_updates_label = "Check for updates automatically";
pub const settings_check_interval_label = "Check every";
pub const settings_check_now_label = "Check Now";
pub const settings_autostart_label = "Start at login";
pub const settings_start_enabled_label = "Start enabled";
pub const settings_autostart_unavailable = "Start at login (requires an app bundle)";

/// "New version v1.2.3" for the tray notice row.
pub fn newVersionNotice(buf: []u8, release_tag: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "New version {s}", .{release_tag}) catch "New version available";
}

pub const usage_text =
    \\Usage: zigaway [options]
    \\
    \\Options:
    \\  --interval <ms>   Scheduler tick interval (default 100)
    \\  --amplitude <px>  Cursor jitter amplitude in pixels (default 5)
    \\  -v, --version     Show version and exit
    \\  -h, --help        Show this help
    \\
;

pub const Options = struct {
    interval_ms: u64 = default_tick_interval_ms,
    amplitude_px: i32 = default_max_delta_px,
    /// True when the value came from an explicit CLI flag; file-loaded
    /// settings must not clobber explicit flags.
    interval_explicit: bool = false,
    amplitude_explicit: bool = false,
};

pub const ParseError = error{ InvalidArguments, HelpRequested, VersionRequested };

/// Parses `args` (including argv[0], which is skipped). Strings must be
/// zero-terminated so command-line buffers work unchanged.
pub fn parseArgs(args: []const [:0]const u8) ParseError!Options {
    var opts = Options{};
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            return error.HelpRequested;
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--version")) {
            return error.VersionRequested;
        } else if (std.mem.eql(u8, arg, "--interval")) {
            i += 1;
            if (i >= args.len) return error.InvalidArguments;
            opts.interval_ms = std.fmt.parseInt(u64, args[i], 10) catch return error.InvalidArguments;
            if (opts.interval_ms == 0) return error.InvalidArguments;
            opts.interval_explicit = true;
        } else if (std.mem.eql(u8, arg, "--amplitude")) {
            i += 1;
            if (i >= args.len) return error.InvalidArguments;
            opts.amplitude_px = std.fmt.parseInt(i32, args[i], 10) catch return error.InvalidArguments;
            if (opts.amplitude_px < 0) return error.InvalidArguments;
            opts.amplitude_explicit = true;
        } else {
            return error.InvalidArguments;
        }
    }
    return opts;
}

test "config sanity" {
    try std.testing.expect(default_tick_interval_ms > 0);
    try std.testing.expect(default_max_delta_px > 0);
    try std.testing.expectEqualStrings("ZigAway", app_name);
}

test "parseArgs returns defaults without arguments" {
    const opts = try parseArgs(&.{"zigaway"});
    try std.testing.expectEqual(default_tick_interval_ms, opts.interval_ms);
    try std.testing.expectEqual(default_max_delta_px, opts.amplitude_px);
}

test "parseArgs reads interval and amplitude" {
    const opts = try parseArgs(&.{ "zigaway", "--interval", "250", "--amplitude", "9" });
    try std.testing.expectEqual(@as(u64, 250), opts.interval_ms);
    try std.testing.expectEqual(@as(i32, 9), opts.amplitude_px);
}

test "parseArgs rejects invalid input" {
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "zigaway", "--interval", "abc" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "zigaway", "--interval", "0" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "zigaway", "--amplitude", "-3" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "zigaway", "--interval" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "zigaway", "--unknown" }));
}

test "parseArgs supports help" {
    try std.testing.expectError(error.HelpRequested, parseArgs(&.{ "zigaway", "--help" }));
    try std.testing.expectError(error.HelpRequested, parseArgs(&.{ "zigaway", "-h" }));
}

test "parseArgs supports version" {
    try std.testing.expectError(error.VersionRequested, parseArgs(&.{ "zigaway", "--version" }));
    try std.testing.expectError(error.VersionRequested, parseArgs(&.{ "zigaway", "-v" }));
}

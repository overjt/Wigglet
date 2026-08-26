//! Persistent user settings: comptime defaults, runtime overrides from the
//! settings window, and round-tripping through a JSON file in the per-OS
//! config directory.
//!
//! Precedence: defaults <- settings.json <- explicit CLI flags (applied by
//! the caller). A missing or corrupt file silently falls back to defaults so
//! a bad hand-edit can never make the app unlaunchable.

const std = @import("std");
const builtin = @import("builtin");
const config = @import("config.zig");

pub const settings_file_name = "settings.json";

/// Default hours between automatic update checks.
pub const default_check_interval_hours: u32 = 24;

pub const Settings = struct {
    /// Scheduler tick interval in milliseconds.
    interval_ms: u64 = config.default_tick_interval_ms,
    /// Cursor jitter amplitude in pixels.
    amplitude_px: i32 = config.default_max_delta_px,
    /// When false, updates are only checked when the user asks for it.
    check_updates: bool = true,
    /// Hours between automatic update checks (startup check included).
    check_interval_hours: u32 = default_check_interval_hours,
    /// Mirror of the OS-level login-item state (the source of truth is the
    /// OS; this is a cached copy for the settings window).
    autostart: bool = false,
    /// Whether the jiggler starts enabled at launch.
    start_enabled: bool = false,

    pub fn clamp(self: Settings) Settings {
        var s = self;
        s.interval_ms = std.math.clamp(s.interval_ms, min_interval_ms, max_interval_ms);
        s.amplitude_px = std.math.clamp(s.amplitude_px, min_amplitude_px, max_amplitude_px);
        if (s.check_interval_hours == 0) s.check_interval_hours = default_check_interval_hours;
        s.check_interval_hours = std.math.clamp(s.check_interval_hours, 1, max_check_interval_hours);
        return s;
    }
};

/// Bounds enforced on load and from the settings window; sliders use the
/// same range so hand-edited values can never run away.
pub const min_interval_ms: u64 = 50;
pub const max_interval_ms: u64 = 1000;
pub const min_amplitude_px: i32 = 1;
pub const max_amplitude_px: i32 = 50;
pub const max_check_interval_hours: u32 = 168; // one week

/// Resolves the per-OS config directory:
///   macOS:   ~/Library/Application Support/ZigAway
///   Windows: %APPDATA%\ZigAway
///   Linux:   $XDG_CONFIG_HOME/zigaway or ~/.config/zigaway
/// Returns null when the required environment variable is missing.
/// Caller owns the returned memory.
pub fn defaultConfigDir(gpa: std.mem.Allocator, env: *const std.process.Environ.Map) ?[]u8 {
    switch (builtin.os.tag) {
        .macos => {
            const home = env.get("HOME") orelse return null;
            return std.fmt.allocPrint(gpa, "{s}/Library/Application Support/ZigAway", .{home}) catch null;
        },
        .windows => {
            const appdata = env.get("APPDATA") orelse return null;
            return std.fmt.allocPrint(gpa, "{s}\\ZigAway", .{appdata}) catch null;
        },
        else => {
            if (env.get("XDG_CONFIG_HOME")) |xdg| {
                if (xdg.len > 0) {
                    return std.fmt.allocPrint(gpa, "{s}/zigaway", .{xdg}) catch null;
                }
            }
            const home = env.get("HOME") orelse return null;
            return std.fmt.allocPrint(gpa, "{s}/.config/zigaway", .{home}) catch null;
        },
    }
}

/// Returns the full settings file path inside `dir`. Caller owns the memory.
pub fn settingsFilePath(gpa: std.mem.Allocator, dir: []const u8) ?[]u8 {
    const sep: u8 = if (builtin.os.tag == .windows) '\\' else '/';
    return std.fmt.allocPrint(gpa, "{s}{c}{s}", .{ dir, sep, settings_file_name }) catch null;
}

/// Loads settings from `<dir>/<settings_file_name>`. Any error (missing
/// file, unreadable, invalid JSON, out-of-range values) yields defaults.
pub fn load(gpa: std.mem.Allocator, io: std.Io, dir: []const u8) Settings {
    const path = settingsFilePath(gpa, dir) orelse return clampedDefaults();
    defer gpa.free(path);
    var buf: [4096]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, path, &buf) catch return clampedDefaults();
    return parse(text) orelse clampedDefaults();
}

/// Parses settings from JSON text. Unknown fields are ignored so newer
/// config files survive older binaries; invalid input returns null.
pub fn parse(text: []const u8) ?Settings {
    var parsed = std.json.parseFromSlice(Settings, std.heap.page_allocator, text, .{
        .ignore_unknown_fields = true,
    }) catch return null;
    defer parsed.deinit();
    return parsed.value.clamp();
}

/// Serializes settings as pretty JSON. Caller owns the returned memory.
pub fn toJson(gpa: std.mem.Allocator, s: Settings) ?[]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    std.json.Stringify.value(s, .{ .whitespace = .indent_2 }, &out.writer) catch return null;
    return out.toOwnedSlice() catch null;
}

/// Persists settings atomically: write to `<file>.tmp`, then rename over
/// the real file so a crash mid-write can never corrupt the previous state.
pub fn save(gpa: std.mem.Allocator, io: std.Io, dir: []const u8, s: Settings) !void {
    const path = settingsFilePath(gpa, dir) orelse return error.OutOfMemory;
    defer gpa.free(path);
    const tmp_path = std.fmt.allocPrint(gpa, "{s}.tmp", .{path}) catch return error.OutOfMemory;
    defer gpa.free(tmp_path);

    const text = toJson(gpa, s) orelse return error.OutOfMemory;
    defer gpa.free(text);

    const cwd = std.Io.Dir.cwd();
    try cwd.writeFile(io, .{ .sub_path = tmp_path, .data = text });
    cwd.rename(tmp_path, cwd, path, io) catch {
        // Fall back to a non-atomic overwrite if the fs refuses rename.
        try cwd.writeFile(io, .{ .sub_path = path, .data = text });
    };
}

fn clampedDefaults() Settings {
    return (Settings{}).clamp();
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

test "defaults are within clamp bounds" {
    const s = Settings{};
    try testing.expectEqual(s.interval_ms, s.clamp().interval_ms);
    try testing.expectEqual(s.amplitude_px, s.clamp().amplitude_px);
}

test "parse round-trips through toJson" {
    const original = Settings{
        .interval_ms = 250,
        .amplitude_px = 9,
        .check_updates = false,
        .check_interval_hours = 6,
        .autostart = true,
        .start_enabled = true,
    };
    const text = toJson(testing.allocator, original) orelse return error.OutOfMemory;
    defer testing.allocator.free(text);
    const parsed = parse(text) orelse return error.ParseFailed;
    try testing.expectEqual(original, parsed);
}

test "parse ignores unknown fields" {
    const parsed = parse("{\"interval_ms\":300,\"future_field\":true}") orelse return error.ParseFailed;
    try testing.expectEqual(@as(u64, 300), parsed.interval_ms);
}

test "parse returns null on invalid json" {
    try testing.expect(parse("{not json") == null);
}

test "parse clamps out-of-range values" {
    const parsed = parse("{\"interval_ms\":0,\"amplitude_px\":9999}") orelse return error.ParseFailed;
    try testing.expectEqual(min_interval_ms, parsed.interval_ms);
    try testing.expectEqual(max_amplitude_px, parsed.amplitude_px);
}

test "parse rejects wrong types" {
    try testing.expect(parse("{\"interval_ms\":\"fast\"}") == null);
}

test "config dir uses platform layout" {
    var env = std.process.Environ.Map.init(testing.allocator);
    defer env.deinit();
    try env.put("HOME", "/home/tester");
    const dir = defaultConfigDir(testing.allocator, &env) orelse return error.NoDir;
    defer testing.allocator.free(dir);
    switch (builtin.os.tag) {
        .macos => try testing.expectEqualStrings("/home/tester/Library/Application Support/ZigAway", dir),
        else => try testing.expectEqualStrings("/home/tester/.config/zigaway", dir),
    }
}

test "config dir prefers XDG_CONFIG_HOME on linux-style layout" {
    if (builtin.os.tag == .macos or builtin.os.tag == .windows) return;
    var env = std.process.Environ.Map.init(testing.allocator);
    defer env.deinit();
    try env.put("HOME", "/home/tester");
    try env.put("XDG_CONFIG_HOME", "/custom/cfg");
    const dir = defaultConfigDir(testing.allocator, &env) orelse return error.NoDir;
    defer testing.allocator.free(dir);
    try testing.expectEqualStrings("/custom/cfg/zigaway", dir);
}

test "config dir returns null without HOME" {
    var env = std.process.Environ.Map.init(testing.allocator);
    defer env.deinit();
    if (builtin.os.tag != .windows) {
        try testing.expect(defaultConfigDir(testing.allocator, &env) == null);
    } else {
        try testing.expect(defaultConfigDir(testing.allocator, &env) == null);
    }
}

fn tmpDirPath(buf: []u8, tmp: *std.testing.TmpDir) []const u8 {
    return std.fmt.bufPrint(buf, ".zig-cache/tmp/{s}", .{tmp.sub_path}) catch unreachable;
}

test "save and load round-trip through a temp dir" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir_path = tmpDirPath(&buf, &tmp);

    const original = Settings{
        .interval_ms = 400,
        .amplitude_px = 12,
        .check_updates = false,
        .check_interval_hours = 48,
    };
    try save(testing.allocator, testing.io, dir_path, original);
    const loaded = load(testing.allocator, testing.io, dir_path);
    try testing.expectEqual(original, loaded);
}

test "load falls back to defaults on corrupt file" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir_path = tmpDirPath(&buf, &tmp);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = settings_file_name, .data = "{{{" });
    try testing.expectEqual(Settings{}, load(testing.allocator, testing.io, dir_path));
}

test "load falls back to defaults when file is missing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir_path = tmpDirPath(&buf, &tmp);
    try testing.expectEqual(Settings{}, load(testing.allocator, testing.io, dir_path));
}

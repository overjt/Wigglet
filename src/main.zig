const std = @import("std");
const builtin = @import("builtin");

const config = @import("core/config.zig");
const settings_mod = @import("core/settings.zig");
const updater = @import("core/updater.zig");
const app_state_mod = @import("core/app_state.zig");
const jiggler_mod = @import("core/jiggler.zig");
const types = @import("platform/types.zig");

const platform_mod = switch (builtin.os.tag) {
    .macos => @import("platform/macos.zig"),
    .windows => @import("platform/windows.zig"),
    .linux => @import("platform/linux.zig"),
    else => @compileError("unsupported target OS"),
};

var state = app_state_mod.AppState.initDisabled();
var jiggler: jiggler_mod.Jiggler = undefined;
var running = std.atomic.Value(bool).init(true);
var wired = std.atomic.Value(bool).init(false);
var ticker_thread: ?std.Thread = null;
var update_thread: ?std.Thread = null;
var tick_interval_ms = std.atomic.Value(u64).init(config.default_tick_interval_ms);
/// Io interface captured from main; used by the ticker thread for monotonic
/// clock reads (thread-safe by design).
var g_io: std.Io = undefined;
var g_gpa: std.mem.Allocator = undefined;

/// Delay before the first automatic update check so startup stays snappy.
const update_startup_delay_ms: u64 = 3_000;
/// How long transient notices ("Up to date", "Update check failed") stay
/// visible in the tray menu.
const transient_notice_ms: u64 = 6_000;
/// Update thread sleeps in slices of this size so it wakes promptly for
/// manual checks and shutdown.
const update_wait_slice_ms: u64 = 250;

/// Set by "Check for Updates" menu clicks; consumed by the update thread.
var g_manual_check = std.atomic.Value(bool).init(false);

/// Shared application context handed to the platform settings window via
/// `types.SettingsHost`. `settings` is guarded by `mutex`.
const App = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    settings_dir: ?[]const u8,
    notice: ?types.MenuNotice = null,
    mutex: std.Io.Mutex = std.Io.Mutex.init,
    settings: settings_mod.Settings = .{},
};

var g_app: App = .{ .gpa = undefined, .io = undefined, .settings_dir = null };

fn getSettings() settings_mod.Settings {
    g_app.mutex.lockUncancelable(g_app.io);
    defer g_app.mutex.unlock(g_app.io);
    return g_app.settings;
}

fn storeSettings(s: settings_mod.Settings) void {
    g_app.mutex.lockUncancelable(g_app.io);
    defer g_app.mutex.unlock(g_app.io);
    g_app.settings = s;
}

/// Applies runtime-visible values atomically; safe from any thread.
fn applySettingsLive(s: settings_mod.Settings) void {
    tick_interval_ms.store(s.interval_ms, .seq_cst);
    jiggler.setAmplitude(s.amplitude_px);
}

fn sleepMs(ms: u64) void {
    switch (builtin.os.tag) {
        .windows => {
            const f = @extern(*const fn (u32) callconv(.c) void, .{
                .name = "Sleep",
                .library_name = "kernel32",
            });
            f(@intCast(ms));
        },
        else => {
            const req: std.c.timespec = .{
                .sec = @intCast(ms / 1000),
                .nsec = @intCast((ms % 1000) * std.time.ns_per_ms),
            };
            var rem: std.c.timespec = undefined;
            _ = std.c.nanosleep(&req, &rem);
        },
    }
}

/// Deadline-driven loop: ticks fire on fixed multiples of the interval
/// instead of accumulating the sleep duration as drift.
fn tickerLoop() void {
    var next_ms = std.Io.Timestamp.now(g_io, .awake).toMilliseconds();
    while (running.load(.seq_cst)) {
        next_ms += @as(i64, @intCast(tick_interval_ms.load(.seq_cst)));
        const now_ms = std.Io.Timestamp.now(g_io, .awake).toMilliseconds();
        if (next_ms <= now_ms) {
            // We fell behind (e.g. system sleep); resynchronize.
            next_ms = now_ms;
        } else {
            sleepMs(@intCast(next_ms - now_ms));
        }
        if (!running.load(.seq_cst)) break;
        jiggler.tick();
    }
}

// ---------------------------------------------------------------------------
// Update service
// ---------------------------------------------------------------------------

fn setNotice(text: ?[]const u8) void {
    if (g_app.notice) |notice| notice.set(text);
}

/// Performs one update check and surfaces the result. Runs on the update
/// thread only, so transient-notice bookkeeping stays single-threaded.
fn performUpdateCheck(manual: bool) void {
    var threaded_io: std.Io.Threaded = std.Io.Threaded.init(g_gpa, .{});
    defer threaded_io.deinit();
    var arena_state = std.heap.ArenaAllocator.init(g_gpa);
    defer arena_state.deinit();

    const result = updater.fetchLatestRelease(arena_state.allocator(), threaded_io.io(), buildVersion()) catch |err| switch (err) {
        error.OutOfMemory => return,
        // Both surface to the user as the same failure notice.
        error.NetworkFailed, error.BadResponse => null,
    };

    var label_buf: [64]u8 = undefined;
    if (result) |r| {
        switch (r) {
            .update_available => |release| {
                setNotice(config.newVersionNotice(&label_buf, release.tag));
                var status_buf: [96]u8 = undefined;
                platform_mod.setUpdateStatus(std.fmt.bufPrint(&status_buf, "New version {s} available", .{release.tag}) catch null);
                return; // persistent notice: stays until the app restarts
            },
            .up_to_date => {
                if (manual) {
                    setNotice(config.notice_up_to_date);
                    platform_mod.setUpdateStatus("You're up to date");
                }
            },
        }
    } else if (manual) {
        setNotice(config.notice_check_failed);
        platform_mod.setUpdateStatus(config.notice_check_failed);
    }
    if (!manual) return;

    // Transient notice: hide it again after a few seconds.
    var waited: u64 = 0;
    while (waited < transient_notice_ms and running.load(.seq_cst)) {
        sleepMs(update_wait_slice_ms);
        waited += update_wait_slice_ms;
        // A newer-version notice arriving meanwhile wins; don't clear it.
        if (g_manual_check.load(.seq_cst)) return;
    }
    if (running.load(.seq_cst)) setNotice(null);
}

fn updateLoop() void {
    var waited: u64 = 0;
    while (waited < update_startup_delay_ms and running.load(.seq_cst)) {
        sleepMs(update_wait_slice_ms);
        waited += update_wait_slice_ms;
    }

    while (running.load(.seq_cst)) {
        const manual = g_manual_check.swap(false, .seq_cst);
        const s = getSettings();
        if (manual or s.check_updates) {
            performUpdateCheck(manual);
        }

        const interval_ms: u64 = @as(u64, s.check_interval_hours) * std.time.ns_per_hour / std.time.ns_per_ms;
        var slept: u64 = 0;
        while (slept < interval_ms and running.load(.seq_cst)) {
            sleepMs(update_wait_slice_ms);
            slept += update_wait_slice_ms;
            if (g_manual_check.load(.seq_cst)) break;
        }
    }
}

fn buildVersion() []const u8 {
    const build_options = @import("build_options");
    return build_options.version;
}

// ---------------------------------------------------------------------------
// Platform callbacks (UI thread)
// ---------------------------------------------------------------------------

fn onHotkey(ctx: *anyopaque) void {
    if (!wired.load(.seq_cst)) return;
    const j: *jiggler_mod.Jiggler = @ptrCast(@alignCast(ctx));
    _ = j.toggleWithTraySync();
}

fn onSettingsMenu() void {
    platform_mod.showSettings();
}

fn onCheckUpdatesMenu() void {
    g_manual_check.store(true, .seq_cst);
}

fn onOpenReleases() void {
    platform_mod.openReleasesPage(g_io);
}

/// Runs on the UI thread when the user picks Quit. Stops the ticker thread,
/// then the platform tears down its event loop.
fn onQuit() void {
    running.store(false, .seq_cst);
    wired.store(false, .seq_cst);
    if (ticker_thread) |t| t.join();
    ticker_thread = null;
}

// ---------------------------------------------------------------------------
// SettingsHost implementation (called from the platform settings window)
// ---------------------------------------------------------------------------

fn hostGetSettings(ctx: *anyopaque) settings_mod.Settings {
    const app: *App = @ptrCast(@alignCast(ctx));
    app.mutex.lockUncancelable(app.io);
    defer app.mutex.unlock(app.io);
    return app.settings;
}

fn hostApplySettings(ctx: *anyopaque, s: settings_mod.Settings) void {
    const app: *App = @ptrCast(@alignCast(ctx));
    const clamped = s.clamp();
    applySettingsLive(clamped);
    storeSettings(clamped);
    persistSettings(app, clamped);
}

fn hostCheckUpdates(ctx: *anyopaque) void {
    _ = ctx;
    g_manual_check.store(true, .seq_cst);
}

fn persistSettings(app: *App, s: settings_mod.Settings) void {
    const dir = app.settings_dir orelse return;
    var threaded_io: std.Io.Threaded = std.Io.Threaded.init(app.gpa, .{});
    defer threaded_io.deinit();
    settings_mod.save(app.gpa, threaded_io.io(), dir, s) catch {};
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    g_gpa = gpa;
    g_io = init.io;

    var args_iter = try std.process.Args.Iterator.initAllocator(init.minimal.args, gpa);
    defer args_iter.deinit();
    var args: std.ArrayList([:0]const u8) = .empty;
    defer args.deinit(gpa);
    while (args_iter.next()) |arg| try args.append(gpa, arg);

    const opts = config.parseArgs(args.items) catch |err| switch (err) {
        error.HelpRequested => {
            std.debug.print("{s}", .{config.usage_text});
            return;
        },
        error.VersionRequested => {
            std.debug.print("{s} {s}\n", .{ config.app_name, buildVersion() });
            return;
        },
        error.InvalidArguments => {
            std.debug.print("{s}", .{config.usage_text});
            return error.InvalidArguments;
        },
    };

    // Load persisted settings; explicit CLI flags win for this run.
    var settings = settings_mod.Settings{};
    var settings_dir: ?[]u8 = null;
    if (settings_mod.defaultConfigDir(gpa, init.environ_map)) |dir| {
        std.Io.Dir.cwd().createDirPath(init.io, dir) catch {};
        settings = settings_mod.load(gpa, init.io, dir);
        settings_dir = dir;
    }
    if (opts.interval_explicit) settings.interval_ms = opts.interval_ms;
    if (opts.amplitude_explicit) settings.amplitude_px = opts.amplitude_px;
    settings = settings.clamp();

    g_app = .{ .gpa = gpa, .io = init.io, .settings_dir = settings_dir, .settings = settings };
    defer if (settings_dir) |d| gpa.free(d);
    tick_interval_ms.store(settings.interval_ms, .seq_cst);

    var platform = try platform_mod.Platform.init(.{
        .gpa = gpa,
        .on_toggle = .{ .ctx = @ptrCast(&jiggler), .fireFn = onHotkey },
        .on_quit = onQuit,
        .on_settings = onSettingsMenu,
        .on_check_updates = onCheckUpdatesMenu,
        .on_open_releases = onOpenReleases,
        .settings_host = .{
            .ctx = @ptrCast(&g_app),
            .getSettingsFn = hostGetSettings,
            .onApplyFn = hostApplySettings,
            .onCheckUpdatesFn = hostCheckUpdates,
        },
    });
    defer platform.deinit();
    g_app.notice = platform.notice;

    var seed_bytes: [8]u8 = undefined;
    std.Io.random(init.io, &seed_bytes);
    const seed: u64 = std.mem.readInt(u64, &seed_bytes, .little);
    jiggler = jiggler_mod.Jiggler.init(&state, platform.mover, platform.tray, seed, settings.amplitude_px);
    ticker_thread = try std.Thread.spawn(.{}, tickerLoop, .{});
    update_thread = try std.Thread.spawn(.{}, updateLoop, .{});
    wired.store(true, .seq_cst);

    if (settings.start_enabled) {
        state.setEnabled(true);
        platform.tray.setEnabled(true);
    }

    platform.run();

    running.store(false, .seq_cst);
    if (update_thread) |t| t.join();
    update_thread = null;
}

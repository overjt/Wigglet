const std = @import("std");
const builtin = @import("builtin");

const config = @import("core/config.zig");
const app_state_mod = @import("core/app_state.zig");
const jiggler_mod = @import("core/jiggler.zig");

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
var tick_interval_ms: u64 = config.default_tick_interval_ms;
/// Io interface captured from main; used by the ticker thread for monotonic
/// clock reads (thread-safe by design).
var g_io: std.Io = undefined;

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
        next_ms += @as(i64, @intCast(tick_interval_ms));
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

fn onHotkey(ctx: *anyopaque) void {
    if (!wired.load(.seq_cst)) return;
    const j: *jiggler_mod.Jiggler = @ptrCast(@alignCast(ctx));
    _ = j.toggleWithTraySync();
}

/// Runs on the UI thread when the user picks Quit. Stops the ticker thread,
/// then the platform tears down its event loop.
fn onQuit() void {
    running.store(false, .seq_cst);
    wired.store(false, .seq_cst);
    if (ticker_thread) |t| t.join();
    ticker_thread = null;
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;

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
            const build_options = @import("build_options");
            std.debug.print("{s} {s}\n", .{ config.app_name, build_options.version });
            return;
        },
        error.InvalidArguments => {
            std.debug.print("{s}", .{config.usage_text});
            return error.InvalidArguments;
        },
    };
    tick_interval_ms = opts.interval_ms;
    g_io = init.io;

    var platform = try platform_mod.Platform.init(.{
        .gpa = gpa,
        .on_toggle = .{ .ctx = @ptrCast(&jiggler), .fireFn = onHotkey },
        .on_quit = onQuit,
    });
    defer platform.deinit();

    var seed_bytes: [8]u8 = undefined;
    std.Io.random(init.io, &seed_bytes);
    const seed: u64 = std.mem.readInt(u64, &seed_bytes, .little);
    jiggler = jiggler_mod.Jiggler.init(&state, platform.mover, platform.tray, seed, opts.amplitude_px);
    ticker_thread = try std.Thread.spawn(.{}, tickerLoop, .{});
    wired.store(true, .seq_cst);

    platform.run();
}

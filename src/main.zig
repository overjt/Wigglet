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

fn tickerLoop() void {
    while (running.load(.seq_cst)) {
        sleepMs(config.tick_interval_ms);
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

pub fn main() !void {
    const gpa = std.heap.smp_allocator;

    var platform = try platform_mod.Platform.init(.{
        .gpa = gpa,
        .on_toggle = .{ .ctx = @ptrCast(&jiggler), .fireFn = onHotkey },
        .on_quit = onQuit,
    });
    defer platform.deinit();

    var seed_anchor: u64 = 0;
    var seed_src: u64 = @intFromPtr(&seed_anchor);
    seed_src ^= @as(u64, std.Thread.getCurrentId()) << 32;
    seed_src ^= seed_src >> 17;

    jiggler = jiggler_mod.Jiggler.init(&state, platform.mover, platform.tray, seed_src);
    ticker_thread = try std.Thread.spawn(.{}, tickerLoop, .{});
    wired.store(true, .seq_cst);

    platform.run();
}

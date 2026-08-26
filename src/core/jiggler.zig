//! The jiggler: core decision logic of the app, fully unit-testable.
//!
//! Strategy: anchor + jitter. While enabled, the cursor vibrates around an
//! anchor position instead of performing an unbounded random walk, so it
//! stays in the area where the user left it. If the pointer moved between
//! ticks (the user is active), the tick is skipped and the anchor follows the
//! user instead of fighting them.

const std = @import("std");
const types = @import("../platform/types.zig");
const jitter = @import("jitter.zig");
const app_state = @import("app_state.zig");
const config = @import("config.zig");

pub const Jiggler = struct {
    state: *app_state.AppState,
    mouse: types.MouseMover,
    tray: types.TrayController,
    gen: jitter.Jitter,
    /// Current jitter amplitude; atomic so the settings window can adjust it
    /// live from the UI thread while the ticker thread reads it.
    amplitude: std.atomic.Value(i32),
    /// Position the cursor should stay around while enabled; null while disabled.
    anchor: ?types.Point = null,
    /// Where the cursor was left after our last move; null when we did not
    /// move it (disabled, or the user is active).
    last_target: ?types.Point = null,

    pub fn init(
        state: *app_state.AppState,
        mouse: types.MouseMover,
        tray: types.TrayController,
        seed: u64,
        amplitude_px: i32,
    ) Jiggler {
        return .{
            .state = state,
            .mouse = mouse,
            .tray = tray,
            .gen = jitter.Jitter.initWithRange(seed, amplitude_px),
            .amplitude = std.atomic.Value(i32).init(amplitude_px),
        };
    }

    /// Adjusts the jitter amplitude at runtime; takes effect on the next tick.
    pub fn setAmplitude(self: *Jiggler, amplitude_px: i32) void {
        self.amplitude.store(amplitude_px, .seq_cst);
    }

    /// One scheduler tick.
    pub fn tick(self: *Jiggler) void {
        if (!self.state.isEnabled()) {
            self.anchor = null;
            self.last_target = null;
            return;
        }

        const pos = self.mouse.getPos();
        if (self.last_target) |target| {
            if (target.x != pos.x or target.y != pos.y) {
                // Someone else moved the pointer since our last tick: the
                // user is active. Skip this tick and re-anchor so the
                // jiggling resumes wherever the user settles.
                self.anchor = pos;
                self.last_target = pos;
                return;
            }
        }

        const base = self.anchor orelse pos;
        const offset = self.gen.nextOffsetWithRange(self.amplitude.load(.seq_cst));
        const target = types.Point{ .x = base.x + offset.x, .y = base.y + offset.y };
        self.mouse.moveTo(target);
        self.anchor = base;
        self.last_target = target;
    }

    /// Flips the state and mirrors it on the tray. Returns the new state.
    pub fn toggleWithTraySync(self: *Jiggler) bool {
        const new_state = self.state.toggle();
        self.tray.setEnabled(new_state);
        return new_state;
    }
};

const mocks = @import("../tests/mocks.zig");

const Fixture = struct {
    state: app_state.AppState,
    mouse_mock: mocks.RecordingMouse,
    tray_mock: mocks.RecordingTray,
    jiggler: Jiggler,

    /// Heap-allocated so captured pointers stay valid for the whole test.
    fn create(allocator: std.mem.Allocator) !*Fixture {
        const f = try allocator.create(Fixture);
        f.* = .{
            .state = app_state.AppState.initDisabled(),
            .mouse_mock = mocks.RecordingMouse.init(allocator),
            .tray_mock = mocks.RecordingTray.init(allocator),
            .jiggler = undefined,
        };
        f.jiggler = Jiggler.init(
            &f.state,
            f.mouse_mock.mover(),
            f.tray_mock.tray(),
            42,
            config.default_max_delta_px,
        );
        return f;
    }

    fn destroy(self: *Fixture, allocator: std.mem.Allocator) void {
        self.mouse_mock.deinit();
        self.tray_mock.deinit();
        allocator.destroy(self);
    }
};

test "tick does not move when disabled" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.jiggler.tick();
    f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 0), f.mouse_mock.moves.items.len);
}

test "tick jitters around the anchor while enabled" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.mouse_mock.pos = .{ .x = 100, .y = 100 };
    f.state.setEnabled(true);
    for (0..50) |_| f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 50), f.mouse_mock.moves.items.len);
    for (f.mouse_mock.moves.items) |m| {
        try std.testing.expect(m.x >= 95 and m.x <= 105);
        try std.testing.expect(m.y >= 95 and m.y <= 105);
    }
}

test "tick skips and re-anchors when the user moves the pointer" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.state.setEnabled(true);
    for (0..3) |_| f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 3), f.mouse_mock.moves.items.len);

    // The user drags the cursor elsewhere.
    f.mouse_mock.pos = .{ .x = 500, .y = 500 };
    f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 3), f.mouse_mock.moves.items.len);

    // Next tick resumes jiggling around the new position, not the old anchor.
    f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 4), f.mouse_mock.moves.items.len);
    const last = f.mouse_mock.moves.items[3];
    try std.testing.expect(last.x >= 495 and last.x <= 505);
    try std.testing.expect(last.y >= 495 and last.y <= 505);
}

test "anchor resets after disable and re-enable" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.mouse_mock.pos = .{ .x = 10, .y = 10 };
    f.state.setEnabled(true);
    f.jiggler.tick();
    try std.testing.expect(f.mouse_mock.moves.items[0].x >= 5 and f.mouse_mock.moves.items[0].x <= 15);

    f.state.setEnabled(false);
    f.jiggler.tick(); // clears the anchor
    f.mouse_mock.pos = .{ .x = 400, .y = 300 };
    f.state.setEnabled(true);
    f.jiggler.tick();
    const second = f.mouse_mock.moves.items[1];
    try std.testing.expect(second.x >= 395 and second.x <= 405);
    try std.testing.expect(second.y >= 295 and second.y <= 305);
}

test "toggleWithTraySync reflects every transition on the tray" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    try std.testing.expect(f.jiggler.toggleWithTraySync());
    try std.testing.expect(f.state.isEnabled());
    try std.testing.expect(!f.jiggler.toggleWithTraySync());
    try std.testing.expectEqualSlices(bool, &.{ true, false }, f.tray_mock.states.items);
}

test "setAmplitude takes effect on subsequent ticks" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.mouse_mock.pos = .{ .x = 100, .y = 100 };
    f.state.setEnabled(true);
    f.jiggler.tick();
    f.jiggler.setAmplitude(20);
    for (0..50) |_| {
        f.mouse_mock.pos = f.mouse_mock.moves.items[f.mouse_mock.moves.items.len - 1];
        f.jiggler.tick();
    }
    for (f.mouse_mock.moves.items) |m| {
        try std.testing.expect(m.x >= 80 and m.x <= 120);
        try std.testing.expect(m.y >= 80 and m.y <= 120);
    }
}

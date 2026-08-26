//! The jiggler: core decision logic of the app, fully unit-testable.

const std = @import("std");
const types = @import("../platform/types.zig");
const jitter = @import("jitter.zig");
const app_state = @import("app_state.zig");

pub const Jiggler = struct {
    state: *app_state.AppState,
    mouse: types.MouseMover,
    tray: types.TrayController,
    gen: jitter.Jitter,

    pub fn init(
        state: *app_state.AppState,
        mouse: types.MouseMover,
        tray: types.TrayController,
        seed: u64,
    ) Jiggler {
        return .{
            .state = state,
            .mouse = mouse,
            .tray = tray,
            .gen = jitter.Jitter.init(seed),
        };
    }

    /// One scheduler tick: move the pointer only when enabled.
    pub fn tick(self: *Jiggler) void {
        if (!self.state.isEnabled()) return;
        self.mouse.moveBy(self.gen.nextOffset());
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
        f.jiggler = Jiggler.init(&f.state, f.mouse_mock.mover(), f.tray_mock.tray(), 42);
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

test "tick moves once per tick when enabled and within bounds" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    f.state.setEnabled(true);
    for (0..50) |_| f.jiggler.tick();
    try std.testing.expectEqual(@as(usize, 50), f.mouse_mock.moves.items.len);
    for (f.mouse_mock.moves.items) |m| {
        try std.testing.expect(m.x >= -5 and m.x <= 5);
        try std.testing.expect(m.y >= -5 and m.y <= 5);
    }
}

test "toggleWithTraySync reflects every transition on the tray" {
    const f = try Fixture.create(std.testing.allocator);
    defer f.destroy(std.testing.allocator);
    try std.testing.expect(f.jiggler.toggleWithTraySync());
    try std.testing.expect(f.state.isEnabled());
    try std.testing.expect(!f.jiggler.toggleWithTraySync());
    try std.testing.expectEqualSlices(bool, &.{ true, false }, f.tray_mock.states.items);
}

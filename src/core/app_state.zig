//! Shared application state: a thread-safe enabled flag.

const std = @import("std");

pub const AppState = struct {
    enabled: std.atomic.Value(bool),

    pub fn initDisabled() AppState {
        return .{ .enabled = std.atomic.Value(bool).init(false) };
    }

    pub fn isEnabled(self: *const AppState) bool {
        return self.enabled.load(.seq_cst);
    }

    pub fn setEnabled(self: *AppState, value: bool) void {
        _ = self.enabled.swap(value, .seq_cst);
    }

    /// Atomically flips the flag and returns the new state. Implemented as a
    /// CAS loop so concurrent toggles (hotkey thread + menu thread) can never
    /// be lost.
    pub fn toggle(self: *AppState) bool {
        while (true) {
            const current = self.enabled.load(.seq_cst);
            if (self.enabled.cmpxchgWeak(current, !current, .seq_cst, .seq_cst) == null) {
                return !current;
            }
        }
    }
};

test "starts disabled" {
    var s = AppState.initDisabled();
    try std.testing.expect(!s.isEnabled());
}

test "toggle enables then disables" {
    var s = AppState.initDisabled();
    try std.testing.expect(s.toggle());
    try std.testing.expect(s.isEnabled());
    try std.testing.expect(!s.toggle());
    try std.testing.expect(!s.isEnabled());
}

test "setEnabled forces explicit state" {
    var s = AppState.initDisabled();
    s.setEnabled(true);
    try std.testing.expect(s.isEnabled());
    s.setEnabled(true);
    try std.testing.expect(s.isEnabled());
    s.setEnabled(false);
    try std.testing.expect(!s.isEnabled());
}

test "concurrent toggles are never lost" {
    const Worker = struct {
        fn run(st: *AppState) void {
            for (0..10_000) |_| _ = st.toggle();
        }
    };
    var s = AppState.initDisabled();
    var t1 = try std.Thread.spawn(.{}, Worker.run, .{&s});
    var t2 = try std.Thread.spawn(.{}, Worker.run, .{&s});
    t1.join();
    t2.join();
    // 20_000 toggles from disabled: even count must land on disabled.
    try std.testing.expect(!s.isEnabled());
}

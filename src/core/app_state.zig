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

    /// Atomically flips the flag and returns the new state.
    pub fn toggle(self: *AppState) bool {
        const new_value = !self.enabled.load(.seq_cst);
        _ = self.enabled.swap(new_value, .seq_cst);
        return new_value;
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

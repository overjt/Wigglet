//! Recording mock implementations used only by tests.

const std = @import("std");
const types = @import("../platform/types.zig");

pub const RecordingMouse = struct {
    moves: std.ArrayList(types.Point) = .empty,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) RecordingMouse {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *RecordingMouse) void {
        self.moves.deinit(self.allocator);
    }

    fn moveBy(ctx: *anyopaque, delta: types.Point) void {
        const self: *RecordingMouse = @ptrCast(@alignCast(ctx));
        self.moves.append(self.allocator, delta) catch unreachable;
    }

    pub fn mover(self: *RecordingMouse) types.MouseMover {
        return .{ .ctx = self, .moveByFn = moveBy };
    }
};

pub const RecordingTray = struct {
    states: std.ArrayList(bool) = .empty,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) RecordingTray {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *RecordingTray) void {
        self.states.deinit(self.allocator);
    }

    fn setEnabled(ctx: *anyopaque, enabled: bool) void {
        const self: *RecordingTray = @ptrCast(@alignCast(ctx));
        self.states.append(self.allocator, enabled) catch unreachable;
    }

    pub fn tray(self: *RecordingTray) types.TrayController {
        return .{ .ctx = self, .setEnabledFn = setEnabled };
    }
};

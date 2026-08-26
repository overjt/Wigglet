//! Platform abstraction contracts.
//!
//! Each OS implementation (`macos.zig`, `windows.zig`, `linux.zig`) provides
//! factories for these vtables plus `runEventLoop` / `requestQuit`.
//! Core logic only ever depends on the vtables here, which keeps it unit
//! testable with mocks.

pub const Point = struct {
    x: i32,
    y: i32,
};

/// Inspects and moves the pointer. Implementations must be safe to call from
/// any thread. `moveTo` takes an absolute position in virtual-screen
/// coordinates, which lets the core keep the cursor near an anchor point
/// instead of performing an unbounded random walk.
pub const MouseMover = struct {
    ctx: *anyopaque,
    getPosFn: *const fn (ctx: *anyopaque) Point,
    moveToFn: *const fn (ctx: *anyopaque, target: Point) void,

    pub fn getPos(self: MouseMover) Point {
        return self.getPosFn(self.ctx);
    }

    pub fn moveTo(self: MouseMover, target: Point) void {
        self.moveToFn(self.ctx, target);
    }
};

/// Reflects the app state on the tray icon/tooltip. Implementations must
/// marshal to the UI thread internally if their platform requires it.
pub const TrayController = struct {
    ctx: *anyopaque,
    setEnabledFn: *const fn (ctx: *anyopaque, enabled: bool) void,

    pub fn setEnabled(self: TrayController, enabled: bool) void {
        self.setEnabledFn(self.ctx, enabled);
    }
};

/// Fired when the global hotkey is pressed. Must be thread-safe; typically
/// toggles the shared AppState.
pub const HotkeyCallback = struct {
    ctx: *anyopaque,
    fireFn: *const fn (ctx: *anyopaque) void,

    pub fn fire(self: HotkeyCallback) void {
        self.fireFn(self.ctx);
    }
};

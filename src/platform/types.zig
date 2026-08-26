//! Platform abstraction contracts.
//!
//! Each OS implementation (`macos.zig`, `windows.zig`, `linux.zig`) provides
//! factories for these vtables plus `runEventLoop` / `requestQuit`.
//! Core logic only ever depends on the vtables here, which keeps it unit
//! testable with mocks.

const settings_mod = @import("../core/settings.zig");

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

/// Shows or hides the update-notice row pinned at the top of the tray menu.
/// `text == null` hides the row; otherwise implementations must copy the
/// text (it may reference a transient buffer). Clicking the row opens the
/// releases page via the platform's `openUrl`. Implementations marshal to
/// the UI thread internally and coalesce rapid updates to the latest value.
pub const MenuNotice = struct {
    ctx: *anyopaque,
    setNoticeFn: *const fn (ctx: *anyopaque, text: ?[]const u8) void,

    pub fn set(self: MenuNotice, text: ?[]const u8) void {
        self.setNoticeFn(self.ctx, text);
    }
};

/// Bridge between the platform settings window and the application core.
/// All callbacks run on the UI thread unless noted.
pub const SettingsHost = struct {
    ctx: *anyopaque,
    /// Snapshot of the current settings. Thread-safe.
    getSettingsFn: *const fn (ctx: *anyopaque) settings_mod.Settings,
    /// Live-applies and persists the settings.
    onApplyFn: *const fn (ctx: *anyopaque, settings: settings_mod.Settings) void,
    /// Requests an immediate update check (result surfaces via MenuNotice).
    onCheckUpdatesFn: *const fn (ctx: *anyopaque) void,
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

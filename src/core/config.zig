//! Shared application configuration.

/// How often the jiggler ticks.
pub const tick_interval_ms: u64 = 100;

/// Cursor jitter amplitude in pixels. Each movement is within
/// [-max_delta_px, max_delta_px] on both axes.
pub const max_delta_px: i32 = 5;

pub const app_name = "ZigAway";
pub const tooltip_enabled = "Enabled";
pub const tooltip_disabled = "Disabled";
pub const menu_toggle_label = "Toggle";
pub const menu_quit_label = "Quit";

test "config sanity" {
    try std.testing.expect(tick_interval_ms > 0);
    try std.testing.expect(max_delta_px > 0);
    try std.testing.expectEqualStrings("ZigAway", app_name);
}

const std = @import("std");

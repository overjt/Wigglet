//! Aggregates all pure-core tests. Platform glue is excluded so the suite
//! runs headless on any host.

comptime {
    _ = @import("core/config.zig");
    _ = @import("core/jitter.zig");
    _ = @import("core/app_state.zig");
    _ = @import("core/jiggler.zig");
    _ = @import("core/settings.zig");
    _ = @import("core/updater.zig");
}

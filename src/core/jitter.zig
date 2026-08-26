//! Deterministic pseudo-random cursor offset generator.
//! Every call yields a uniform value in [-range, range].

const std = @import("std");
const config = @import("config.zig");
const types = @import("../platform/types.zig");

pub const Jitter = struct {
    prng: std.Random.DefaultPrng,
    range: i32,

    pub fn init(seed: u64) Jitter {
        return initWithRange(seed, config.default_max_delta_px);
    }

    pub fn initWithRange(seed: u64, range: i32) Jitter {
        return .{
            .prng = std.Random.DefaultPrng.init(seed),
            .range = range,
        };
    }

    /// Uniform value in [-range, range]; 0 when range <= 0.
    pub fn next(self: *Jitter) i32 {
        if (self.range <= 0) return 0;
        const rand = self.prng.random();
        return rand.intRangeAtMost(i32, -self.range, self.range);
    }

    /// Same as `next` but with a caller-supplied range, so callers that
    /// adjust the amplitude at runtime (atomically) don't need to mutate
    /// `range` concurrently.
    pub fn nextWithRange(self: *Jitter, range: i32) i32 {
        if (range <= 0) return 0;
        const rand = self.prng.random();
        return rand.intRangeAtMost(i32, -range, range);
    }

    /// Independent random offsets for both axes.
    pub fn nextOffset(self: *Jitter) types.Point {
        return .{ .x = self.next(), .y = self.next() };
    }

    pub fn nextOffsetWithRange(self: *Jitter, range: i32) types.Point {
        return .{ .x = self.nextWithRange(range), .y = self.nextWithRange(range) };
    }
};

test "jitter stays within range" {
    var j = Jitter.init(42);
    for (0..1000) |_| {
        const v = j.next();
        try std.testing.expect(v >= -5 and v <= 5);
    }
}

test "jitter with same seed is deterministic" {
    var a = Jitter.init(7);
    var b = Jitter.init(7);
    for (0..50) |_| {
        try std.testing.expectEqual(a.next(), b.next());
    }
}

test "jitter produces varied output over many samples" {
    var j = Jitter.init(1234);
    var first: i32 = j.next();
    var different = false;
    for (1..100) |_| {
        const v = j.next();
        if (v != first) {
            different = true;
            break;
        }
        _ = &first;
    }
    try std.testing.expect(different);
}

test "jitter with zero range always returns zero" {
    var j = Jitter.initWithRange(99, 0);
    for (0..10) |_| {
        try std.testing.expectEqual(@as(i32, 0), j.next());
    }
}

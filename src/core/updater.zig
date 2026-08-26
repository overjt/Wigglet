//! Update checking: talks to the GitHub Releases API and decides whether a
//! newer version exists.
//!
//! Split into two halves:
//!   * Pure logic (`Version`, `parseVersion`, `isNewer`, `parseRelease`) —
//!     fully unit-tested with fixtures.
//!   * `fetchLatestRelease` — performs one HTTPS GET via `std.http.Client`
//!     using system root certificates. Called from a background thread with
//!     its own `std.Io`.

const std = @import("std");

pub const repo_owner = "overjt";
pub const repo_name = "ZigAway";

pub const latest_release_api_url = "https://api.github.com/repos/" ++ repo_owner ++ "/" ++ repo_name ++ "/releases/latest";
pub const releases_page_url = "https://github.com/" ++ repo_owner ++ "/" ++ repo_name ++ "/releases/latest";

/// GitHub rejects API requests without a User-Agent.
pub fn userAgent(buf: []u8, app_version: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "ZigAway/{s} (+{s})", .{ app_version, releases_page_url }) catch "ZigAway";
}

/// Loose semver: up to three numeric components, optional leading `v`, and
/// any pre-release/build suffix is ignored for comparison purposes.
pub const Version = struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
};

/// Parses "v1.2.3", "1.2.3", "1.2", "1", "2.0.0-beta.1" style strings.
/// Returns null when the text is not version-shaped.
pub fn parseVersion(text: []const u8) ?Version {
    var t = text;
    if (t.len > 0 and (t[0] == 'v' or t[0] == 'V')) t = t[1..];
    // Drop any pre-release / build metadata suffix.
    if (std.mem.indexOfAny(u8, t, "-+")) |i| t = t[0..i];

    var v = Version{};
    var it = std.mem.splitScalar(u8, t, '.');
    var comps: [3]u32 = .{ 0, 0, 0 };
    var n: usize = 0;
    while (it.next()) |comp| {
        if (n >= 3) return null;
        comps[n] = std.fmt.parseInt(u32, comp, 10) catch return null;
        n += 1;
    }
    if (n == 0) return null;
    v = .{ .major = comps[0], .minor = comps[1], .patch = comps[2] };
    return v;
}

/// Strict major.minor.patch comparison; true only when `latest` is newer.
pub fn isNewer(latest: Version, current: Version) bool {
    if (latest.major != current.major) return latest.major > current.major;
    if (latest.minor != current.minor) return latest.minor > current.minor;
    return latest.patch > current.patch;
}

/// Minimal view of a GitHub release payload; strings point into `arena`
/// memory owned by the caller.
pub const Release = struct {
    /// Release tag, e.g. "v1.2.3".
    tag: []const u8,
    /// Human-facing page for this release.
    html_url: []const u8,
};

/// Extracts `tag_name` and `html_url` from a GitHub release JSON body.
/// Tolerates unknown fields and arbitrary ordering; returns null when the
/// payload does not look like a release (e.g. a rate-limit error document).
pub fn parseRelease(arena: std.mem.Allocator, body: []const u8) ?Release {
    const value = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch return null;
    const obj = switch (value) {
        .object => |o| o,
        else => return null,
    };
    const tag_value = obj.get("tag_name") orelse return null;
    const tag = switch (tag_value) {
        .string => |s| s,
        else => return null,
    };
    if (tag.len == 0) return null;
    var html_url: []const u8 = releases_page_url;
    if (obj.get("html_url")) |u| switch (u) {
        .string => |s| {
            if (s.len > 0) html_url = s;
        },
        else => {},
    };
    return .{ .tag = tag, .html_url = html_url };
}

pub const CheckError = error{
    NetworkFailed,
    BadResponse,
    OutOfMemory,
};

pub const CheckResult = union(enum) {
    /// Running the latest known version.
    up_to_date,
    /// A newer release exists.
    update_available: Release,
};

/// One-shot HTTPS GET against the GitHub Releases "latest" endpoint.
/// `io` must be a thread-capable interface (e.g. `std.Io.Threaded`) when
/// called off the main thread. `arena` owns the returned release strings.
pub fn fetchLatestRelease(
    arena: std.mem.Allocator,
    io: std.Io,
    app_version: []const u8,
) CheckError!CheckResult {
    var ua_buf: [64]u8 = undefined;
    var client: std.http.Client = .{ .allocator = arena, .io = io };
    defer client.deinit();

    var body: std.Io.Writer.Allocating = .init(arena);
    defer body.deinit();

    const result = client.fetch(.{
        .location = .{ .url = latest_release_api_url },
        .method = .GET,
        .response_writer = &body.writer,
        .headers = .{
            .user_agent = .{ .override = userAgent(&ua_buf, app_version) },
            .accept_encoding = .{ .override = "identity" },
        },
        .extra_headers = &.{
            .{ .name = "accept", .value = "application/vnd.github+json" },
        },
    }) catch return error.NetworkFailed;

    if (@intFromEnum(result.status) < 200 or @intFromEnum(result.status) >= 300) {
        return error.BadResponse;
    }

    const release = parseRelease(arena, body.written()) orelse return error.BadResponse;
    const current = parseVersion(app_version) orelse return .{ .update_available = release };
    const latest = parseVersion(release.tag) orelse return error.BadResponse;
    if (isNewer(latest, current)) {
        return .{ .update_available = release };
    }
    return .up_to_date;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

test "parseVersion handles common shapes" {
    try testing.expectEqual(Version{ .major = 1, .minor = 2, .patch = 3 }, parseVersion("1.2.3").?);
    try testing.expectEqual(Version{ .major = 1, .minor = 2, .patch = 3 }, parseVersion("v1.2.3").?);
    try testing.expectEqual(Version{ .major = 1, .minor = 0, .patch = 0 }, parseVersion("1").?);
    try testing.expectEqual(Version{ .major = 2, .minor = 5, .patch = 0 }, parseVersion("2.5").?);
    try testing.expectEqual(Version{ .major = 1, .minor = 2, .patch = 3 }, parseVersion("v1.2.3-beta.1").?);
    try testing.expectEqual(Version{ .major = 1, .minor = 2, .patch = 3 }, parseVersion("1.2.3+build.7").?);
}

test "parseVersion rejects garbage" {
    try testing.expect(parseVersion("") == null);
    try testing.expect(parseVersion("abc") == null);
    try testing.expect(parseVersion("1.x.3") == null);
    try testing.expect(parseVersion("1.2.3.4") == null);
}

test "isNewer compares component-wise" {
    const v1_2_3 = Version{ .major = 1, .minor = 2, .patch = 3 };
    try testing.expect(isNewer(.{ .major = 1, .minor = 2, .patch = 4 }, v1_2_3));
    try testing.expect(isNewer(.{ .major = 1, .minor = 3, .patch = 0 }, v1_2_3));
    try testing.expect(isNewer(.{ .major = 2, .minor = 0, .patch = 0 }, v1_2_3));
    try testing.expect(!isNewer(v1_2_3, v1_2_3));
    try testing.expect(!isNewer(.{ .major = 1, .minor = 2, .patch = 2 }, v1_2_3));
    try testing.expect(!isNewer(.{ .major = 0, .minor = 9, .patch = 9 }, v1_2_3));
}

const release_fixture =
    \\{
    \\  "url": "https://api.github.com/repos/overjt/ZigAway/releases/123",
    \\  "html_url": "https://github.com/overjt/ZigAway/releases/tag/v1.2.0",
    \\  "tag_name": "v1.2.0",
    \\  "name": "ZigAway 1.2.0",
    \\  "draft": false,
    \\  "prerelease": false,
    \\  "created_at": "2026-08-01T00:00:00Z",
    \\  "published_at": "2026-08-02T00:00:00Z",
    \\  "assets": []
    \\}
;

test "parseRelease extracts tag and url" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const release = parseRelease(arena_state.allocator(), release_fixture) orelse return error.ParseFailed;
    try testing.expectEqualStrings("v1.2.0", release.tag);
    try testing.expectEqualStrings("https://github.com/overjt/ZigAway/releases/tag/v1.2.0", release.html_url);
}

test "parseRelease falls back to releases page without html_url" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const release = parseRelease(arena_state.allocator(), "{\"tag_name\":\"v2.0.0\"}") orelse return error.ParseFailed;
    try testing.expectEqualStrings("v2.0.0", release.tag);
    try testing.expectEqualStrings(releases_page_url, release.html_url);
}

test "parseRelease rejects non-release payloads" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try testing.expect(parseRelease(arena, "{\"message\":\"API rate limit exceeded\"}") == null);
    try testing.expect(parseRelease(arena, "[]") == null);
    try testing.expect(parseRelease(arena, "not json") == null);
}

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run core unit tests");
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/core_tests.zig"),
        .target = target,
        .optimize = optimize,
    });
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_unit_tests.step);

    const version = b.option([]const u8, "version", "Application version string (injected at build time)") orelse "dev";

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", version);

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_mod.addOptions("build_options", build_options);
    const exe = b.addExecutable(.{ .name = "zigaway", .root_module = exe_mod });
    configureForOs(b, exe_mod, exe, target.result);

    b.installArtifact(exe);
}

fn configureForOs(b: *std.Build, mod: *std.Build.Module, exe: *std.Build.Step.Compile, target: std.Target) void {
    switch (target.os.tag) {
        .macos => {
            mod.link_libc = true;
            mod.linkSystemLibrary("objc", .{});
            mod.linkFramework("CoreGraphics", .{});
            mod.linkFramework("CoreFoundation", .{});
            mod.linkFramework("Carbon", .{});
            mod.linkFramework("ApplicationServices", .{});
            mod.linkFramework("ServiceManagement", .{});
        },
        .linux => {
            mod.link_libc = true;
            const multiarch = std.fmt.allocPrint(b.allocator, "/usr/lib/{s}-linux-gnu", .{@tagName(target.cpu.arch)}) catch @panic("OOM");
            mod.addLibraryPath(.{ .cwd_relative = multiarch });
            inline for (.{
                "X11",
                "Xtst",
                "gtk-3",
                "gdk-3",
                "gobject-2.0",
                "glib-2.0",
                "ayatana-appindicator3-0.1",
            }) |lib| mod.linkSystemLibrary(lib, .{});
        },
        .windows => {
            exe.subsystem = .Windows;
            inline for (.{ "advapi32", "comctl32", "dwmapi", "uxtheme" }) |lib| {
                mod.linkSystemLibrary(lib, .{});
            }
        },
        else => {},
    }
}

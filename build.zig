// File: build.zig
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 reeloc10

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const root_module = b.createModule(.{
        .root_source_file = b.path("sysroot_main.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "sysroot_main",
        .root_module = root_module,
    });
    b.installArtifact(exe);

    // Lightweight semantic-analysis step for ZLS build-on-save (skips binary emission)
    const exe_check = b.addExecutable(.{
        .name = "sysroot_main",
        .root_module = root_module,
    });
    const check = b.step("check", "Check if sysroot_main compiles");
    check.dependOn(&exe_check.step);
}

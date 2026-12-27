// File: sysroot_main.zig
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 reeloc10

const std = @import("std");

pub fn main() void {
    const x: i32 = 20;
    const y: i32 = 22;
    const z: i32 = x + y;
    std.debug.assert(z == 42);
    std.debug.print("Hello from isolated sysroot (Zig)!\n", .{});
    std.debug.print("z = {}\n", .{z});
    // const bad: u32 = "not a number";
}

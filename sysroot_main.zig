// File: sysroot_main.zig
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 reeloc10

const std = @import("std");

pub fn main() void {
    std.debug.print("Hello from isolated sysroot (Zig)!\n", .{});
    // const bad: u32 = "not a number";
}

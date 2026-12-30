const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const abi = b.dependency("abitype", .{ .target = target, .optimize = optimize });
    const lib = b.addModule("tevm_contract", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "abitype", .module = abi.module("abitype") }},
    });
    const tests = b.addTest(.{ .root_module = lib });
    b.step("test", "Check action selection and allocation failures").dependOn(&b.addRunArtifact(tests).step);
    b.step("check", "Type-check tests for the target").dependOn(&tests.step);
    const demo = program(b, "contract-example", "examples/read.zig", lib);
    b.step("example", "Plan a read from a token contract").dependOn(&b.addRunArtifact(demo).step);
    b.installArtifact(demo);
    const fixture = program(b, "contract-fixture", "tests/fixture.zig", lib);
    b.step("fixture", "Build the JSON comparison driver").dependOn(&b.addInstallArtifact(fixture, .{}).step);
}

fn program(b: *std.Build, name: []const u8, path: []const u8, lib: *std.Build.Module) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = lib.resolved_target,
            .optimize = lib.optimize,
            .imports = &.{.{ .name = "tevm_contract", .module = lib }},
        }),
    });
}

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // Import name stays "zla" so zjolt source (`@import("zla")`) is untouched; the
    // package is now caliper 0.3.0, whose module is also named "caliper". Forward
    // target+optimize so that when zjolt is built as a dependency of a consumer that
    // ALSO depends on this exact caliper rev (grim-loot's `.caliper`), both resolve caliper
    // with identical args and dedup to one module (no "caliper"/"caliper0" clash).
    const caliper_dep = b.dependency("caliper", .{ .target = target, .optimize = optimize });
    const mod = b.addModule("jolt", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{
            .{ .name = "zla", .module = caliper_dep.module("caliper") },
        },
        .target = target,
        .optimize = optimize,
    });

    //const exe = b.addExecutable(.{
    //    .name = "jolt",
    //    .root_module = b.createModule(.{
    //        .root_source_file = b.path("src/main.zig"),
    //        .target = target,
    //        .optimize = optimize,
    //        .imports = &.{
    //            .{ .name = "jolt", .module = mod },
    //        },
    //    }),
    //});

    //b.installArtifact(exe);
    //const run_step = b.step("run", "Run the app");
    //const run_cmd = b.addRunArtifact(exe);
    //run_step.dependOn(&run_cmd.step);
    //run_cmd.step.dependOn(b.getInstallStep());
    //if (b.args) |args| {
    //    run_cmd.addArgs(args);
    //}
    const mod_tests = b.addTest(.{
        .root_module = mod,
    });
    const run_mod_tests = b.addRunArtifact(mod_tests);
    const exe_tests = b.addTest(.{
        .root_module = mod,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_mod_tests.step);
    test_step.dependOn(&run_exe_tests.step);

}

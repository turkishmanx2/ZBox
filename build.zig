const std = @import("std");

fn addZbox(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    static: bool,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    // Mandatory C component: compile our C sources with Zig's bundled clang.
    mod.addIncludePath(b.path("include"));
    mod.addCSourceFile(.{ .file = b.path("csrc/zbox_c.c"), .flags = &.{"-std=c11"} });
    mod.addCSourceFile(.{ .file = b.path("csrc/applets_c.c"), .flags = &.{"-std=c11"} });

    const exe = b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });

    if (static) exe.linkage = .static;
    return exe;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // -Dstatic : produce a fully statically linked binary.
    // glibc targets require dynamic linking when cross-compiling; for a static
    // glibc binary build natively (no -Dtarget). musl targets are static.
    const static = b.option(bool, "static", "Link the resulting binary statically") orelse false;

    const exe = addZbox(b, "zbox", target, optimize, static);
    b.installArtifact(exe);

    // `zig build run -- <args>`
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    const run_step = b.step("run", "Build and run zbox");
    run_step.dependOn(&run_cmd.step);

    // `zig build test`
    const unit_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    // `zig build static` : build fully static binaries for BOTH libcs.
    const static_step = b.step("static", "Build static binaries (glibc + musl)");
    const static_optimize = std.builtin.OptimizeMode.ReleaseSafe;

    // glibc: native target (uses system libc.a); static linkage.
    // (Explicit cross `*-linux-gnu` + static is rejected by Zig; build natively.)
    const native_target = b.resolveTargetQuery(.{});
    const gnu_exe = addZbox(b, "zbox-glibc-static", native_target, static_optimize, true);
    const gnu_install = b.addInstallArtifact(gnu_exe, .{});
    static_step.dependOn(&gnu_install.step);

    // musl: Zig-bundled musl; static by default.
    const musl_target = b.resolveTargetQuery(.{
        .cpu_arch = target.result.cpu.arch,
        .os_tag = .linux,
        .abi = .musl,
    });
    const musl_exe = addZbox(b, "zbox-musl-static", musl_target, static_optimize, true);
    const musl_install = b.addInstallArtifact(musl_exe, .{});
    static_step.dependOn(&musl_install.step);
}

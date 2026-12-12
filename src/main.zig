// main.zig - ZBox entry point and applet dispatch.
//
// ZBox is a BusyBox/Toybox-style multicall binary:
//   * invoked as `zbox <applet> [args...]`
//   * invoked as `zbox-<applet> [args...]`
//   * invoked through a symlink named `<applet>`
//   * `zbox --list`, `zbox --help`, `zbox --version`
//
// Applets are implemented in Zig and/or C (see src/applets.zig, csrc/).
const std = @import("std");
const sys = @import("sys.zig");
const u = @import("util.zig");
const applets_mod = @import("applets.zig");

const Applet = applets_mod.Applet;

pub fn main(minimal: std.process.Init.Minimal) u8 {
    const alloc = std.heap.c_allocator;

    // collect args (each is NUL-terminated by the OS)
    var list = std.ArrayList([:0]const u8).empty;
    defer list.deinit(alloc);
    {
        var it = std.process.Args.Iterator.init(minimal.args);
        while (it.next()) |a| list.append(alloc, a) catch return 1;
    }
    const argv = list.items;

    const argv0: []const u8 = if (argv.len > 0) argv[0] else "zbox";
    const prog_base = u.baseName(argv0);

    var applet_name: []const u8 = undefined;
    var applet_args: []const [:0]const u8 = undefined;

    const is_multicall_name = std.mem.eql(u8, prog_base, "zbox") or std.mem.eql(u8, prog_base, "busybox") or std.mem.eql(u8, prog_base, "toybox");

    if (!is_multicall_name and applets_mod.findApplet(prog_base) != null) {
        // invoked via symlink named after applet
        applet_name = prog_base;
        applet_args = argv;
    } else if (std.mem.startsWith(u8, prog_base, "zbox-") and applets_mod.findApplet(prog_base[5..]) != null) {
        // invoked as `zbox-<applet>`
        applet_name = prog_base[5..];
        applet_args = argv; // keep full argv; applet uses args[1..]
    } else {
        // `zbox <applet> ...`
        if (argv.len < 2) {
            printUsage(alloc, prog_base);
            return if (argv.len < 2) 1 else 0;
        }
        const first = argv[1];
        // zbox-level options
        if (isOpt(first, "--list") or isOpt(first, "list")) {
            listApplets();
            return 0;
        }
        if (isOpt(first, "--help") or isOpt(first, "-h") or isOpt(first, "help")) {
            printUsage(alloc, prog_base);
            return 0;
        }
        if (isOpt(first, "--version") or isOpt(first, "-v") or isOpt(first, "version")) {
            u.outf("ZBox {s}\n", .{sys.version()});
            return 0;
        }
        if (isOpt(first, "--install")) {
            const dir = if (argv.len >= 3) argv[2] else "zbox-applets";
            return installSymlinks(alloc, dir);
        }

        var name = u.baseName(first);
        if (std.mem.startsWith(u8, name, "zbox-")) name = name[5..];

        applet_name = name;
        // applet args: argv[1..], with argv0 replaced by applet name.
        // We build a fresh slice where element 0 is applet name.
        applet_args = buildAppletArgs(alloc, name, argv[2..]);
    }

    // dispatch
    const applet = applets_mod.findApplet(applet_name) orelse {
        u.errf("zbox: applet not found: {s}\n", .{applet_name});
        u.err("Try 'zbox --list'.\n");
        return 127;
    };

    switch (applet.kind) {
        .zig => {
            const f = applet.func_zig.?;
            return f(applet_args, alloc);
        },
        .c => {
            const f = applet.func_c.?;
            return callCApplet(alloc, f, applet_args);
        },
    }
}

fn isOpt(a: []const u8, opt: []const u8) bool {
    return std.mem.eql(u8, a, opt);
}

fn buildAppletArgs(alloc: std.mem.Allocator, name: []const u8, rest: []const [:0]const u8) []const [:0]const u8 {
    var out = alloc.alloc([:0]const u8, rest.len + 1) catch return rest;
    // element 0: applet name as NUL-terminated string
    const zname = alloc.dupeSentinel(u8, name, 0) catch return rest;
    out[0] = zname;
    var i: usize = 0;
    while (i < rest.len) : (i += 1) out[i + 1] = rest[i];
    return out;
}

fn callCApplet(alloc: std.mem.Allocator, f: applets_mod.CAppletFn, args: []const [:0]const u8) u8 {
    var cargv = alloc.alloc(?[*:0]u8, args.len + 1) catch return 1;
    defer alloc.free(cargv);
    var i: usize = 0;
    while (i < args.len) : (i += 1) cargv[i] = @constCast(args[i].ptr);
    cargv[args.len] = null;
    const argc: c_int = @intCast(args.len);
    const rc = f(argc, @ptrCast(cargv.ptr));
    return if (rc < 0) 1 else @intCast(@as(c_uint, @intCast(rc)) & 0xff);
}

fn printUsage(alloc: std.mem.Allocator, prog: []const u8) void {
    _ = alloc;
    u.outf("ZBox {s} - BusyBox/Toybox-style multicall toolkit (Zig + C)\n", .{sys.version()});
    u.out("\nUsage:\n");
    u.outf("  {s} <applet> [args...]\n", .{prog});
    u.outf("  {s} --list          list applets\n", .{prog});
    u.outf("  {s} --help          show this help\n", .{prog});
    u.outf("  {s} --version       show version\n", .{prog});
    u.out("\nApplets:\n");
    listApplets();
}

fn listApplets() void {
    // column-ish listing, sorted by name
    var names: [256][]const u8 = undefined;
    var n: usize = 0;
    for (applets_mod.applets) |a| {
        if (n < names.len) {
            names[n] = a.name;
            n += 1;
        }
    }
    std.mem.sort([]const u8, names[0..n], {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lt);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        u.out(names[i]);
        u.out(if ((i + 1) % 6 == 0) "\n" else " ");
    }
    if (n % 6 != 0) u.out("\n");
}

test "applet registry sanity" {
    const std_testing = std.testing;
    try std_testing.expect(applets_mod.findApplet("echo") != null);
    try std_testing.expect(applets_mod.findApplet("true") != null);
    try std_testing.expect(applets_mod.findApplet("definitely-not-an-applet") == null);
    try std_testing.expect(applets_mod.findApplet("[") != null);
}

test "glob matching" {
    const std_testing = std.testing;
    try std_testing.expect(u.globMatch("*.zig", "main.zig"));
    try std_testing.expect(!u.globMatch("*.zig", "main.c"));
    try std_testing.expect(u.globMatch("a?c", "abc"));
    try std_testing.expect(u.globMatch("[a-z]", "m"));
    try std_testing.expect(!u.globMatch("[!a-z]", "m"));
}

fn installSymlinks(alloc: std.mem.Allocator, dir: []const u8) u8 {
    // resolve our own path
    var selfbuf: [sys.PATH_MAX]u8 = undefined;
    const selfn = sys.readlink("/proc/self/exe", &selfbuf, selfbuf.len);
    const selfpath: []const u8 = if (selfn > 0) selfbuf[0..@intCast(selfn)] else "zbox";

    // mkdir -p dir
    const zdir = sys.z(alloc, dir) orelse return 1;
    defer alloc.free(zdir);
    _ = sys.mkdir(zdir, 0o755);

    var count: usize = 0;
    var rc: u8 = 0;
    // symlink for every applet + zbox itself
    const names = blk: {
        var list = alloc.alloc([]const u8, applets_mod.applets.len + 1) catch return 1;
        for (applets_mod.applets, 0..) |a, i| list[i] = a.name;
        list[applets_mod.applets.len] = "zbox";
        break :blk list;
    };
    defer alloc.free(names);

    const zself = sys.z(alloc, selfpath) orelse return 1;
    defer alloc.free(zself);

    for (names) |name| {
        const linkpath = u.pathJoin(alloc, dir, name) orelse continue;
        defer alloc.free(linkpath);
        const zlink = sys.z(alloc, linkpath) orelse continue;
        defer alloc.free(zlink);
        if (sys.statPath(alloc, linkpath, false)) |st| {
            // Replace old symlinks only; never unlink regular files,
            // directories, sockets, FIFOs, or device nodes in a bin directory.
            if (!sys.isLnk(st.mode)) {
                u.errf("zbox: {s}: not replacing existing non-symlink\n", .{linkpath});
                rc = 1;
                continue;
            }
            _ = sys.unlink(zlink);
        }
        if (sys.symlink(zself, zlink) == 0) count += 1 else rc = 1;
    }
    u.outf("installed {d} symlinks in {s} -> {s}\n", .{ count, dir, selfpath });
    return rc;
}

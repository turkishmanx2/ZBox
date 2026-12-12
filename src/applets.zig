// applets.zig - all Zig applets + applet registry.
const std = @import("std");
const sys = @import("sys.zig");
const u = @import("util.zig");

const Allocator = std.mem.Allocator;
const Args = []const [:0]const u8;

pub const AppletFn = *const fn (args: Args, alloc: Allocator) u8;
pub const CAppletFn = *const fn (argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;

pub const Kind = enum { zig, c };

pub const Applet = struct {
    name: []const u8,
    kind: Kind = .zig,
    func_zig: ?AppletFn = null,
    func_c: ?CAppletFn = null,
    help: []const u8 = "",
};

// ============================ C applets ============================
extern fn zbox_applet_true(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_false(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_yes(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_sleep(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_basename(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_dirname(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_uname(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_hostname(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_whoami(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_date(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;
extern fn zbox_applet_printenv(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int;

// ============================ echo ============================
fn appletEcho(args: Args, alloc: Allocator) u8 {
    _ = alloc;
    var no_newline = false;
    var interpret = false;
    var first: usize = 1;
    while (first < args.len) : (first += 1) {
        const a = args[first];
        if (std.mem.eql(u8, a, "-n")) {
            no_newline = true;
        } else if (std.mem.eql(u8, a, "-e")) {
            interpret = true;
        } else if (std.mem.eql(u8, a, "-E")) {
            interpret = false;
        } else if (std.mem.eql(u8, a, "--")) {
            first += 1;
            break;
        } else break;
    }

    var buf = std.ArrayList(u8).empty;
    defer buf.deinit(std.heap.c_allocator);
    var i = first;
    while (i < args.len) : (i += 1) {
        if (i != first) buf.append(std.heap.c_allocator, ' ') catch {};
        const s = args[i];
        if (interpret) {
            appendEscapes(&buf, s);
        } else {
            buf.appendSlice(std.heap.c_allocator, s) catch {};
        }
    }
    if (!no_newline) buf.append(std.heap.c_allocator, '\n') catch {};
    u.out(buf.items);
    return 0;
}

fn appendEscapes(buf: *std.ArrayList(u8), s: []const u8) void {
    const alloc = std.heap.c_allocator;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] != '\\' or i + 1 >= s.len) {
            buf.append(alloc, s[i]) catch {};
            continue;
        }
        i += 1;
        const c = s[i];
        switch (c) {
            'n' => buf.append(alloc, '\n') catch {},
            't' => buf.append(alloc, '\t') catch {},
            'r' => buf.append(alloc, '\r') catch {},
            'a' => buf.append(alloc, 0x07) catch {},
            'b' => buf.append(alloc, 0x08) catch {},
            'f' => buf.append(alloc, 0x0C) catch {},
            'v' => buf.append(alloc, 0x0B) catch {},
            '\\' => buf.append(alloc, '\\') catch {},
            '0' => buf.append(alloc, 0) catch {},
            'c' => return, // stop output
            else => {
                buf.append(alloc, '\\') catch {};
                buf.append(alloc, c) catch {};
            },
        }
    }
}

// ============================ printf ============================
fn appletPrintf(args: Args, alloc: Allocator) u8 {
    _ = alloc;
    if (args.len < 2) return 0;
    const fmt = args[1];
    const fargs = args[2..];
    var argi: usize = 0;

    var buf = std.ArrayList(u8).empty;
    defer buf.deinit(std.heap.c_allocator);
    const a = std.heap.c_allocator;

    // Repeat the format while arguments remain (POSIX printf behavior).
    while (true) {
        const start_argi = argi;
        printfOnce(&buf, a, fmt, fargs, &argi);
        // if no args were consumed, stop after one pass to avoid infinite loop
        if (argi == start_argi) break;
        // stop when we've consumed everything and format had no more conversions
        if (argi >= fargs.len) break;
    }
    u.out(buf.items);
    return 0;
}

fn printfUint(arg: []const u8) u64 {
    if (u.parseUint(arg)) |v| return v;
    // Match conventional printf integer conversion: negative values are
    // interpreted modulo 2^64 for unsigned output. Never panic on @intCast.
    if (u.parseInt(arg)) |v| {
        if (v < 0) return @bitCast(v);
    }
    return 0;
}

fn nextArg(fargs: Args, argi: *usize) []const u8 {
    if (argi.* >= fargs.len) return "";
    const s = fargs[argi.*];
    argi.* += 1;
    return s;
}

fn printfOnce(buf: *std.ArrayList(u8), alloc: Allocator, fmt: []const u8, fargs: Args, argi: *usize) void {
    var i: usize = 0;
    while (i < fmt.len) : (i += 1) {
        const ch = fmt[i];
        if (ch == '\\' and i + 1 < fmt.len) {
            i += 1;
            switch (fmt[i]) {
                'n' => buf.append(alloc, '\n') catch {},
                't' => buf.append(alloc, '\t') catch {},
                'r' => buf.append(alloc, '\r') catch {},
                'a' => buf.append(alloc, 0x07) catch {},
                'b' => buf.append(alloc, 0x08) catch {},
                'f' => buf.append(alloc, 0x0C) catch {},
                'v' => buf.append(alloc, 0x0B) catch {},
                '\\' => buf.append(alloc, '\\') catch {},
                '0' => buf.append(alloc, 0) catch {},
                else => buf.append(alloc, fmt[i]) catch {},
            }
            continue;
        }
        if (ch != '%') {
            buf.append(alloc, ch) catch {};
            continue;
        }
        i += 1;
        if (i >= fmt.len) break;
        if (fmt[i] == '%') {
            buf.append(alloc, '%') catch {};
            continue;
        }
        // skip flags/width/precision (basic support, parsed but mostly ignored)
        while (i < fmt.len and (std.mem.indexOfScalar(u8, "-+ #0", fmt[i]) != null)) i += 1;
        // width
        while (i < fmt.len and std.ascii.isDigit(fmt[i])) i += 1;
        // precision
        if (i < fmt.len and fmt[i] == '.') {
            i += 1;
            while (i < fmt.len and std.ascii.isDigit(fmt[i])) i += 1;
        }
        if (i >= fmt.len) break;
        const conv = fmt[i];
        const arg = nextArg(fargs, argi);
        var tmp: [128]u8 = undefined;
        switch (conv) {
            's' => buf.appendSlice(alloc, arg) catch {},
            'b' => appendEscapes(buf, arg),
            'c' => buf.append(alloc, if (arg.len > 0) arg[0] else 0) catch {},
            'd', 'i' => {
                const v = u.parseInt(arg) orelse 0;
                const s = std.fmt.bufPrint(&tmp, "{d}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            'u' => {
                const v = printfUint(arg);
                const s = std.fmt.bufPrint(&tmp, "{d}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            'x' => {
                const v = printfUint(arg);
                const s = std.fmt.bufPrint(&tmp, "{x}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            'X' => {
                const v = printfUint(arg);
                const s = std.fmt.bufPrint(&tmp, "{X}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            'o' => {
                const v = printfUint(arg);
                const s = std.fmt.bufPrint(&tmp, "{o}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            'f', 'F', 'e', 'E', 'g', 'G' => {
                const v = std.fmt.parseFloat(f64, arg) catch 0;
                const s = std.fmt.bufPrint(&tmp, "{d}", .{v}) catch "";
                buf.appendSlice(alloc, s) catch {};
            },
            else => {
                buf.append(alloc, '%') catch {};
                buf.append(alloc, conv) catch {};
            },
        }
    }
}

// ============================ pwd ============================
fn appletPwd(args: Args, alloc: Allocator) u8 {
    _ = args;
    _ = alloc;
    var buf: [sys.PATH_MAX]u8 = undefined;
    if (sys.getcwd(&buf, buf.len)) |p| {
        u.out(std.mem.span(p));
        u.out("\n");
        return 0;
    }
    return 1;
}

// ============================ cat ============================
fn appletCat(args: Args, alloc: Allocator) u8 {
    var number = false;
    var first: usize = 1;
    while (first < args.len) : (first += 1) {
        const a = args[first];
        if (std.mem.eql(u8, a, "-n")) number = true else if (std.mem.eql(u8, a, "--")) {
            first += 1;
            break;
        } else break;
    }

    var rc: u8 = 0;
    if (first >= args.len) {
        catStream(alloc, "-", number, null) catch {};
        return 0;
    }
    var lineno: usize = 1;
    var i = first;
    while (i < args.len) : (i += 1) {
        catStream(alloc, args[i], number, &lineno) catch {
            u.failPath("cat", args[i], "cannot open");
            rc = 1;
        };
    }
    return rc;
}

fn catStream(alloc: Allocator, path: []const u8, number: bool, lineno: ?*usize) !void {
    const data = u.readFile(alloc, path) orelse return error.OpenFailed;
    defer alloc.free(data);
    if (!number) {
        u.out(data);
        return;
    }
    // number lines
    var start: usize = 0;
    var n: usize = if (lineno) |p| p.* else 1;
    var pos: usize = 0;
    while (pos <= data.len) {
        const nl = std.mem.indexOfScalarPos(u8, data, pos, '\n');
        const line_end = nl orelse data.len;
        if (pos == data.len and nl == null and line_end == start and pos == start) break;
        // emit
        var nbuf: [16]u8 = undefined;
        u.out(u.padInt(&nbuf, @intCast(n), 6, false));
        u.out("\t");
        u.out(data[pos..line_end]);
        u.out("\n");
        n += 1;
        if (nl == null) break;
        pos = line_end + 1;
        start = pos;
    }
    if (lineno) |p| p.* = n;
}

// ============================ ls ============================
const LsOpts = struct {
    all: bool = false,
    long: bool = false,
    one: bool = false,
    recursive: bool = false,
};

fn appletLs(args: Args, alloc: Allocator) u8 {
    var opts = LsOpts{};
    var paths = std.ArrayList([]const u8).empty;
    defer paths.deinit(alloc);

    var i: usize = 1;
    var no_more_flags = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more_flags and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) {
                no_more_flags = true;
            } else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) {
                    switch (a[j]) {
                        'a' => opts.all = true,
                        'l' => opts.long = true,
                        '1' => opts.one = true,
                        'R' => opts.recursive = true,
                        else => {},
                    }
                }
            }
        } else {
            paths.append(alloc, a) catch {};
        }
    }
    if (paths.items.len == 0) paths.append(alloc, ".") catch {};

    var rc: u8 = 0;
    const multiple = paths.items.len > 1;
    for (paths.items, 0..) |p, idx| {
        if (multiple and !opts.recursive) {
            if (idx != 0) u.out("\n");
            u.outf("{s}:\n", .{p});
        }
        lsPath(alloc, p, &opts, p) catch {
            u.failPath("ls", p, "cannot access");
            rc = 1;
        };
    }
    return rc;
}

fn lsPath(alloc: Allocator, path: []const u8, opts: *const LsOpts, display_root: []const u8) !void {
    if (opts.recursive) {
        const lstat_path = trimTrailingSlashes(path);
        if (sys.statPath(alloc, lstat_path, false)) |st_lnk| {
            if (sys.isLnk(st_lnk.mode)) {
                const name = u.baseName(lstat_path);
                printEntry(alloc, name, lstat_path, &st_lnk, opts);
                return;
            }
        }
    }
    const st = sys.statPath(alloc, path, true) orelse return error.StatFailed;
    if (!sys.isDir(st.mode)) {
        printEntry(alloc, display_root, path, &st, opts);
        return;
    }
    // directory
    const names = sys.listDir(alloc, path) orelse return error.OpenFailed;
    defer sys.freeNames(alloc, names);

    // filter dotfiles
    var visible = std.ArrayList([]const u8).empty;
    defer visible.deinit(alloc);
    for (names) |nm| {
        if (!opts.all and nm.len > 0 and nm[0] == '.') continue;
        visible.append(alloc, nm) catch {};
    }
    std.mem.sort([]const u8, visible.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lt);

    for (visible.items) |nm| {
        const full = u.pathJoin(alloc, path, nm) orelse continue;
        defer alloc.free(full);
        const cst = sys.statPath(alloc, full, false) orelse sys.statPath(alloc, full, true) orelse continue;
        printEntry(alloc, nm, full, &cst, opts);
    }

    if (opts.recursive) {
        for (visible.items) |nm| {
            const full = u.pathJoin(alloc, path, nm) orelse continue;
            defer alloc.free(full);
            // Do not follow symlinks (including symlinked directories) while
            // recursing. This avoids escaping the root and directory cycles.
            const cst = sys.statPath(alloc, full, false) orelse continue;
            if (sys.isDir(cst.mode)) {
                u.outf("\n{s}:\n", .{full});
                lsPath(alloc, full, opts, full) catch {};
            }
        }
    }
}

fn printEntry(alloc: Allocator, name: []const u8, full: []const u8, st: *const sys.ZBoxStat, opts: *const LsOpts) void {
    if (!opts.long) {
        u.out(name);
        u.out("\n");
        return;
    }
    // long format
    var modebuf: [10]u8 = undefined;
    const modestr = formatMode(st.mode, &modebuf);
    var timebuf: [64]u8 = undefined;
    const timestr = formatEpoch(st.mtime_sec, &timebuf);

    var userbuf: [256]u8 = undefined;
    const user = blk: {
        if (sys.userName(alloc, st.uid)) |nm| {
            defer alloc.free(nm);
            const cp = std.fmt.bufPrint(&userbuf, "{s}", .{nm}) catch break :blk userbuf[0..0];
            break :blk cp;
        }
        break :blk std.fmt.bufPrint(&userbuf, "{d}", .{st.uid}) catch userbuf[0..0];
    };
    var groupbuf: [64]u8 = undefined;
    const group = std.fmt.bufPrint(&groupbuf, "{d}", .{st.gid}) catch groupbuf[0..0];

    _ = full;
    var nlinkbuf: [16]u8 = undefined;
    var sizebuf: [24]u8 = undefined;
    var userbuf2: [256]u8 = undefined;
    var groupbuf2: [256]u8 = undefined;
    const nlink_s = u.padInt(&nlinkbuf, @intCast(st.nlink), 3, false);
    const size_s = u.padInt(&sizebuf, st.size, 8, false);
    const user_s = u.padRight(&userbuf2, user, 8);
    const group_s = u.padRight(&groupbuf2, group, 8);
    u.outf("{s} {s} {s} {s} {s} {s} {s}\n", .{
        modestr, nlink_s, user_s, group_s, size_s, timestr, name,
    });
}

pub fn formatMode(mode: u32, buf: *[10]u8) []const u8 {
    // type char
    buf[0] = switch (sys.modeType(mode)) {
        sys.S_IFDIR => 'd',
        sys.S_IFLNK => 'l',
        sys.S_IFCHR => 'c',
        sys.S_IFBLK => 'b',
        sys.S_IFIFO => 'p',
        sys.S_IFSOCK => 's',
        else => '-',
    };
    const perms = [_]u8{ 'r', 'w', 'x' };
    var bit: u32 = 8; // start at owner-read bit position 8
    var idx: usize = 1;
    while (idx <= 9) : (idx += 1) {
        const on = (mode & (@as(u32, 1) << @intCast(bit))) != 0;
        buf[idx] = if (on) perms[(idx - 1) % 3] else '-';
        if (bit == 0) bit = 0 else bit -= 1;
    }
    // special bits (setuid/setgid/sticky) simplified
    if (mode & 0o4000 != 0) buf[3] = if (buf[3] == 'x') 's' else 'S';
    if (mode & 0o2000 != 0) buf[6] = if (buf[6] == 'x') 's' else 'S';
    if (mode & 0o1000 != 0) buf[9] = if (buf[9] == 'x') 't' else 'T';
    return buf[0..10];
}

// civil-from-days (Howard Hinnant) + simple formatting
pub fn formatEpoch(secs: i64, buf: []u8) []const u8 {
    const days = @divFloor(secs, 86400);
    const secs_of_day = secs - days * 86400;
    const hour = @divFloor(secs_of_day, 3600);
    const min = @divFloor(@mod(secs_of_day, 3600), 60);
    // civil
    const zz = days + 719468;
    const era = @divFloor(zz, 146097);
    const doe = zz - era * 146097; // [0, 146096]
    const yoe = @divFloor(doe - @divFloor(doe, 1460) + @divFloor(doe, 36524) - @divFloor(doe, 146096), 365);
    var year = yoe + era * 400;
    const doy = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp = @divFloor(5 * doy + 2, 153);
    const day = doy - @divFloor(153 * mp + 2, 5) + 1;
    const month = if (mp < 10) mp + 3 else mp - 9;
    if (month <= 2) year += 1;

    var ybuf: [16]u8 = undefined;
    var mobuf: [8]u8 = undefined;
    var dbuf: [8]u8 = undefined;
    var hbuf: [8]u8 = undefined;
    var minbuf: [8]u8 = undefined;
    const ys = u.padInt(&ybuf, year, 4, true);
    const mos = u.padInt(&mobuf, month, 2, true);
    const ds = u.padInt(&dbuf, day, 2, true);
    const hs = u.padInt(&hbuf, hour, 2, true);
    const mis = u.padInt(&minbuf, min, 2, true);

    var oi: usize = 0;
    const pieces = [_][]const u8{ ys, "-", mos, "-", ds, " ", hs, ":", mis };
    for (pieces) |p| {
        var k: usize = 0;
        while (k < p.len and oi < buf.len) : (k += 1) {
            buf[oi] = p[k];
            oi += 1;
        }
    }
    return buf[0..oi];
}

// ============================ cp ============================
const CpOpts = struct { recursive: bool = false, force: bool = false, verbose: bool = false };

fn appletCp(args: Args, alloc: Allocator) u8 {
    var opts = CpOpts{};
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) no_more = true else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) switch (a[j]) {
                    'r', 'R' => opts.recursive = true,
                    'f' => opts.force = true,
                    'v' => opts.verbose = true,
                    else => {},
                };
            }
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len < 2) {
        u.err("cp: missing destination file operand\n");
        return 1;
    }
    const dest = operands.items[operands.items.len - 1];
    const sources = operands.items[0 .. operands.items.len - 1];

    // is dest an existing directory?
    var dest_is_dir = false;
    if (sys.statPath(alloc, dest, true)) |dst| dest_is_dir = sys.isDir(dst.mode);

    var rc: u8 = 0;
    for (sources) |src| {
        var target = dest;
        var owned: ?[]const u8 = null;
        if (dest_is_dir) {
            owned = u.pathJoin(alloc, dest, u.baseName(src));
            target = owned.?;
        }
        defer if (owned) |o| alloc.free(o);
        if (!cpOne(alloc, src, target, &opts)) rc = 1;
    }
    return rc;
}

fn cpOne(alloc: Allocator, src: []const u8, dest: []const u8, opts: *const CpOpts) bool {
    const src_stat_path = if (opts.recursive) trimTrailingSlashes(src) else src;
    const st = sys.statPath(alloc, src_stat_path, !opts.recursive) orelse {
        u.failPath("cp", src, "cannot stat");
        return false;
    };

    if (std.mem.eql(u8, src, dest)) {
        u.failPath("cp", src, "source and destination are the same file");
        return false;
    }

    // Recursive copies preserve symlinks instead of following links outside
    // the source tree or recursing into symlinked directories.
    if (sys.isLnk(st.mode)) return cpSymlink(alloc, src_stat_path, dest, opts.force, opts.verbose);

    if (sys.isDir(st.mode)) {
        if (!opts.recursive) {
            u.failPath("cp", src, "omitting directory (use -r)");
            return false;
        }
        if (destinationInsideSource(alloc, src, dest)) {
            u.failPath("cp", src, "cannot copy a directory into itself");
            return false;
        }
        // Snapshot first; never let newly-created destination entries feed recursion.
        const names = sys.listDir(alloc, src) orelse {
            u.failPath("cp", src, "cannot read directory");
            return false;
        };
        defer sys.freeNames(alloc, names);
        // create dest dir
        const zdest = sys.z(alloc, dest) orelse return false;
        defer alloc.free(zdest);
        _ = sys.mkdir(zdest, st.mode & 0o7777);
        var ok = true;
        for (names) |nm| {
            const child_src = u.pathJoin(alloc, src, nm) orelse continue;
            defer alloc.free(child_src);
            const child_dst = u.pathJoin(alloc, dest, nm) orelse continue;
            defer alloc.free(child_dst);
            if (!cpOne(alloc, child_src, child_dst, opts)) ok = false;
        }
        return ok;
    }

    if (!sys.isReg(st.mode)) {
        u.failPath("cp", src, "not a regular file, directory, or symlink");
        return false;
    }

    // Never truncate an alias of the source (same inode, hardlink, symlink).
    if (destAliasesSource(alloc, dest, st)) {
        u.failPath("cp", src, "source and destination are the same file");
        return false;
    }

    if (!sys.copyFile(alloc, src, dest)) {
        if (opts.force and !destAliasesSource(alloc, dest, st)) {
            // Try removing an existing destination and retry once. Source
            // aliasing is checked first; invalid source contents are not a
            // reason to delete an existing output.
            if (u.readFile(alloc, src)) |src_probe| {
                alloc.free(src_probe);
                if (sys.z(alloc, dest)) |zd| {
                    _ = sys.unlink(zd);
                    alloc.free(zd);
                }
                if (sys.copyFile(alloc, src, dest)) {
                    if (opts.verbose) u.outf("'{s}' -> '{s}'\n", .{ src, dest });
                    return true;
                }
            }
        }
        u.failPath("cp", src, "cannot copy");
        return false;
    }
    if (opts.verbose) u.outf("'{s}' -> '{s}'\n", .{ src, dest });
    return true;
}

fn trimTrailingSlashes(path: []const u8) []const u8 {
    var trimmed = path;
    while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') trimmed = trimmed[0 .. trimmed.len - 1];
    return trimmed;
}

fn statAliasesSource(st: *const sys.ZBoxStat, other: *const sys.ZBoxStat) bool {
    return st.dev == other.dev and st.ino == other.ino;
}

fn destAliasesSource(alloc: Allocator, dest: []const u8, src_st: sys.ZBoxStat) bool {
    if (sys.statPath(alloc, dest, true)) |dst| {
        if (statAliasesSource(&src_st, &dst)) return true;
    }
    if (sys.statPath(alloc, dest, false)) |dst| {
        if (statAliasesSource(&src_st, &dst)) return true;
    }
    return false;
}

fn cpSymlink(alloc: Allocator, src: []const u8, dest: []const u8, force: bool, verbose: bool) bool {
    if (std.mem.eql(u8, src, dest)) {
        u.failPath("cp", src, "source and destination are the same file");
        return false;
    }

    const zsrc = sys.z(alloc, src) orelse return false;
    defer alloc.free(zsrc);
    var linkbuf: [sys.PATH_MAX]u8 = undefined;
    const n = sys.readlink(zsrc, &linkbuf, linkbuf.len);
    if (n < 0 or @as(usize, @intCast(n)) >= linkbuf.len) {
        u.failPath("cp", src, "cannot read symlink");
        return false;
    }
    const ztarget = sys.z(alloc, linkbuf[0..@intCast(n)]) orelse return false;
    defer alloc.free(ztarget);
    const zdest = sys.z(alloc, dest) orelse return false;
    defer alloc.free(zdest);

    if (sys.statPath(alloc, dest, false) != null) {
        if (!force) {
            u.failPath("cp", src, "cannot copy");
            return false;
        }
        // Do not unlink the source when invoked as `cp -r link link`.
        if (sys.statPath(alloc, src, false)) |src_st| {
            if (sys.statPath(alloc, dest, false)) |dst_st| {
                if (statAliasesSource(&src_st, &dst_st)) {
                    u.failPath("cp", src, "source and destination are the same file");
                    return false;
                }
            }
        }
        _ = sys.unlink(zdest);
    }

    if (sys.symlink(ztarget, zdest) != 0) {
        u.failPath("cp", src, "cannot copy symlink");
        return false;
    }
    if (verbose) u.outf("'{s}' -> '{s}'\n", .{ src, dest });
    return true;
}

/// Return true when `target` is `root` or lies beneath `root`. Both paths are
/// canonicalized as far as possible without requiring the final component to
/// exist. Symlinks in existing parents are resolved by realpath(3).
fn destinationInsideSource(alloc: Allocator, root: []const u8, target: []const u8) bool {
    const root_real = canonicalPath(alloc, root) orelse return false;
    defer alloc.free(root_real);
    const target_real = canonicalPath(alloc, target) orelse return false;
    defer alloc.free(target_real);
    return pathInside(root_real, target_real);
}

fn realPathExisting(alloc: Allocator, path: []const u8) ?[]u8 {
    const zpath = sys.z(alloc, path) orelse return null;
    defer alloc.free(zpath);
    var buf: [sys.PATH_MAX]u8 = undefined;
    if (sys.realpath(zpath, &buf)) |p| {
        return alloc.dupe(u8, std.mem.span(p)) catch null;
    }
    return null;
}

fn canonicalPath(alloc: Allocator, path: []const u8) ?[]const u8 {
    if (realPathExisting(alloc, path)) |p| return p;

    // Canonicalize the existing parent, then append the final component.
    const parent_tmp = u.dirName(alloc, path);
    defer if (parent_tmp.ptr != path.ptr) alloc.free(parent_tmp);
    const base = u.baseName(path);
    if (base.len == 0) return realPathExisting(alloc, ".");
    const parent_real = realPathExisting(alloc, if (parent_tmp.len == 0) "." else parent_tmp) orelse return null;
    defer alloc.free(parent_real);
    if (std.mem.eql(u8, base, ".") or std.mem.eql(u8, base, "..")) {
        // Parent itself contains a dot component; fall back to lexical checks.
        return alloc.dupe(u8, path) catch null;
    }
    return u.pathJoin(alloc, parent_real, base) orelse null;
}

fn pathInside(root: []const u8, path: []const u8) bool {
    if (std.mem.eql(u8, root, path)) return true;
    if (root.len == 1 and root[0] == '/') return path.len > 0 and path[0] == '/';
    if (root.len == 0 or path.len <= root.len) return false;
    if (!std.mem.startsWith(u8, path, root)) return false;
    if (root[root.len - 1] == '/') return true;
    return path[root.len] == '/';
}

// ============================ mv ============================
fn appletMv(args: Args, alloc: Allocator) u8 {
    var force = false;
    var no_clobber = false;
    var verbose = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) no_more = true else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) switch (a[j]) {
                    'f' => force = true,
                    'n' => no_clobber = true,
                    'v' => verbose = true,
                    else => {},
                };
            }
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len < 2) {
        u.err("mv: missing destination file operand\n");
        return 1;
    }
    const dest = operands.items[operands.items.len - 1];
    const sources = operands.items[0 .. operands.items.len - 1];
    var dest_is_dir = false;
    if (sys.statPath(alloc, dest, true)) |dst| dest_is_dir = sys.isDir(dst.mode);

    var rc: u8 = 0;
    for (sources) |src| {
        var target = dest;
        var owned: ?[]const u8 = null;
        if (dest_is_dir) {
            owned = u.pathJoin(alloc, dest, u.baseName(src));
            target = owned.?;
        }
        defer if (owned) |o| alloc.free(o);

        if (no_clobber and !force) {
            if (sys.statPath(alloc, target, false) != null) continue;
        }

        if (!mvOne(alloc, src, target)) rc = 1 else if (verbose) u.outf("'{s}' -> '{s}'\n", .{ src, target });
    }
    return rc;
}

fn mvOne(alloc: Allocator, src: []const u8, dest: []const u8) bool {
    const zsrc = sys.z(alloc, src) orelse return false;
    defer alloc.free(zsrc);
    const zdest = sys.z(alloc, dest) orelse return false;
    defer alloc.free(zdest);

    const errno_ptr = sys.__errno_location();
    errno_ptr.* = 0;
    if (sys.rename(zsrc, zdest) == 0) return true;
    const rename_errno = errno_ptr.*;

    // Only EXDEV (cross-device link) justifies copy+remove. Every other
    // rename error must leave source and destination untouched; in particular,
    // never recursively merge into an existing non-empty destination.
    if (rename_errno != sys.EXDEV) {
        u.failPath("mv", src, "cannot move");
        return false;
    }

    // cross-filesystem fallback: copy + remove
    const st = sys.statPath(alloc, src, false) orelse {
        u.failPath("mv", src, "cannot stat");
        return false;
    };
    if (sys.isDir(st.mode)) {
        // Cross-device directory moves are conservative: require an absent
        // destination rather than merging into or replacing existing content.
        if (sys.statPath(alloc, dest, false) != null or sys.statPath(alloc, dest, true) != null) {
            u.failPath("mv", src, "cannot move over existing destination");
            return false;
        }
        var opts = CpOpts{ .recursive = true, .force = true };
        if (!cpOne(alloc, src, dest, &opts)) return false;
        if (!rmRf(alloc, src)) return false; // copy succeeded; preserve source on remove failure?
        return true;
    }
    if (sys.isLnk(st.mode)) {
        // Preserve symlinks across filesystems instead of copying their target.
        var opts = CpOpts{ .recursive = true, .force = true };
        if (!cpOne(alloc, src, dest, &opts)) return false;
        _ = sys.unlink(zsrc);
        return true;
    }
    if (!sys.isReg(st.mode)) {
        u.failPath("mv", src, "cannot move special file");
        return false;
    }
    if (!sys.copyFile(alloc, src, dest)) {
        u.failPath("mv", src, "cannot move");
        return false;
    }
    _ = sys.unlink(zsrc);
    return true;
}

// ============================ rm ============================
fn appletRm(args: Args, alloc: Allocator) u8 {
    var recursive = false;
    var force = false;
    var verbose = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) no_more = true else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) switch (a[j]) {
                    'r', 'R' => recursive = true,
                    'f' => force = true,
                    'v' => verbose = true,
                    else => {},
                };
            }
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len == 0) {
        if (!force) u.err("rm: missing operand\n");
        return if (force) 0 else 1;
    }

    var rc: u8 = 0;
    for (operands.items) |path| {
        const trimmed_path = trimTrailingSlashes(path);
        // lstat(3) follows a symlink when the user adds a trailing slash.
        // Check the link itself first so `rm -r link/` cannot erase a target.
        if (sys.statPath(alloc, trimmed_path, false)) |st_lnk| {
            if (sys.isLnk(st_lnk.mode)) {
                if (sys.z(alloc, trimmed_path)) |z| {
                    const unlink_rc = sys.unlink(z);
                    alloc.free(z);
                    if (unlink_rc == 0) {
                        if (verbose) u.outf("removed '{s}'\n", .{trimmed_path});
                    } else if (!force) rc = 1;
                } else if (!force) rc = 1;
                continue;
            }
        }

        const st = sys.statPath(alloc, path, false);
        if (st == null) {
            if (!force) {
                u.failPath("rm", path, "no such file or directory");
                rc = 1;
            }
            continue;
        }
        if (sys.isDir(st.?.mode)) {
            if (!recursive) {
                u.failPath("rm", path, "is a directory (use -r)");
                rc = 1;
                continue;
            }
            if (dangerousRecursiveRemove(alloc, path)) {
                u.failPath("rm", path, "refusing dangerous recursive removal");
                rc = 1;
                continue;
            }
            if (rmRf(alloc, path)) {
                if (verbose) u.outf("removed '{s}'\n", .{path});
            } else rc = 1;
        } else {
            const z = sys.z(alloc, path) orelse continue;
            if (sys.unlink(z) == 0) {
                if (verbose) u.outf("removed '{s}'\n", .{path});
            } else if (!force) rc = 1;
            alloc.free(z);
        }
    }
    return rc;
}

fn dangerousRecursiveRemove(alloc: Allocator, path: []const u8) bool {
    if (path.len == 0) return true;
    var trimmed = path;
    while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') trimmed = trimmed[0 .. trimmed.len - 1];

    const base = u.baseName(trimmed);
    if (std.mem.eql(u8, base, ".") or std.mem.eql(u8, base, "..")) return true;

    var only_slashes = trimmed.len > 0;
    for (trimmed) |c| {
        if (c != '/') {
            only_slashes = false;
            break;
        }
    }
    if (only_slashes) return true;

    // Refuse recursive removal of the filesystem root, including `.` when
    // invoked from `/`. realpath is checked as an additional safeguard.
    if (sys.z(alloc, trimmed)) |zpath| {
        defer alloc.free(zpath);
        var buf: [sys.PATH_MAX]u8 = undefined;
        if (sys.realpath(zpath, &buf)) |resolved| {
            if (std.mem.eql(u8, std.mem.span(resolved), "/")) return true;
        }
    }
    return false;
}

fn rmRf(alloc: Allocator, path: []const u8) bool {
    if (dangerousRecursiveRemove(alloc, path)) return false;
    const st = sys.statPath(alloc, path, false) orelse return false;
    if (sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, path) orelse return false;
        defer sys.freeNames(alloc, names);
        var ok = true;
        for (names) |nm| {
            const child = u.pathJoin(alloc, path, nm) orelse continue;
            defer alloc.free(child);
            if (!rmRf(alloc, child)) ok = false;
        }
        const z = sys.z(alloc, path) orelse return false;
        defer alloc.free(z);
        if (sys.rmdir(z) != 0) ok = false;
        return ok;
    }
    const z = sys.z(alloc, path) orelse return false;
    defer alloc.free(z);
    return sys.unlink(z) == 0;
}

// ============================ mkdir ============================
fn appletMkdir(args: Args, alloc: Allocator) u8 {
    var parents = false;
    var mode: u32 = 0o777;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-p")) parents = true else if (std.mem.eql(u8, a, "-m") and i + 1 < args.len) {
            i += 1;
            mode = u.parseOctal(args[i]) orelse mode;
        } else if (a.len > 1 and a[0] == '-') {
            // ignore unknown flags
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len == 0) {
        u.err("mkdir: missing operand\n");
        return 1;
    }
    var rc: u8 = 0;
    for (operands.items) |path| {
        if (mkdirOne(alloc, path, mode, parents)) {} else {
            u.failPath("mkdir", path, "cannot create directory");
            rc = 1;
        }
    }
    return rc;
}

fn mkdirOne(alloc: Allocator, path: []const u8, mode: u32, parents: bool) bool {
    const z = sys.z(alloc, path) orelse return false;
    defer alloc.free(z);

    if (sys.mkdir(z, mode) == 0) return true;

    if (!parents) return false;
    // check if exists as dir
    if (sys.statPath(alloc, path, true)) |st| {
        if (sys.isDir(st.mode)) return true;
    }
    // create parents
    const parent = u.dirName(alloc, path);
    defer if (parent.ptr != path.ptr) alloc.free(parent);
    if (parent.len > 0 and !std.mem.eql(u8, parent, path) and !std.mem.eql(u8, parent, ".")) {
        _ = mkdirOne(alloc, parent, mode, true);
    }
    return sys.mkdir(z, mode) == 0 or blk: {
        if (sys.statPath(alloc, path, true)) |st| break :blk sys.isDir(st.mode);
        break :blk false;
    };
}

// ============================ rmdir ============================
fn appletRmdir(args: Args, alloc: Allocator) u8 {
    var rc: u8 = 0;
    var i: usize = 1;
    var no_more = false;
    if (args.len < 2) {
        u.err("rmdir: missing operand\n");
        return 1;
    }
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and std.mem.eql(u8, a, "--")) {
            no_more = true;
            continue;
        }
        if (!no_more and a.len > 1 and a[0] == '-') continue;
        const z = sys.z(alloc, a) orelse continue;
        if (sys.rmdir(z) != 0) {
            u.failPath("rmdir", a, "failed to remove");
            rc = 1;
        }
        alloc.free(z);
    }
    return rc;
}

// ============================ touch ============================
fn appletTouch(args: Args, alloc: Allocator) u8 {
    var no_create = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-c")) no_create = true else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) {
        u.err("touch: missing file operand\n");
        return 1;
    }
    var rc: u8 = 0;
    for (operands.items) |path| {
        if (!sys.touchPath(alloc, path, !no_create, true)) {
            u.failPath("touch", path, "cannot touch");
            rc = 1;
        }
    }
    return rc;
}

// ============================ ln ============================
fn appletLn(args: Args, alloc: Allocator) u8 {
    var symbolic = false;
    var force = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                's' => symbolic = true,
                'f' => force = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len == 0) {
        u.err("ln: missing file operand\n");
        return 1;
    }
    const target = operands.items[0];
    var linkname = if (operands.items.len >= 2) operands.items[1] else u.baseName(target);
    var owned: ?[]const u8 = null;
    // if linkname is an existing directory, create inside it
    if (sys.statPath(alloc, linkname, true)) |st| {
        if (sys.isDir(st.mode)) {
            owned = u.pathJoin(alloc, linkname, u.baseName(target));
            linkname = owned.?;
        }
    }
    defer if (owned) |o| alloc.free(o);

    const ztarget = sys.z(alloc, target) orelse return 1;
    defer alloc.free(ztarget);
    const zlink = sys.z(alloc, linkname) orelse return 1;
    defer alloc.free(zlink);

    if (std.mem.eql(u8, target, linkname)) {
        u.failPath("ln", target, "source and destination are the same file");
        return 1;
    }
    if (sys.statPath(alloc, target, false)) |target_st| {
        if (sys.statPath(alloc, linkname, false)) |link_st| {
            if (statAliasesSource(&target_st, &link_st)) {
                u.failPath("ln", target, "source and destination are the same file");
                return 1;
            }
        }
    }

    if (force) _ = sys.unlink(zlink);

    const rc = if (symbolic) sys.symlink(ztarget, zlink) else sys.link(ztarget, zlink);
    if (rc != 0) {
        u.failPath("ln", target, "cannot create link");
        return 1;
    }
    return 0;
}

// ============================ readlink ============================
fn appletReadlink(args: Args, alloc: Allocator) u8 {
    var canonical = false;
    var path: ?[]const u8 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-f") or std.mem.eql(u8, a, "-m")) canonical = true else if (a.len > 1 and a[0] == '-') {} else path = a;
    }
    const p = path orelse return 1;
    const z = sys.z(alloc, p) orelse return 1;
    defer alloc.free(z);

    if (canonical) {
        var buf: [sys.PATH_MAX]u8 = undefined;
        if (sys.realpath(z, &buf)) |r| {
            u.out(std.mem.span(r));
            u.out("\n");
            return 0;
        }
        return 1;
    }

    var buf: [sys.PATH_MAX]u8 = undefined;
    const n = sys.readlink(z, &buf, buf.len);
    if (n < 0) return 1;
    u.out(buf[0..@intCast(n)]);
    u.out("\n");
    return 0;
}

// ============================ realpath ============================
fn appletRealpath(args: Args, alloc: Allocator) u8 {
    if (args.len < 2) return 1;
    var rc: u8 = 0;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const z = sys.z(alloc, args[i]) orelse continue;
        defer alloc.free(z);
        var buf: [sys.PATH_MAX]u8 = undefined;
        if (sys.realpath(z, &buf)) |r| {
            u.out(std.mem.span(r));
            u.out("\n");
        } else rc = 1;
    }
    return rc;
}

// ============================ chmod ============================
fn appletChmod(args: Args, alloc: Allocator) u8 {
    var recursive = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-R") or std.mem.eql(u8, a, "--recursive")) recursive = true else if (a.len > 1 and a[0] == '-' and !isModeArg(a)) {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len < 2) {
        u.err("chmod: missing operand\n");
        return 1;
    }
    const modespec = operands.items[0];
    var rc: u8 = 0;
    for (operands.items[1..]) |path| {
        if (!chmodOne(alloc, path, modespec, recursive)) rc = 1;
    }
    return rc;
}

fn isModeArg(a: []const u8) bool {
    // octal like 644, or symbolic starting with u/g/o/a/+/-
    if (a.len == 0) return false;
    var all_octal = true;
    for (a) |c| if (!(c >= '0' and c <= '7')) {
        all_octal = false;
        break;
    };
    if (all_octal) return true;
    const c0 = a[0];
    return c0 == 'u' or c0 == 'g' or c0 == 'o' or c0 == 'a' or c0 == '+' or c0 == '-' or c0 == '=';
}

fn chmodOne(alloc: Allocator, path: []const u8, spec: []const u8, recursive: bool) bool {
    const lstat_path = if (recursive) trimTrailingSlashes(path) else path;
    const st = sys.statPath(alloc, lstat_path, false) orelse {
        u.failPath("chmod", path, "cannot access");
        return false;
    };
    // In recursive mode, never chmod a symlink target. chmod(2) follows
    // symlinks, which would otherwise let a link inside a tree alter files
    // outside it. Non-recursive `chmod link` retains dereference semantics.
    if (recursive and sys.isLnk(st.mode)) {
        _ = computeMode(st.mode & 0o7777, spec) orelse {
            u.failPath("chmod", spec, "invalid mode");
            return false;
        };
        return true;
    }
    const newmode = computeMode(st.mode & 0o7777, spec) orelse {
        u.failPath("chmod", spec, "invalid mode");
        return false;
    };
    const z = sys.z(alloc, lstat_path) orelse return false;
    defer alloc.free(z);
    var ok = sys.chmod(z, newmode) == 0;
    if (recursive and sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, lstat_path) orelse return ok;
        defer sys.freeNames(alloc, names);
        for (names) |nm| {
            const child = u.pathJoin(alloc, lstat_path, nm) orelse continue;
            defer alloc.free(child);
            if (!chmodOne(alloc, child, spec, true)) ok = false;
        }
    }
    return ok;
}

fn computeMode(cur: u32, spec: []const u8) ?u32 {
    // octal
    if (u.parseOctal(spec)) |m| return m;
    // symbolic: comma-separated clauses [ugoa]*[+-=][perms]*
    var mode = cur;
    var it = std.mem.splitScalar(u8, spec, ',');
    while (it.next()) |clause| {
        if (clause.len == 0) return null;
        var idx: usize = 0;
        var who_owner = false;
        var who_group = false;
        var who_other = false;
        var who_all = false;
        var saw_who = false;
        while (idx < clause.len) : (idx += 1) {
            switch (clause[idx]) {
                'u' => {
                    who_owner = true;
                    saw_who = true;
                },
                'g' => {
                    who_group = true;
                    saw_who = true;
                },
                'o' => {
                    who_other = true;
                    saw_who = true;
                },
                'a' => {
                    who_all = true;
                    saw_who = true;
                },
                else => break,
            }
        }
        if (idx >= clause.len) return null;
        const op = clause[idx];
        if (op != '+' and op != '-' and op != '=') return null;
        idx += 1;
        if (!saw_who) who_all = true;
        // perms
        var perm_rwx: u32 = 0;
        var perm_x_if_any_dir = false;
        while (idx < clause.len) : (idx += 1) {
            switch (clause[idx]) {
                'r' => perm_rwx |= 4,
                'w' => perm_rwx |= 2,
                'x' => perm_rwx |= 1,
                'X' => perm_x_if_any_dir = true,
                's' => perm_rwx |= 0, // setuid/setgid handled loosely
                't' => perm_rwx |= 0,
                'u' => perm_rwx |= (mode >> 6) & 7,
                'g' => perm_rwx |= (mode >> 3) & 7,
                'o' => perm_rwx |= mode & 7,
                else => return null,
            }
        }
        if (perm_x_if_any_dir) {
            // apply execute if currently any execute set (approximation)
            if (mode & 0o111 != 0) perm_rwx |= 1;
        }
        // build mask
        var mask: u32 = 0;
        const bits_o = perm_rwx;
        const bits_g = perm_rwx << 3;
        const bits_u = perm_rwx << 6;
        if (who_all or who_owner) mask |= bits_u;
        if (who_all or who_group) mask |= bits_g;
        if (who_all or who_other) mask |= bits_o;

        // which scope to apply clearing for '='?
        var scope_mask: u32 = 0;
        if (who_all or who_owner) scope_mask |= 0o700;
        if (who_all or who_group) scope_mask |= 0o070;
        if (who_all or who_other) scope_mask |= 0o007;

        switch (op) {
            '+' => mode |= mask,
            '-' => mode &= ~mask,
            '=' => {
                mode = (mode & ~scope_mask) | mask;
            },
            else => {},
        }
    }
    return mode;
}

// ============================ chown ============================
fn appletChown(args: Args, alloc: Allocator) u8 {
    var recursive = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-R") or std.mem.eql(u8, a, "--recursive")) recursive = true else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len < 2) {
        u.err("chown: missing operand\n");
        return 1;
    }

    const owner_spec = operands.items[0];
    // POSIX spelling is owner[:group]; dots are valid in user names.
    var owner_name: []const u8 = owner_spec;
    var group_name: ?[]const u8 = null;
    if (std.mem.indexOfScalar(u8, owner_spec, ':')) |ci| {
        owner_name = owner_spec[0..ci];
        const rest = owner_spec[ci + 1 ..];
        group_name = if (rest.len == 0) null else rest;
    }

    var uid: u32 = 0xFFFFFFFF;
    var gid: u32 = 0xFFFFFFFF;
    if (owner_name.len > 0) {
        uid = sys.getUid(alloc, owner_name) orelse {
            u.failPath("chown", owner_name, "invalid user");
            return 1;
        };
    }
    if (group_name) |gn| {
        gid = sys.getGid(alloc, gn) orelse {
            u.failPath("chown", gn, "invalid group");
            return 1;
        };
    }

    var rc: u8 = 0;
    for (operands.items[1..]) |path| {
        if (!chownOne(alloc, path, uid, gid, recursive)) rc = 1;
    }
    return rc;
}

fn chownOne(alloc: Allocator, path: []const u8, uid: u32, gid: u32, recursive: bool) bool {
    const lstat_path = if (recursive) trimTrailingSlashes(path) else path;
    const z = sys.z(alloc, lstat_path) orelse return false;
    defer alloc.free(z);
    if (!recursive) return sys.chown(z, uid, gid) == 0;

    const st = sys.statPath(alloc, lstat_path, false) orelse return false;
    // Recursive ownership changes must not follow symlinks outside
    // the tree. Non-recursive `chown link` retains dereference semantics.
    if (sys.isLnk(st.mode)) return true;
    var ok = sys.chown(z, uid, gid) == 0;
    if (sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, lstat_path) orelse return ok;
        defer sys.freeNames(alloc, names);
        for (names) |nm| {
            const child = u.pathJoin(alloc, lstat_path, nm) orelse continue;
            defer alloc.free(child);
            if (!chownOne(alloc, child, uid, gid, true)) ok = false;
        }
    }
    return ok;
}

// ============================ head ============================
fn appletHead(args: Args, alloc: Allocator) u8 {
    var nlines: usize = 10;
    var nbytes: ?usize = null;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if ((std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--lines")) and i + 1 < args.len) {
            i += 1;
            nlines = u.parseUint(args[i]) orelse nlines;
        } else if (std.mem.startsWith(u8, a, "-n") and a.len > 2) {
            nlines = u.parseUint(a[2..]) orelse nlines;
        } else if (std.mem.eql(u8, a, "-c") and i + 1 < args.len) {
            i += 1;
            nbytes = u.parseUint(args[i]) orelse null;
        } else if (a.len > 1 and a[0] == '-') {
            // numeric shorthand -N
            if (u.parseUint(a[1..])) |n| nlines = n;
        } else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};

    var rc: u8 = 0;
    const multiple = operands.items.len > 1;
    for (operands.items, 0..) |path, idx| {
        const data = u.readFile(alloc, path) orelse {
            u.failPath("head", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        if (multiple) {
            if (idx != 0) u.out("\n");
            u.outf("==> {s} <==\n", .{path});
        }
        if (nbytes) |nb| {
            u.out(data[0..@min(nb, data.len)]);
        } else {
            u.out(firstNLines(data, nlines));
        }
    }
    return rc;
}

fn firstNLines(data: []const u8, n: usize) []const u8 {
    if (n == 0) return data[0..0];
    var count: usize = 0;
    var pos: usize = 0;
    while (pos < data.len) : (pos += 1) {
        if (data[pos] == '\n') {
            count += 1;
            if (count == n) return data[0 .. pos + 1];
        }
    }
    return data;
}

// ============================ tail ============================
fn appletTail(args: Args, alloc: Allocator) u8 {
    var nlines: usize = 10;
    var nbytes: ?usize = null;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if ((std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--lines")) and i + 1 < args.len) {
            i += 1;
            nlines = u.parseUint(args[i]) orelse nlines;
        } else if (std.mem.startsWith(u8, a, "-n") and a.len > 2) {
            nlines = u.parseUint(a[2..]) orelse nlines;
        } else if (std.mem.eql(u8, a, "-c") and i + 1 < args.len) {
            i += 1;
            nbytes = u.parseUint(args[i]) orelse null;
        } else if (a.len > 1 and a[0] == '-') {
            if (u.parseUint(a[1..])) |n| nlines = n;
        } else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};

    var rc: u8 = 0;
    const multiple = operands.items.len > 1;
    for (operands.items, 0..) |path, idx| {
        const data = u.readFile(alloc, path) orelse {
            u.failPath("tail", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        if (multiple) {
            if (idx != 0) u.out("\n");
            u.outf("==> {s} <==\n", .{path});
        }
        if (nbytes) |nb| {
            const start = if (data.len > nb) data.len - nb else 0;
            u.out(data[start..]);
        } else {
            u.out(lastNLines(data, nlines));
        }
    }
    return rc;
}

fn lastNLines(data: []const u8, n: usize) []const u8 {
    if (n == 0) return data[data.len..];
    if (data.len == 0) return data;
    // start scanning; ignore a single trailing newline at EOF
    var end = data.len;
    if (end > 0 and data[end - 1] == '\n') end -= 1;
    var count: usize = 0;
    var pos = end;
    while (pos > 0) {
        pos -= 1;
        if (data[pos] == '\n') {
            count += 1;
            if (count == n) return data[pos + 1 ..];
        }
    }
    return data;
}

// ============================ wc ============================
fn appletWc(args: Args, alloc: Allocator) u8 {
    var show_lines = false;
    var show_words = false;
    var show_bytes = false;
    var show_chars = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                'l' => show_lines = true,
                'w' => show_words = true,
                'c' => show_bytes = true,
                'm' => show_chars = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }
    if (!show_lines and !show_words and !show_bytes and !show_chars) {
        show_lines = true;
        show_words = true;
        show_bytes = true;
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};

    var tot_lines: usize = 0;
    var tot_words: usize = 0;
    var tot_bytes: usize = 0;

    for (operands.items) |path| {
        const data = u.readFile(alloc, path) orelse {
            u.failPath("wc", path, "cannot open");
            continue;
        };
        defer alloc.free(data);
        const counts = countText(data);
        tot_lines += counts.lines;
        tot_words += counts.words;
        tot_bytes += counts.bytes;
        printWc(show_lines, show_words, show_bytes or show_chars, counts, if (std.mem.eql(u8, path, "-")) null else path);
    }

    if (operands.items.len > 1) {
        printWc(show_lines, show_words, show_bytes or show_chars, .{ .lines = tot_lines, .words = tot_words, .bytes = tot_bytes }, "total");
    }
    return 0;
}

const TextCounts = struct { lines: usize, words: usize, bytes: usize };

fn countText(data: []const u8) TextCounts {
    var lines: usize = 0;
    var words: usize = 0;
    var in_word = false;
    for (data) |c| {
        if (c == '\n') lines += 1;
        if (isSpace(c)) {
            in_word = false;
        } else if (!in_word) {
            in_word = true;
            words += 1;
        }
    }
    return .{ .lines = lines, .words = words, .bytes = data.len };
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C;
}

fn printWc(show_lines: bool, show_words: bool, show_bytes: bool, counts: TextCounts, name: ?[]const u8) void {
    var first = true;
    var tmp: [24]u8 = undefined;
    if (show_lines) {
        u.out(u.padInt(&tmp, @intCast(counts.lines), 7, false));
        first = false;
    }
    if (show_words) {
        if (!first) u.out(" ");
        u.out(u.padInt(&tmp, @intCast(counts.words), 7, false));
        first = false;
    }
    if (show_bytes) {
        if (!first) u.out(" ");
        u.out(u.padInt(&tmp, @intCast(counts.bytes), 7, false));
        first = false;
    }
    if (name) |nm| u.outf(" {s}", .{nm});
    u.out("\n");
}

// ============================ env ============================
fn appletEnv(args: Args, alloc: Allocator) u8 {
    var clear_env = false;
    var i: usize = 1;
    var assignments = std.ArrayList([]const u8).empty;
    defer assignments.deinit(alloc);

    // parse leading options + VAR=val assignments
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-i") or std.mem.eql(u8, a, "--ignore-environment")) {
            clear_env = true;
        } else if (std.mem.eql(u8, a, "-")) {
            clear_env = true;
        } else if (std.mem.indexOfScalar(u8, a, '=') != null and !std.mem.startsWith(u8, a, "-")) {
            assignments.append(alloc, a) catch {};
        } else if (a.len > 1 and a[0] == '-') {
            // unknown flag, ignore
        } else break;
    }

    const rest = args[i..];

    if (rest.len == 0) {
        // print environment
        if (!clear_env) printEnviron();
        for (assignments.items) |kv| {
            u.out(kv);
            u.out("\n");
        }
        return 0;
    }

    // exec command with modified environment.
    // Build envp = (clear_env ? {} : current) + assignments (override by key).
    var envp = std.ArrayList(?[*:0]u8).empty;
    defer envp.deinit(alloc);

    if (!clear_env) {
        var idx: usize = 0;
        while (sys.environ[idx]) |e| : (idx += 1) {
            envp.append(alloc, e) catch {};
        }
    }
    for (assignments.items) |kv| {
        const zkv = sys.z(alloc, kv) orelse continue;
        // key = before '='
        const eq = std.mem.indexOfScalar(u8, kv, '=').?;
        const key = kv[0..eq];
        // remove any existing same-key entry
        var w: usize = 0;
        var r: usize = 0;
        while (r < envp.items.len) : (r += 1) {
            const e = envp.items[r] orelse continue;
            const es = std.mem.span(e);
            if (std.mem.startsWith(u8, es, key) and es.len > key.len and es[key.len] == '=') continue; // drop old
            envp.items[w] = envp.items[r];
            w += 1;
        }
        envp.shrinkRetainingCapacity(w);
        envp.append(alloc, zkv.ptr) catch {};
    }
    envp.append(alloc, null) catch {};

    // point libc environ at our array
    sys.environ = @ptrCast(envp.items.ptr);

    const zfile = sys.z(alloc, rest[0]) orelse return 1;
    var cargv = alloc.alloc(?[*:0]u8, rest.len + 1) catch return 1;
    for (rest, 0..) |a, idx| cargv[idx] = @constCast(a.ptr);
    cargv[rest.len] = null;
    _ = sys.execvp(zfile, @ptrCast(cargv.ptr));
    u.failPath("env", rest[0], "cannot execute");
    return 127;
}

fn printEnviron() void {
    var idx: usize = 0;
    while (sys.environ[idx]) |e| : (idx += 1) {
        u.out(std.mem.span(e));
        u.out("\n");
    }
}

// ============================ seq ============================
fn appletSeq(args: Args, alloc: Allocator) u8 {
    _ = alloc;
    var nums = std.ArrayList([]const u8).empty;
    defer nums.deinit(std.heap.c_allocator);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (args[i].len > 0 and args[i][0] == '-' and args[i].len > 1 and !std.ascii.isDigit(args[i][1])) continue;
        nums.append(std.heap.c_allocator, args[i]) catch {};
    }
    if (nums.items.len == 0) return 1;

    var first: f64 = 1;
    var inc: f64 = 1;
    var last: f64 = 1;
    if (nums.items.len == 1) {
        last = parseFiniteFloat(nums.items[0]) orelse return 1;
    } else if (nums.items.len == 2) {
        first = parseFiniteFloat(nums.items[0]) orelse return 1;
        last = parseFiniteFloat(nums.items[1]) orelse return 1;
    } else {
        first = parseFiniteFloat(nums.items[0]) orelse return 1;
        inc = parseFiniteFloat(nums.items[1]) orelse return 1;
        last = parseFiniteFloat(nums.items[2]) orelse return 1;
    }

    var tmp: [128]u8 = undefined;
    var v = first;
    if (inc == 0) return 1;
    // integer detection for cleaner output
    const all_int = isInt(first) and isInt(inc) and isInt(last);
    if (inc > 0) {
        while (v <= last + 1e-9) {
            emitNum(&tmp, v, all_int);
            const next = v + inc;
            if (!std.math.isFinite(next) or next == v) break;
            v = next;
        }
    } else {
        while (v >= last - 1e-9) {
            emitNum(&tmp, v, all_int);
            const next = v + inc;
            if (!std.math.isFinite(next) or next == v) break;
            v = next;
        }
    }
    return 0;
}

fn parseFiniteFloat(s: []const u8) ?f64 {
    const v = std.fmt.parseFloat(f64, s) catch return null;
    if (!std.math.isFinite(v)) return null;
    return v;
}

fn isInt(x: f64) bool {
    return std.math.isFinite(x) and x == @trunc(x);
}

fn emitNum(tmp: *[128]u8, v: f64, all_int: bool) void {
    const int_min_f: f64 = @floatFromInt(std.math.minInt(i64));
    const int_max_f: f64 = @floatFromInt(std.math.maxInt(i64));
    const s = if (all_int and std.math.isFinite(v) and v >= int_min_f and v < int_max_f)
        std.fmt.bufPrint(tmp, "{d}\n", .{@as(i64, @intFromFloat(v))}) catch return
    else
        std.fmt.bufPrint(tmp, "{d}\n", .{v}) catch return;
    u.out(s);
}

// ============================ tee ============================
fn appletTee(args: Args, alloc: Allocator) u8 {
    var append = false;
    var files = std.ArrayList([]const u8).empty;
    defer files.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-a")) append = true else if (a.len > 1 and a[0] == '-') {} else files.append(alloc, a) catch {};
    }

    const data = u.readAll(alloc, u.STDIN) orelse return 1;
    defer alloc.free(data);

    u.out(data);

    for (files.items) |path| {
        const z = sys.z(alloc, path) orelse continue;
        defer alloc.free(z);
        const flags = sys.O_WRONLY | sys.O_CREAT | (if (append) sys.O_APPEND else sys.O_TRUNC);
        const fd = sys.open(z, flags, @as(c_int, 0o666));
        if (fd < 0) {
            u.failPath("tee", path, "cannot open");
            continue;
        }
        defer _ = sys.close(fd);
        u.writeAll(fd, data);
    }
    return 0;
}

// ============================ sync ============================
fn appletSync(args: Args, alloc: Allocator) u8 {
    _ = args;
    _ = alloc;
    sys.sync();
    return 0;
}

// ============================ grep ============================
const GrepOpts = struct {
    ignore_case: bool = false,
    invert: bool = false,
    line_number: bool = false,
    count_only: bool = false,
    recursive: bool = false,
    files_with_matches: bool = false,
};

fn appletGrep(args: Args, alloc: Allocator) u8 {
    var opts = GrepOpts{};
    var pattern: ?[]const u8 = null;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) {
                no_more = true;
            } else if (std.mem.eql(u8, a, "-e") and i + 1 < args.len) {
                i += 1;
                pattern = args[i];
            } else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) switch (a[j]) {
                    'i' => opts.ignore_case = true,
                    'v' => opts.invert = true,
                    'n' => opts.line_number = true,
                    'c' => opts.count_only = true,
                    'r', 'R' => opts.recursive = true,
                    'l' => opts.files_with_matches = true,
                    else => {},
                };
            }
        } else if (pattern == null) {
            pattern = a;
        } else operands.append(alloc, a) catch {};
    }

    const pat = pattern orelse {
        u.err("grep: missing pattern\n");
        return 2;
    };

    // lowercase pattern copy if ignore_case
    var pat_lower_buf: ?[]u8 = null;
    defer if (pat_lower_buf) |b| alloc.free(b);
    const pat_eff = blk: {
        if (opts.ignore_case) {
            const b = alloc.dupe(u8, pat) catch return 2;
            asciiLower(b);
            pat_lower_buf = b;
            break :blk b;
        }
        break :blk pat;
    };

    var rc: u8 = 1; // no match default

    if (operands.items.len == 0 and !opts.recursive) {
        // stdin
        const data = u.readAll(alloc, u.STDIN) orelse return 2;
        defer alloc.free(data);
        const m = grepData(alloc, data, pat_eff, &opts, null);
        if (m) rc = 0;
        return rc;
    }

    if (operands.items.len == 0) operands.append(alloc, ".") catch {};

    for (operands.items) |path| {
        const st_path = trimTrailingSlashes(path);
        const st = sys.statPath(alloc, st_path, false);
        if (opts.recursive and st != null and sys.isLnk(st.?.mode)) {
            // Recursive mode does not follow linked directories. Explicitly
            // named symlinks to regular files may still be read.
            if (sys.statPath(alloc, st_path, true)) |st_target| {
                if (sys.isDir(st_target.mode)) continue;
            }
        }
        if (st != null and sys.isDir(st.?.mode)) {
            if (opts.recursive) {
                if (grepRecursive(alloc, path, pat_eff, &opts)) rc = 0;
            } else {
                u.failPath("grep", path, "is a directory");
            }
            continue;
        }
        const data = u.readFile(alloc, st_path) orelse {
            u.failPath("grep", path, "cannot open");
            continue;
        };
        defer alloc.free(data);
        const shown_name: ?[]const u8 = if (operands.items.len > 1 or opts.recursive) path else null;
        if (grepData(alloc, data, pat_eff, &opts, shown_name)) rc = 0;
    }
    return rc;
}

fn grepRecursive(alloc: Allocator, path: []const u8, pat: []const u8, opts: *const GrepOpts) bool {
    var any = false;
    const scan_path = trimTrailingSlashes(path);
    const names = sys.listDir(alloc, scan_path) orelse return false;
    defer sys.freeNames(alloc, names);
    for (names) |nm| {
        if (nm.len > 0 and nm[0] == '.') continue;
        const child = u.pathJoin(alloc, path, nm) orelse continue;
        defer alloc.free(child);
        const st = sys.statPath(alloc, child, false) orelse continue;
        // Recursive scans do not follow symlinks, either to files or dirs.
        // Explicitly named symlinks are still processed by appletGrep.
        if (sys.isLnk(st.mode)) continue;
        if (sys.isDir(st.mode)) {
            if (grepRecursive(alloc, child, pat, opts)) any = true;
        } else if (sys.isReg(st.mode)) {
            const data = u.readFile(alloc, child) orelse continue;
            defer alloc.free(data);
            if (grepData(alloc, data, pat, opts, child)) any = true;
        }
    }
    return any;
}

fn grepData(alloc: Allocator, data: []const u8, pat: []const u8, opts: *const GrepOpts, shown_name: ?[]const u8) bool {
    var any_match = false;
    var count: usize = 0;
    var lineno: usize = 0;

    // per-line, lowercasing when needed
    var line_iter = std.mem.splitScalar(u8, data, '\n');
    while (line_iter.next()) |line_raw| {
        lineno += 1;
        // skip the artificial empty final element after trailing newline
        var line = line_raw;
        // strip trailing \r
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];

        var match = false;
        if (opts.ignore_case) {
            const lower = alloc.dupe(u8, line) catch continue;
            defer alloc.free(lower);
            asciiLower(lower);
            match = std.mem.indexOf(u8, lower, pat) != null;
        } else {
            match = std.mem.indexOf(u8, line, pat) != null;
        }
        if (opts.invert) match = !match;

        if (match) {
            any_match = true;
            count += 1;
            if (!opts.count_only and !opts.files_with_matches) {
                if (shown_name) |nm| u.outf("{s}:", .{nm});
                if (opts.line_number) u.outf("{d}:", .{lineno});
                u.out(line);
                u.out("\n");
            }
        }
    }

    if (opts.count_only) {
        if (shown_name) |nm| u.outf("{s}:", .{nm});
        u.outf("{d}\n", .{count});
    } else if (opts.files_with_matches and any_match) {
        if (shown_name) |nm| {
            u.out(nm);
            u.out("\n");
        }
    }
    return any_match;
}

fn asciiLower(s: []u8) void {
    for (s) |*c| c.* = std.ascii.toLower(c.*);
}

// ============================ find ============================
fn appletFind(args: Args, alloc: Allocator) u8 {
    var paths = std.ArrayList([]const u8).empty;
    defer paths.deinit(alloc);
    var name_pat: ?[]const u8 = null;
    var type_filter: ?u8 = null;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-name") and i + 1 < args.len) {
            i += 1;
            name_pat = args[i];
        } else if (std.mem.eql(u8, a, "-type") and i + 1 < args.len) {
            i += 1;
            type_filter = if (args[i].len > 0) args[i][0] else null;
        } else if (a.len > 1 and a[0] == '-') {
            // unknown predicate, ignore
        } else paths.append(alloc, a) catch {};
    }
    if (paths.items.len == 0) paths.append(alloc, ".") catch {};

    for (paths.items) |p| findRecursive(alloc, p, name_pat, type_filter);
    return 0;
}

fn findRecursive(alloc: Allocator, path: []const u8, name_pat: ?[]const u8, type_filter: ?u8) void {
    // A trailing slash makes lstat(3) inspect a symlinked directory's target;
    // inspect the link itself instead. Never recurse through symlinks.
    const lstat_path = trimTrailingSlashes(path);
    const st = sys.statPath(alloc, lstat_path, false) orelse return;
    const base = u.baseName(lstat_path);

    var name_ok = true;
    if (name_pat) |pat| name_ok = u.globMatch(pat, base);

    var type_ok = true;
    if (type_filter) |t| {
        type_ok = switch (t) {
            'f' => sys.isReg(st.mode),
            'd' => sys.isDir(st.mode),
            'l' => sys.isLnk(st.mode),
            else => true,
        };
    }

    if (name_ok and type_ok) {
        u.out(path);
        u.out("\n");
    }

    if (sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, path) orelse return;
        defer sys.freeNames(alloc, names);
        for (names) |nm| {
            const child = u.pathJoin(alloc, path, nm) orelse continue;
            defer alloc.free(child);
            findRecursive(alloc, child, name_pat, type_filter);
        }
    }
}

// ============================ which ============================
fn appletWhich(args: Args, alloc: Allocator) u8 {
    var all = false;
    var no_more = false;
    var names = std.ArrayList([]const u8).empty;
    defer names.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and std.mem.eql(u8, a, "--")) {
            no_more = true;
        } else if (!no_more and std.mem.eql(u8, a, "-a")) {
            all = true;
        } else if (!no_more and a.len > 1 and a[0] == '-') {
            // no other options; treat like no match rather than executing
        } else names.append(alloc, a) catch {};
    }
    if (names.items.len == 0) {
        u.err("which: missing command name\n");
        return 1;
    }

    var rc: u8 = 0;
    for (names.items) |name| {
        if (!whichFind(alloc, name, all)) rc = 1;
    }
    return rc;
}

fn whichFind(alloc: Allocator, name: []const u8, all: bool) bool {
    if (name.len == 0) return false;
    if (std.mem.indexOfScalar(u8, name, '/') != null) {
        if (!executableFile(alloc, name)) return false;
        u.out(name);
        u.out("\n");
        return true;
    }

    var found = false;
    const path_env_raw = sys.getenv("PATH");
    const path_env: []const u8 = if (path_env_raw) |p| std.mem.span(p) else "/bin:/usr/bin";
    var it = std.mem.splitScalar(u8, path_env, ':');
    while (it.next()) |dir_raw| {
        const dir = if (dir_raw.len == 0) "." else dir_raw;
        const candidate = u.pathJoin(alloc, dir, name) orelse continue;
        defer alloc.free(candidate);
        if (!executableFile(alloc, candidate)) continue;
        u.out(candidate);
        u.out("\n");
        found = true;
        if (!all) return true;
    }
    return found;
}

fn executableFile(alloc: Allocator, path: []const u8) bool {
    if (!hasAccess(alloc, path, 1)) return false;
    const st = sys.statPath(alloc, path, true) orelse return false;
    return sys.isReg(st.mode);
}

// ============================ test / [ ============================
fn appletTest(args_in: Args, alloc: Allocator) u8 {
    var args = args_in[1..];
    // '[' requires trailing ']'
    const invoked_as_bracket = args_in.len > 0 and (std.mem.eql(u8, args_in[0], "[") or std.mem.eql(u8, u.baseName(args_in[0]), "["));
    if (invoked_as_bracket) {
        if (args.len == 0 or !std.mem.eql(u8, args[args.len - 1], "]")) {
            u.err("[: missing ']'\n");
            return 2;
        }
        args = args[0 .. args.len - 1];
    }

    const result = evalTest(alloc, args) catch {
        u.err("test: error\n");
        return 2;
    };
    return if (result) 0 else 1;
}

fn evalTest(alloc: Allocator, args: Args) !bool {
    if (args.len == 0) return false;

    // ! negation
    if (std.mem.eql(u8, args[0], "!")) return !(try evalTest(alloc, args[1..]));

    // single argument: non-empty string
    if (args.len == 1) return args[0].len > 0;

    // two arguments: unary op
    if (args.len == 2) {
        const op = args[0];
        const arg = args[1];
        if (std.mem.eql(u8, op, "-z")) return arg.len == 0;
        if (std.mem.eql(u8, op, "-n")) return arg.len > 0;
        if (std.mem.eql(u8, op, "!")) return !(arg.len > 0);
        // file tests
        const st_follow = sys.statPath(alloc, arg, true);
        const st_nofollow = sys.statPath(alloc, arg, false);
        if (std.mem.eql(u8, op, "-e")) return st_follow != null or st_nofollow != null;
        if (std.mem.eql(u8, op, "-f")) return st_follow != null and sys.isReg(st_follow.?.mode);
        if (std.mem.eql(u8, op, "-d")) return st_follow != null and sys.isDir(st_follow.?.mode);
        if (std.mem.eql(u8, op, "-s")) return st_follow != null and st_follow.?.size > 0;
        if (std.mem.eql(u8, op, "-L") or std.mem.eql(u8, op, "-h")) return st_nofollow != null and sys.isLnk(st_nofollow.?.mode);
        if (std.mem.eql(u8, op, "-r")) return hasAccess(alloc, arg, 4);
        if (std.mem.eql(u8, op, "-w")) return hasAccess(alloc, arg, 2);
        if (std.mem.eql(u8, op, "-x")) return hasAccess(alloc, arg, 1);
        return false;
    }

    // three arguments: binary
    if (args.len == 3) {
        const l = args[0];
        const op = args[1];
        const r = args[2];
        if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) return std.mem.eql(u8, l, r);
        if (std.mem.eql(u8, op, "!=")) return !std.mem.eql(u8, l, r);
        const li = u.parseInt(l);
        const ri = u.parseInt(r);
        if (li != null and ri != null) {
            if (std.mem.eql(u8, op, "-eq")) return li.? == ri.?;
            if (std.mem.eql(u8, op, "-ne")) return li.? != ri.?;
            if (std.mem.eql(u8, op, "-lt")) return li.? < ri.?;
            if (std.mem.eql(u8, op, "-le")) return li.? <= ri.?;
            if (std.mem.eql(u8, op, "-gt")) return li.? > ri.?;
            if (std.mem.eql(u8, op, "-ge")) return li.? >= ri.?;
        }
        // parenthesized? not in basic
        return false;
    }

    // basic -a / -o
    // find last -o
    // simple left-to-right for -a/-o in 4-arg patterns is omitted for v0.1
    return false;
}

fn hasAccess(alloc: Allocator, path: []const u8, mode: c_int) bool {
    const z = sys.z(alloc, path) orelse return false;
    defer alloc.free(z);
    const rc = accessExtern(z, mode);
    return rc == 0;
}

extern fn access(path: [*:0]const u8, mode: c_int) c_int;
fn accessExtern(path: [*:0]const u8, mode: c_int) c_int {
    return access(path, mode);
}

// ============================ sort ============================
fn appletSort(args: Args, alloc: Allocator) u8 {
    var reverse = false;
    var numeric = false;
    var unique = false;
    var fold_case = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                'r' => reverse = true,
                'n' => numeric = true,
                'u' => unique = true,
                'f' => fold_case = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }

    // gather input
    var input = std.ArrayList(u8).empty;
    defer input.deinit(alloc);
    if (operands.items.len == 0) {
        const d = u.readAll(alloc, u.STDIN) orelse return 1;
        defer alloc.free(d);
        input.appendSlice(alloc, d) catch {};
    } else {
        for (operands.items) |path| {
            const d = u.readFile(alloc, path) orelse continue;
            defer alloc.free(d);
            input.appendSlice(alloc, d) catch {};
            if (input.items.len > 0 and input.items[input.items.len - 1] != '\n') input.append(alloc, '\n') catch {};
        }
    }

    // split into lines
    var lines = std.ArrayList([]const u8).empty;
    defer lines.deinit(alloc);
    var it = std.mem.splitScalar(u8, input.items, '\n');
    while (it.next()) |ln| {
        if (ln.len == 0 and it.rest().len == 0 and lines.items.len >= 0) {
            // trailing empty after final newline; skip if it's the artificial last
            // splitScalar yields a final empty string when input ends with \n
            // We keep behavior: skip empties produced at very end
        }
        lines.append(alloc, ln) catch {};
    }
    // drop artificial trailing empty element
    if (lines.items.len > 0) {
        const last = lines.items[lines.items.len - 1];
        if (last.len == 0 and input.items.len > 0 and input.items[input.items.len - 1] == '\n') {
            _ = lines.pop();
        }
    }

    // sort keys (owned copies; lowercased when fold_case)
    var keys = std.ArrayList([]const u8).empty;
    defer {
        for (keys.items) |k| alloc.free(k);
        keys.deinit(alloc);
    }
    for (lines.items) |ln| {
        const k = alloc.dupe(u8, ln) catch return 1;
        if (fold_case) asciiLower(k);
        keys.append(alloc, k) catch {
            alloc.free(k);
            return 1;
        };
    }

    const SortCtx = struct {
        numeric: bool,
        keys: [][]const u8,
    };
    const ctx = SortCtx{ .numeric = numeric, .keys = keys.items };

    // sort indices to keep keys paired
    const idx = alloc.alloc(usize, lines.items.len) catch return 1;
    defer alloc.free(idx);
    for (idx, 0..) |*x, k| x.* = k;

    std.mem.sort(usize, idx, ctx, struct {
        fn lt(c: SortCtx, a: usize, b: usize) bool {
            const ka = c.keys[a];
            const kb = c.keys[b];
            if (c.numeric) {
                const na = parseLeadingFloat(ka);
                const nb = parseLeadingFloat(kb);
                if (na != nb) return na < nb;
            }
            return std.mem.lessThan(u8, ka, kb);
        }
    }.lt);

    if (reverse) std.mem.reverse(usize, idx);

    var prev: ?[]const u8 = null;
    for (idx) |line_index| {
        const line = lines.items[line_index];
        if (unique) {
            const key = keys.items[line_index];
            if (prev != null and std.mem.eql(u8, prev.?, key)) continue;
            prev = key;
        }
        u.out(line);
        u.out("\n");
    }
    return 0;
}

fn parseLeadingFloat(s: []const u8) f64 {
    var end: usize = 0;
    // skip leading spaces
    while (end < s.len and (s[end] == ' ' or s[end] == '\t')) end += 1;
    const start = end;
    if (end < s.len and (s[end] == '+' or s[end] == '-')) end += 1;
    while (end < s.len and std.ascii.isDigit(s[end])) end += 1;
    if (end < s.len and s[end] == '.') {
        end += 1;
        while (end < s.len and std.ascii.isDigit(s[end])) end += 1;
    }
    if (end == start) return 0;
    return std.fmt.parseFloat(f64, s[start..end]) catch 0;
}

// ============================ uniq ============================
fn appletUniq(args: Args, alloc: Allocator) u8 {
    var count = false;
    var only_dup = false;
    var only_uniq = false;
    var ignore_case = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                'c' => count = true,
                'd' => only_dup = true,
                'u' => only_uniq = true,
                'i' => ignore_case = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }

    var input = std.ArrayList(u8).empty;
    defer input.deinit(alloc);
    if (operands.items.len == 0) {
        const d = u.readAll(alloc, u.STDIN) orelse return 1;
        defer alloc.free(d);
        input.appendSlice(alloc, d) catch {};
    } else {
        const d = u.readFile(alloc, operands.items[0]) orelse return 1;
        defer alloc.free(d);
        input.appendSlice(alloc, d) catch {};
    }

    var it = std.mem.splitScalar(u8, input.items, '\n');
    // process with lookahead-free approach: collect lines
    var lines = std.ArrayList([]const u8).empty;
    defer lines.deinit(alloc);
    while (it.next()) |ln| lines.append(alloc, ln) catch {};
    if (lines.items.len > 0 and lines.items[lines.items.len - 1].len == 0 and input.items.len > 0 and input.items[input.items.len - 1] == '\n') {
        _ = lines.pop();
    }

    var idx: usize = 0;
    while (idx < lines.items.len) {
        const line = lines.items[idx];
        // count run length
        var run_len: usize = 1;
        while (idx + run_len < lines.items.len and linesEql(lines.items[idx + run_len], line, ignore_case)) run_len += 1;

        const show = if (only_dup and only_uniq) false else if (only_dup) run_len > 1 else if (only_uniq) run_len == 1 else true;
        if (show) {
            if (count) {
                var cb: [24]u8 = undefined;
                u.out(u.padInt(&cb, @intCast(run_len), 7, false));
                u.out(" ");
            }
            u.out(line);
            u.out("\n");
        }
        idx += run_len;
    }
    return 0;
}

fn linesEql(a: []const u8, b: []const u8, ignore_case: bool) bool {
    if (!ignore_case) return std.mem.eql(u8, a, b);
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (std.ascii.toLower(x) != std.ascii.toLower(y)) return false;
    return true;
}

// ============================ tr ============================
fn appletTr(args: Args, alloc: Allocator) u8 {
    var delete = false;
    var squeeze = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                'd' => delete = true,
                's' => squeeze = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len == 0) {
        u.err("tr: missing operand\n");
        return 1;
    }

    // expand set1
    const set1 = expandSet(alloc, operands.items[0]) orelse return 1;
    defer alloc.free(set1);
    var set2: []const u8 = &[_]u8{};
    var set2_owned: ?[]u8 = null;
    defer if (set2_owned) |s| alloc.free(s);
    if (operands.items.len >= 2) {
        set2_owned = expandSet(alloc, operands.items[1]) orelse return 1;
        set2 = set2_owned.?;
    }

    const data = u.readAll(alloc, u.STDIN) orelse return 1;
    defer alloc.free(data);

    var out = std.ArrayList(u8).empty;
    defer out.deinit(alloc);
    var last_out: ?u8 = null;

    for (data) |c| {
        if (findInSet(set1, c)) |pos| {
            if (delete) continue;
            const replacement = blk: {
                if (set2.len == 0) break :blk c; // no set2 -> unchanged (or squeeze only)
                if (pos < set2.len) break :blk set2[pos];
                break :blk set2[set2.len - 1]; // pad with last
            };
            if (squeeze and last_out != null and last_out.? == replacement) continue;
            out.append(alloc, replacement) catch {};
            last_out = replacement;
        } else {
            out.append(alloc, c) catch {};
            last_out = c;
        }
    }
    u.out(out.items);
    return 0;
}

fn findInSet(set: []const u8, c: u8) ?usize {
    var i: usize = 0;
    while (i < set.len) : (i += 1) if (set[i] == c) return i;
    return null;
}

fn expandSet(alloc: Allocator, s: []const u8) ?[]u8 {
    var out = std.ArrayList(u8).empty;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        var c = s[i];
        // escapes
        if (c == '\\' and i + 1 < s.len) {
            i += 1;
            c = switch (s[i]) {
                'n' => '\n',
                't' => '\t',
                'r' => '\r',
                'a' => 0x07,
                'b' => 0x08,
                'f' => 0x0C,
                'v' => 0x0B,
                '0' => 0,
                '\\' => '\\',
                else => s[i],
            };
        }
        // ranges a-z
        if (i + 2 < s.len and s[i + 1] == '-' and s[i + 2] != ']') {
            const start = c;
            const end = s[i + 2];
            if (start <= end) {
                var x = start;
                while (x <= end) : (x += 1) out.append(alloc, x) catch return null;
            } else {
                var x = start;
                while (x >= end) : (x -= 1) out.append(alloc, x) catch return null;
            }
            i += 2;
            continue;
        }
        out.append(alloc, c) catch return null;
    }
    return out.toOwnedSlice(alloc) catch null;
}

// ============================ kill ============================
const SignalEntry = struct { name: []const u8, num: c_int };

const signal_table = [_]SignalEntry{
    .{ .name = "HUP", .num = sys.SIGHUP },
    .{ .name = "INT", .num = sys.SIGINT },
    .{ .name = "QUIT", .num = sys.SIGQUIT },
    .{ .name = "ILL", .num = sys.SIGILL },
    .{ .name = "ABRT", .num = sys.SIGABRT },
    .{ .name = "FPE", .num = sys.SIGFPE },
    .{ .name = "KILL", .num = sys.SIGKILL },
    .{ .name = "SEGV", .num = sys.SIGSEGV },
    .{ .name = "PIPE", .num = sys.SIGPIPE },
    .{ .name = "ALRM", .num = sys.SIGALRM },
    .{ .name = "TERM", .num = sys.SIGTERM },
    .{ .name = "USR1", .num = sys.SIGUSR1 },
    .{ .name = "USR2", .num = sys.SIGUSR2 },
    .{ .name = "CHLD", .num = sys.SIGCHLD },
    .{ .name = "CONT", .num = sys.SIGCONT },
    .{ .name = "STOP", .num = sys.SIGSTOP },
    .{ .name = "TSTP", .num = sys.SIGTSTP },
};

fn signalFromName(name: []const u8) ?c_int {
    var nm = name;
    if (std.mem.startsWith(u8, nm, "SIG")) nm = nm[3..];
    for (signal_table) |e| if (std.ascii.eqlIgnoreCase(e.name, nm)) return e.num;
    // numeric
    if (u.parseInt(nm)) |n| {
        if (n < 0 or n > std.math.maxInt(c_int)) return null;
        return @intCast(n);
    }
    return null;
}

fn appletKill(args: Args, alloc: Allocator) u8 {
    var sig: c_int = sys.SIGTERM;
    var pids = std.ArrayList([]const u8).empty;
    defer pids.deinit(alloc);

    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and std.mem.eql(u8, a, "--")) {
            no_more = true;
        } else if (!no_more and std.mem.eql(u8, a, "-l")) {
            // list signal names
            for (signal_table) |e| {
                u.out(e.name);
                u.out(" ");
            }
            u.out("\n");
            return 0;
        } else if (!no_more and std.mem.eql(u8, a, "-s")) {
            if (i + 1 >= args.len) {
                u.err("kill: missing signal name\n");
                return 2;
            }
            i += 1;
            sig = signalFromName(args[i]) orelse {
                u.failPath("kill", args[i], "invalid signal");
                return 2; // Never silently fall back to SIGTERM.
            };
        } else if (!no_more and a.len > 1 and a[0] == '-') {
            // -SIGNAL or -NUM
            sig = signalFromName(a[1..]) orelse {
                u.failPath("kill", a[1..], "invalid signal");
                return 2;
            };
        } else pids.append(alloc, a) catch {};
    }

    if (pids.items.len == 0) {
        u.err("kill: missing pid\n");
        return 1;
    }
    var rc: u8 = 0;
    for (pids.items) |pidstr| {
        const pid_i = u.parseInt(pidstr) orelse {
            u.failPath("kill", pidstr, "invalid pid");
            rc = 1;
            continue;
        };
        if (pid_i < std.math.minInt(c_int) or pid_i > std.math.maxInt(c_int)) {
            u.failPath("kill", pidstr, "invalid pid");
            rc = 1;
            continue;
        }
        const pid: c_int = @intCast(pid_i);
        if (sys.kill(pid, sig) != 0) {
            u.failPath("kill", pidstr, "no such process");
            rc = 1;
        }
    }
    return rc;
}

// ============================ id ============================
fn appletId(args: Args, alloc: Allocator) u8 {
    var want_u = false;
    var want_g = false;
    var want_n = false;
    var user: ?[]const u8 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                'u' => want_u = true,
                'g' => want_g = true,
                'n' => want_n = true,
                else => {},
            };
        } else user = a;
    }

    var uid = sys.getuid();
    const gid = sys.getgid();
    var name_buf: ?[]const u8 = null;
    defer if (name_buf) |n| alloc.free(n);

    if (user) |uname| {
        uid = sys.getUid(alloc, uname) orelse {
            u.failPath("id", uname, "no such user");
            return 1;
        };
        // gid lookup from passwd would need shim; approximate with own gid
        name_buf = alloc.dupe(u8, uname) catch null;
    }

    if (name_buf == null) name_buf = sys.userName(alloc, uid);

    if (want_u) {
        if (want_n) {
            if (name_buf) |nm| u.out(nm) else u.outf("{d}", .{uid});
        } else u.outf("{d}", .{uid});
        u.out("\n");
        return 0;
    }
    if (want_g) {
        u.outf("{d}\n", .{gid});
        return 0;
    }

    // full form
    u.outf("uid={d}", .{uid});
    if (name_buf) |nm| u.outf("({s})", .{nm});
    u.outf(" gid={d}", .{gid});
    // group name
    u.out("\n");
    return 0;
}

// ============================ clear ============================
fn appletClear(args: Args, alloc: Allocator) u8 {
    _ = args;
    _ = alloc;
    u.out("\x1b[H\x1b[2J\x1b[3J");
    return 0;
}

// =====================================================================
// ============================ extended applets ========================
// =====================================================================

const crypto = std.crypto;
const base64 = std.base64;

// ---------- helpers ----------
fn readOne(alloc: Allocator, path: []const u8) ?[]u8 {
    return u.readFile(alloc, path);
}

// ============================ tac ============================
fn appletTac(args: Args, alloc: Allocator) u8 {
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (args[i].len > 1 and args[i][0] == '-') continue;
        operands.append(alloc, args[i]) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("tac", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        tacEmit(data);
    }
    return rc;
}

fn tacEmit(data: []const u8) void {
    // collect line spans (without \n), reverse order
    var lines = std.ArrayList([]const u8).empty;
    defer lines.deinit(std.heap.c_allocator);
    var it = std.mem.splitScalar(u8, data, '\n');
    while (it.next()) |ln| lines.append(std.heap.c_allocator, ln) catch {};
    // drop artificial trailing empty when input ends with \n
    if (lines.items.len > 0 and lines.items[lines.items.len - 1].len == 0 and data.len > 0 and data[data.len - 1] == '\n') {
        _ = lines.pop();
    }
    var idx = lines.items.len;
    while (idx > 0) {
        idx -= 1;
        u.out(lines.items[idx]);
        u.out("\n");
    }
}

// ============================ rev ============================
fn appletRev(args: Args, alloc: Allocator) u8 {
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (args[i].len > 1 and args[i][0] == '-') continue;
        operands.append(alloc, args[i]) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;
    var buf = std.ArrayList(u8).empty;
    defer buf.deinit(alloc);
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("rev", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        var it = std.mem.splitScalar(u8, data, '\n');
        var first_out = true;
        while (it.next()) |ln_raw| {
            var ln = ln_raw;
            if (ln.len > 0 and ln[ln.len - 1] == '\r') ln = ln[0 .. ln.len - 1];
            // reverse bytes
            buf.clearRetainingCapacity();
            var k = ln.len;
            while (k > 0) {
                k -= 1;
                buf.append(alloc, ln[k]) catch {};
            }
            // skip artificial final empty piece after trailing \n
            if (ln_raw.len == 0 and it.rest().len == 0 and !first_out) {
                // trailing newline produces empty last piece; don't emit extra line
            } else {
                u.out(buf.items);
                u.out("\n");
            }
            first_out = false;
        }
    }
    return rc;
}

// ============================ nl ============================
fn appletNl(args: Args, alloc: Allocator) u8 {
    var number_all = false; // -ba ; default -bt (non-empty)
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-ba")) number_all = true else if (std.mem.eql(u8, a, "-bt")) number_all = false else if (std.mem.eql(u8, a, "-n") and i + 1 < args.len) {
            i += 1; // ignore style
        } else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;
    var lineno: usize = 1;
    var nbuf: [16]u8 = undefined;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("nl", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |ln_raw| {
            var ln = ln_raw;
            if (ln.len > 0 and ln[ln.len - 1] == '\r') ln = ln[0 .. ln.len - 1];
            if (ln_raw.len == 0 and it.rest().len == 0 and data.len > 0 and data[data.len - 1] == '\n') break;
            const empty = ln.len == 0;
            if (number_all or !empty) {
                u.out(u.padInt(&nbuf, @intCast(lineno), 6, false));
                lineno += 1;
            } else {
                u.out("      ");
            }
            u.out("\t");
            u.out(ln);
            u.out("\n");
        }
    }
    return rc;
}

// ============================ fold ============================
fn appletFold(args: Args, alloc: Allocator) u8 {
    var width: usize = 80;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if ((std.mem.eql(u8, a, "-w") or std.mem.eql(u8, a, "--width")) and i + 1 < args.len) {
            i += 1;
            width = u.parseUint(args[i]) orelse width;
        } else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    if (width == 0) width = 1;
    var rc: u8 = 0;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("fold", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |ln| {
            // wrap line into chunks of `width`
            var pos: usize = 0;
            if (ln.len == 0) {
                u.out("\n");
                continue;
            }
            while (pos < ln.len) {
                const take = @min(width, ln.len - pos);
                const end = pos + take;
                u.out(ln[pos..end]);
                u.out("\n");
                pos = end;
            }
        }
    }
    return rc;
}

// ============================ cut ============================
fn appletCut(args: Args, alloc: Allocator) u8 {
    var delim: u8 = '\t';
    var fields: ?[]const u8 = null;
    var chars: ?[]const u8 = null;
    var suppress = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-d") and i + 1 < args.len) {
            i += 1;
            delim = if (args[i].len > 0) args[i][0] else 0;
        } else if (std.mem.startsWith(u8, a, "-d") and a.len > 2) {
            delim = a[2];
        } else if (std.mem.eql(u8, a, "-f") and i + 1 < args.len) {
            i += 1;
            fields = args[i];
        } else if (std.mem.startsWith(u8, a, "-f") and a.len > 2) {
            fields = a[2..];
        } else if (std.mem.eql(u8, a, "-c") and i + 1 < args.len) {
            i += 1;
            chars = args[i];
        } else if (std.mem.startsWith(u8, a, "-c") and a.len > 2) {
            chars = a[2..];
        } else if (std.mem.eql(u8, a, "-s")) {
            suppress = true;
        } else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;

    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("cut", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |ln_raw| {
            var ln = ln_raw;
            if (ln.len > 0 and ln[ln.len - 1] == '\r') ln = ln[0 .. ln.len - 1];
            if (ln_raw.len == 0 and it.rest().len == 0) break;

            if (chars) |clist| {
                // select 1-indexed character positions
                var pos: usize = 1;
                var first = true;
                var k: usize = 0;
                while (k < ln.len) : (k += 1) {
                    if (fieldSelected(clist, pos)) {
                        u.out(ln[k .. k + 1]);
                        _ = &first;
                    }
                    pos += 1;
                }
                u.out("\n");
                continue;
            }

            const flist = fields orelse {
                // no -f: output whole line
                u.out(ln);
                u.out("\n");
                continue;
            };

            // does line contain delim?
            if (std.mem.indexOfScalar(u8, ln, delim) == null) {
                if (suppress) continue;
                u.out(ln);
                u.out("\n");
                continue;
            }

            var fnum: usize = 1;
            var itf = std.mem.splitScalar(u8, ln, delim);
            var first = true;
            while (itf.next()) |fld| {
                if (fieldSelected(flist, fnum)) {
                    if (!first) {
                        var dbuf: [1]u8 = .{delim};
                        u.out(&dbuf);
                    }
                    u.out(fld);
                    first = false;
                }
                fnum += 1;
            }
            u.out("\n");
        }
    }
    return rc;
}

fn fieldSelected(list: []const u8, n: usize) bool {
    var it = std.mem.splitScalar(u8, list, ',');
    while (it.next()) |part| {
        if (part.len == 0) continue;
        if (std.mem.indexOfScalar(u8, part, '-')) |dash| {
            const a = part[0..dash];
            const b = part[dash + 1 ..];
            const lo: usize = if (a.len == 0) 1 else (u.parseUint(a) orelse continue);
            const hi: usize = if (b.len == 0) std.math.maxInt(usize) else (u.parseUint(b) orelse continue);
            if (n >= lo and n <= hi) return true;
        } else {
            if ((u.parseUint(part) orelse 0) == n) return true;
        }
    }
    return false;
}

// ============================ paste ============================
fn appletPaste(args: Args, alloc: Allocator) u8 {
    var delims: []const u8 = "\t";
    var serial = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-d") and i + 1 < args.len) {
            i += 1;
            delims = args[i];
        } else if (std.mem.eql(u8, a, "-s")) serial = true else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};

    // read all files -> list of lines per file
    var files_lines = std.ArrayList([][]const u8).empty;
    defer {
        for (files_lines.items) |fl| {
            for (fl) |ln| alloc.free(ln);
            alloc.free(fl);
        }
        files_lines.deinit(alloc);
    }
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse alloc.dupe(u8, "") catch return 1;
        defer alloc.free(data);
        var lines = std.ArrayList([]const u8).empty;
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |ln| {
            if (ln_raw_trailing(data, ln, it)) break;
            const copy = alloc.dupe(u8, ln) catch return 1;
            lines.append(alloc, copy) catch {};
        }
        files_lines.append(alloc, lines.toOwnedSlice(alloc) catch return 1) catch return 1;
    }

    if (serial) {
        // one line per file, joined with delim
        for (files_lines.items) |fl| {
            var di: usize = 0;
            for (fl, 0..) |ln, idx| {
                if (idx != 0) outDelim(delims, di);
                u.out(ln);
                di += 1;
            }
            u.out("\n");
        }
        return 0;
    }

    // parallel merge
    var maxlen: usize = 0;
    for (files_lines.items) |fl| maxlen = @max(maxlen, fl.len);
    var row: usize = 0;
    while (row < maxlen) : (row += 1) {
        var di: usize = 0;
        for (files_lines.items, 0..) |fl, col| {
            if (col != 0) outDelim(delims, di);
            if (row < fl.len) u.out(fl[row]);
            di += 1;
        }
        u.out("\n");
    }
    return 0;
}

fn ln_raw_trailing(data: []const u8, ln: []const u8, it: anytype) bool {
    // artificial empty after trailing newline
    if (data.len == 0) return false;
    if (data[data.len - 1] != '\n') return false;
    return it.rest().len == 0 and ln.len == 0;
}

fn outDelim(delims: []const u8, idx: usize) void {
    if (delims.len == 0) return;
    u.outByte(delims[idx % delims.len]);
}

// ============================ base64 ============================
fn appletBase64(args: Args, alloc: Allocator) u8 {
    var decode = false;
    var wrap: usize = 76;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-d") or std.mem.eql(u8, a, "--decode")) decode = true else if (std.mem.eql(u8, a, "-w") and i + 1 < args.len) {
            i += 1;
            wrap = u.parseUint(args[i]) orelse wrap;
        } else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};

    var rc: u8 = 0;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("base64", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        if (decode) {
            base64Decode(alloc, data);
        } else {
            base64Encode(alloc, data, wrap);
        }
    }
    return rc;
}

fn base64Encode(alloc: Allocator, data: []const u8, wrap: usize) void {
    const enc = base64.standard.Encoder;
    const n = enc.calcSize(data.len);
    const buf = alloc.alloc(u8, n) catch return;
    defer alloc.free(buf);
    const encoded = enc.encode(buf, data);
    if (wrap == 0) {
        u.out(encoded);
        u.out("\n");
        return;
    }
    var pos: usize = 0;
    while (pos < encoded.len) {
        const end = @min(pos + wrap, encoded.len);
        u.out(encoded[pos..end]);
        u.out("\n");
        pos = end;
    }
    if (encoded.len == 0) u.out("\n");
}

fn base64Decode(alloc: Allocator, data: []const u8) void {
    // strip whitespace
    var clean = std.ArrayList(u8).empty;
    defer clean.deinit(alloc);
    for (data) |c| {
        if (c == ' ' or c == '\t' or c == '\n' or c == '\r') continue;
        clean.append(alloc, c) catch {};
    }
    const dec = base64.standard.decoderWithIgnore(" \t\r\n");
    const cap = dec.calcSizeUpperBound(clean.items.len);
    const buf = alloc.alloc(u8, cap) catch return;
    defer alloc.free(buf);
    const n = dec.decode(buf, clean.items) catch return;
    u.out(buf[0..n]);
}

// ============================ strings ============================
fn appletStrings(args: Args, alloc: Allocator) u8 {
    var min_len: usize = 4;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if ((std.mem.eql(u8, a, "-n") or std.mem.eql(u8, a, "--bytes")) and i + 1 < args.len) {
            i += 1;
            min_len = u.parseUint(args[i]) orelse min_len;
        } else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath("strings", path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        var start: ?usize = null;
        var k: usize = 0;
        while (k < data.len) : (k += 1) {
            const c = data[k];
            const printable = c >= 0x20 and c <= 0x7E;
            if (printable) {
                if (start == null) start = k;
            } else {
                if (start) |s| {
                    if (k - s >= min_len) {
                        u.out(data[s..k]);
                        u.out("\n");
                    }
                    start = null;
                }
            }
        }
        if (start) |s| {
            if (data.len - s >= min_len) {
                u.out(data[s..]);
                u.out("\n");
            }
        }
    }
    return rc;
}

// ============================ cmp ============================
fn appletCmp(args: Args, alloc: Allocator) u8 {
    var quiet = false;
    var list = false;
    var no_more = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and a.len > 1 and a[0] == '-') {
            if (std.mem.eql(u8, a, "--")) {
                no_more = true;
            } else {
                var j: usize = 1;
                while (j < a.len) : (j += 1) switch (a[j]) {
                    's', 'q' => quiet = true,
                    'l' => list = true,
                    else => {},
                };
            }
        } else operands.append(alloc, a) catch {};
    }

    if (operands.items.len < 2) {
        u.err("cmp: missing operand\n");
        return 2;
    }
    const path1 = operands.items[0];
    const path2 = operands.items[1];
    const data1 = readOne(alloc, path1) orelse {
        u.failPath("cmp", path1, "cannot open");
        return 2;
    };
    defer alloc.free(data1);
    const data2 = readOne(alloc, path2) orelse {
        u.failPath("cmp", path2, "cannot open");
        return 2;
    };
    defer alloc.free(data2);

    if (std.mem.eql(u8, data1, data2)) return 0;
    if (quiet) return 1;

    const common = @min(data1.len, data2.len);
    if (list) {
        var k: usize = 0;
        while (k < common) : (k += 1) {
            if (data1[k] != data2[k]) {
                u.outf("{d} {o} {o}\n", .{ k + 1, data1[k], data2[k] });
            }
        }
        return 1;
    }

    var diff_at: usize = common;
    var k: usize = 0;
    while (k < common) : (k += 1) {
        if (data1[k] != data2[k]) {
            diff_at = k;
            break;
        }
    }
    var line: usize = 1;
    k = 0;
    while (k < diff_at) : (k += 1) {
        if (data1[k] == '\n') line += 1;
    }
    u.outf("{s} {s} differ: byte {d}, line {d}\n", .{ path1, path2, diff_at + 1, line });
    return 1;
}

// ============================ checksums ============================
const ChecksumKind = enum { md5, sha1, sha256, sha512 };

fn checksumApplet(args: Args, alloc: Allocator, kind: ChecksumKind, prog: []const u8) u8 {
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (args[i].len > 1 and args[i][0] == '-') continue;
        operands.append(alloc, args[i]) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, "-") catch {};
    var rc: u8 = 0;
    for (operands.items) |path| {
        const data = readOne(alloc, path) orelse {
            u.failPath(prog, path, "cannot open");
            rc = 1;
            continue;
        };
        defer alloc.free(data);
        printChecksum(kind, data, if (std.mem.eql(u8, path, "-")) "*stdin" else path);
    }
    return rc;
}

fn printChecksum(kind: ChecksumKind, data: []const u8, name: []const u8) void {
    var raw: [64]u8 = undefined;
    var hexbuf: [128]u8 = undefined;
    var nbytes: usize = 0;
    switch (kind) {
        .md5 => {
            var h = crypto.hash.Md5.init(.{});
            h.update(data);
            var d: [16]u8 = undefined;
            h.final(&d);
            @memcpy(raw[0..16], d[0..16]);
            nbytes = 16;
        },
        .sha1 => {
            var h = crypto.hash.Sha1.init(.{});
            h.update(data);
            var d: [20]u8 = undefined;
            h.final(&d);
            @memcpy(raw[0..20], d[0..20]);
            nbytes = 20;
        },
        .sha256 => {
            var h = crypto.hash.sha2.Sha256.init(.{});
            h.update(data);
            var d: [32]u8 = undefined;
            h.final(&d);
            @memcpy(raw[0..32], d[0..32]);
            nbytes = 32;
        },
        .sha512 => {
            var h = crypto.hash.sha2.Sha512.init(.{});
            h.update(data);
            var d: [64]u8 = undefined;
            h.final(&d);
            @memcpy(raw[0..64], d[0..64]);
            nbytes = 64;
        },
    }
    const hex = hexEncode(hexbuf[0..], raw[0..nbytes]);
    u.outf("{s}  {s}\n", .{ hex, name });
}

fn hexEncode(out: []u8, bytes: []const u8) []const u8 {
    const h = "0123456789abcdef";
    for (bytes, 0..) |b, i| {
        out[i * 2] = h[b >> 4];
        out[i * 2 + 1] = h[b & 0xF];
    }
    return out[0 .. bytes.len * 2];
}

fn appletMd5sum(args: Args, alloc: Allocator) u8 {
    return checksumApplet(args, alloc, .md5, "md5sum");
}
fn appletSha1sum(args: Args, alloc: Allocator) u8 {
    return checksumApplet(args, alloc, .sha1, "sha1sum");
}
fn appletSha256sum(args: Args, alloc: Allocator) u8 {
    return checksumApplet(args, alloc, .sha256, "sha256sum");
}
fn appletSha512sum(args: Args, alloc: Allocator) u8 {
    return checksumApplet(args, alloc, .sha512, "sha512sum");
}

// ============================ stat ============================
fn appletStat(args: Args, alloc: Allocator) u8 {
    var follow = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-L") or std.mem.eql(u8, a, "--dereference")) follow = true else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) {
        u.err("stat: missing operand\n");
        return 1;
    }
    var rc: u8 = 0;
    for (operands.items) |path| {
        const st = sys.statPath(alloc, path, follow) orelse {
            u.failPath("stat", path, "cannot stat");
            rc = 1;
            continue;
        };
        printStat(alloc, path, &st);
    }
    return rc;
}

fn printStat(alloc: Allocator, path: []const u8, st: *const sys.ZBoxStat) void {
    var modebuf: [10]u8 = undefined;
    const modestr = formatMode(st.mode, &modebuf);
    var atimebuf: [64]u8 = undefined;
    var mtimebuf: [64]u8 = undefined;
    var ctimebuf: [64]u8 = undefined;
    var typebuf: [32]u8 = undefined;
    const ftype = std.fmt.bufPrint(&typebuf, "{s}", .{fileTypeName(st.mode)}) catch "unknown";
    var unamebuf: [256]u8 = undefined;
    const uname = blk: {
        if (sys.userName(alloc, st.uid)) |nm| {
            defer alloc.free(nm);
            const cp = std.fmt.bufPrint(&unamebuf, "{s}", .{nm}) catch break :blk "?";
            break :blk cp;
        }
        break :blk "?";
    };
    u.outf("  File: {s}\n", .{path});
    u.outf("  Size: {d}\tBlocks: {d}\tIO Block: {d}\t{s}\n", .{ st.size, st.blocks, st.blksize, ftype });
    u.outf("Device: {x}\tInode: {d}\tLinks: {d}\n", .{ st.dev, st.ino, st.nlink });
    u.outf("Access: ({o:0>4}/{s})\tUid: ({d}/{s})\tGid: ({d})\n", .{ st.mode & 0o7777, modestr, st.uid, uname, st.gid });
    u.outf("Access: {s}\n", .{formatEpoch(st.atime_sec, &atimebuf)});
    u.outf("Modify: {s}\n", .{formatEpoch(st.mtime_sec, &mtimebuf)});
    u.outf("Change: {s}\n", .{formatEpoch(st.ctime_sec, &ctimebuf)});
}

fn fileTypeName(mode: u32) []const u8 {
    return switch (sys.modeType(mode)) {
        sys.S_IFDIR => "directory",
        sys.S_IFREG => "regular file",
        sys.S_IFLNK => "symbolic link",
        sys.S_IFCHR => "character special file",
        sys.S_IFBLK => "block special file",
        sys.S_IFIFO => "fifo",
        sys.S_IFSOCK => "socket",
        else => "unknown",
    };
}

// ============================ du ============================
fn appletDu(args: Args, alloc: Allocator) u8 {
    var summary = false;
    var all = false;
    var apparent = false; // -b apparent size in bytes
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {
            var j: usize = 1;
            while (j < a.len) : (j += 1) switch (a[j]) {
                's' => summary = true,
                'a' => all = true,
                'b' => apparent = true,
                else => {},
            };
        } else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, ".") catch {};
    for (operands.items) |path| {
        var ctx = DuCtx{ .alloc = alloc, .summary = summary, .all = all, .apparent = apparent, .out_path = path };
        const total = duRecursive(&ctx, path, true);
        if (summary or !ctx.printed_root) printDu(total, path, apparent);
    }
    return 0;
}

const DuCtx = struct {
    alloc: Allocator,
    summary: bool,
    all: bool,
    apparent: bool,
    out_path: []const u8,
    printed_root: bool = false,
};

fn duRecursive(ctx: *DuCtx, path: []const u8, is_root: bool) u64 {
    const alloc = ctx.alloc;
    const scan_path = trimTrailingSlashes(path);
    const st = sys.statPath(alloc, scan_path, false) orelse return 0;
    // blocks in 512 units; apparent uses size for files
    var self_blocks: u64 = if (ctx.apparent) @intCast(@max(st.size, 0)) else @intCast(@max(st.blocks, 0));
    if (sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, scan_path) orelse return self_blocks;
        defer sys.freeNames(alloc, names);
        for (names) |nm| {
            const child = u.pathJoin(alloc, scan_path, nm) orelse continue;
            defer alloc.free(child);
            const child_total = duRecursive(ctx, child, false);
            self_blocks += child_total;
            // print child dirs / files when -a, or dirs when not summary
            if (!ctx.summary) {
                const cst = sys.statPath(alloc, child, false);
                const is_dir = cst != null and sys.isDir(cst.?.mode);
                if (ctx.all or is_dir) printDu(child_total, child, ctx.apparent);
            }
        }
    }
    if (is_root) ctx.printed_root = !ctx.summary; // root printed by caller if summary
    return self_blocks;
}

fn printDu(units512: u64, path: []const u8, apparent: bool) void {
    const shown = if (apparent) units512 else (units512 + 1) / 2; // 512->1024
    u.outf("{d}\t{s}\n", .{ shown, path });
}

// ============================ df ============================
fn appletDf(args: Args, alloc: Allocator) u8 {
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len == 0) operands.append(alloc, ".") catch {};

    u.out("Filesystem        1K-blocks      Used Available Use% Mounted on\n");
    var rc: u8 = 0;
    for (operands.items) |path| {
        const v = sys.statvfs(alloc, path) orelse {
            u.failPath("df", path, "cannot read filesystem");
            rc = 1;
            continue;
        };
        const bsize = if (v.f_frsize != 0) v.f_frsize else v.f_bsize;
        const total_k: u64 = (@as(u64, v.f_blocks) * bsize) / 1024;
        const free_k: u64 = (@as(u64, v.f_bavail) * bsize) / 1024;
        const used_k: u64 = if (total_k > free_k) total_k - free_k else 0;
        const pct: u64 = if (total_k > 0) (used_k * 100 + total_k - 1) / total_k else 0;
        var namebuf: [256]u8 = undefined;
        const fsname = std.fmt.bufPrint(&namebuf, "{s}", .{path}) catch path;
        u.outf("{s:<16} {d:>10} {d:>9} {d:>9} {d:>3}% {s}\n", .{ fsname, total_k, used_k, free_k, pct, path });
    }
    return rc;
}

// ============================ mktemp ============================
fn appletMktemp(args: Args, alloc: Allocator) u8 {
    var make_dir = false;
    var template: []const u8 = "tmp.XXXXXX";
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-d")) make_dir = true else if (a.len > 1 and a[0] == '-') {} else template = a;
    }
    // build writable NUL-terminated buffer
    const tbuf = alloc.dupeSentinel(u8, template, 0) catch return 1;
    defer alloc.free(tbuf);

    if (make_dir) {
        if (sys.mkdtemp(tbuf.ptr)) |p| {
            u.out(std.mem.span(p));
            u.out("\n");
            return 0;
        }
        u.fail("mktemp", "cannot create temporary directory");
        return 1;
    }
    const fd = sys.mkstemp(tbuf.ptr);
    if (fd < 0) {
        u.fail("mktemp", "cannot create temporary file");
        return 1;
    }
    _ = sys.close(fd);
    u.out(std.mem.span(@as([*:0]u8, @ptrCast(tbuf.ptr))));
    u.out("\n");
    return 0;
}

// ============================ unlink ============================
fn appletUnlink(args: Args, alloc: Allocator) u8 {
    const path_idx: usize = if (args.len >= 2 and std.mem.eql(u8, args[1], "--")) 2 else 1;
    if (args.len <= path_idx) {
        u.err("unlink: missing operand\n");
        return 1;
    }
    const path = args[path_idx];
    const z = sys.z(alloc, path) orelse return 1;
    defer alloc.free(z);
    if (sys.unlink(z) != 0) {
        u.failPath("unlink", path, "cannot unlink");
        return 1;
    }
    return 0;
}

// ============================ mkfifo ============================
fn appletMkfifo(args: Args, alloc: Allocator) u8 {
    var rc: u8 = 0;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len > 1 and a[0] == '-') continue;
        const z = sys.z(alloc, a) orelse continue;
        if (sys.mkfifo(z, 0o666) != 0) {
            u.failPath("mkfifo", a, "cannot create fifo");
            rc = 1;
        }
        alloc.free(z);
    }
    return rc;
}

// ============================ chgrp ============================
fn appletChgrp(args: Args, alloc: Allocator) u8 {
    var recursive = false;
    var operands = std.ArrayList([]const u8).empty;
    defer operands.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-R")) recursive = true else if (a.len > 1 and a[0] == '-') {} else operands.append(alloc, a) catch {};
    }
    if (operands.items.len < 2) {
        u.err("chgrp: missing operand\n");
        return 1;
    }
    const gid = sys.getGid(alloc, operands.items[0]) orelse {
        u.failPath("chgrp", operands.items[0], "invalid group");
        return 1;
    };
    var rc: u8 = 0;
    for (operands.items[1..]) |path| {
        if (!chgrpOne(alloc, path, gid, recursive)) rc = 1;
    }
    return rc;
}

fn chgrpOne(alloc: Allocator, path: []const u8, gid: u32, recursive: bool) bool {
    const lstat_path = if (recursive) trimTrailingSlashes(path) else path;
    const z = sys.z(alloc, lstat_path) orelse return false;
    defer alloc.free(z);
    if (!recursive) return sys.chown(z, 0xFFFFFFFF, gid) == 0; // uid -1 unchanged

    const st = sys.statPath(alloc, lstat_path, false) orelse return false;
    if (sys.isLnk(st.mode)) return true; // never follow symlinks in recursive mode
    var ok = sys.chown(z, 0xFFFFFFFF, gid) == 0; // uid -1 unchanged
    if (sys.isDir(st.mode)) {
        const names = sys.listDir(alloc, lstat_path) orelse return ok;
        defer sys.freeNames(alloc, names);
        for (names) |nm| {
            const child = u.pathJoin(alloc, lstat_path, nm) orelse continue;
            defer alloc.free(child);
            if (!chgrpOne(alloc, child, gid, true)) ok = false;
        }
    }
    return ok;
}

// ============================ nproc ============================
fn appletNproc(args: Args, alloc: Allocator) u8 {
    _ = args;
    _ = alloc;
    u.outf("{d}\n", .{sys.nproc()});
    return 0;
}

// ============================ tty ============================
fn appletTty(args: Args, alloc: Allocator) u8 {
    _ = args;
    _ = alloc;
    if (sys.isatty(0) == 0) {
        u.out("not a tty\n");
        return 1;
    }
    if (sys.ttyname(0)) |name| {
        u.out(std.mem.span(name));
        u.out("\n");
    } else {
        u.out("not a tty\n");
        return 1;
    }
    return 0;
}

// ============================ killall ============================
fn appletKillall(args: Args, alloc: Allocator) u8 {
    var sig: c_int = sys.SIGTERM;
    var target: ?[]const u8 = null;
    var i: usize = 1;
    var no_more = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!no_more and std.mem.eql(u8, a, "--")) {
            no_more = true;
        } else if (!no_more and std.mem.eql(u8, a, "-s")) {
            if (i + 1 >= args.len) {
                u.err("killall: missing signal name\n");
                return 2;
            }
            i += 1;
            sig = signalFromName(args[i]) orelse {
                u.failPath("killall", args[i], "invalid signal");
                return 2;
            };
        } else if (!no_more and a.len > 1 and a[0] == '-') {
            sig = signalFromName(a[1..]) orelse {
                u.failPath("killall", a[1..], "invalid signal");
                return 2;
            };
        } else target = a;
    }
    const name = target orelse {
        u.err("killall: missing process name\n");
        return 1;
    };

    const my_pid = sys.getpid();
    const names = sys.listDir(alloc, "/proc") orelse {
        u.err("killall: cannot read /proc\n");
        return 1;
    };
    defer sys.freeNames(alloc, names);

    var killed: usize = 0;
    for (names) |nm| {
        // numeric pid entries
        var pid: c_int = 0;
        var ok = nm.len > 0;
        for (nm) |c| {
            if (!std.ascii.isDigit(c)) {
                ok = false;
                break;
            }
            pid = pid * 10 + @as(c_int, c - '0');
        }
        if (!ok) continue;
        if (pid == my_pid) continue;

        // read /proc/<pid>/comm
        const commpath = u.pathJoin(alloc, "/proc", nm) orelse continue;
        defer alloc.free(commpath);
        const commfile = u.pathJoin(alloc, commpath, "comm") orelse continue;
        defer alloc.free(commfile);
        const commdata = u.readFile(alloc, commfile) orelse continue;
        defer alloc.free(commdata);
        const comm = std.mem.trim(u8, commdata, " \t\r\n");
        if (!std.mem.eql(u8, comm, name)) continue;
        if (sys.kill(pid, sig) == 0) killed += 1;
    }

    if (killed == 0) {
        u.failPath("killall", name, "no process found");
        return 1;
    }
    return 0;
}

// ============================ expr ============================
fn appletExpr(args: Args, alloc: Allocator) u8 {
    _ = alloc;
    if (args.len < 2) return 1;
    // join tokens (expr semantics: args already split); evaluate
    // find result via simple recursive parser over a token slice
    const tokens = args[1..];
    var pos: usize = 0;
    const result = exprParse(tokens, &pos, 0) orelse {
        u.out("syntax error\n");
        return 2;
    };
    u.outf("{d}\n", .{result});
    // exit status: 1 if result is 0 or empty
    return if (result == 0) 1 else 0;
}

fn exprToken(s: []const u8) i64 {
    return u.parseInt(s) orelse 0;
}

// precedence climbing
fn exprPrec(op: []const u8) i32 {
    if (std.mem.eql(u8, op, "|")) return 1;
    if (std.mem.eql(u8, op, "&")) return 2;
    if (std.mem.eql(u8, op, "<") or std.mem.eql(u8, op, "<=") or std.mem.eql(u8, op, ">") or std.mem.eql(u8, op, ">=") or std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==") or std.mem.eql(u8, op, "!=")) return 3;
    if (std.mem.eql(u8, op, "+") or std.mem.eql(u8, op, "-")) return 4;
    if (std.mem.eql(u8, op, "*") or std.mem.eql(u8, op, "/") or std.mem.eql(u8, op, "%")) return 5;
    return -1;
}

fn exprParse(tokens: []const [:0]const u8, pos: *usize, min_prec: i32) ?i64 {
    var lhs = exprAtom(tokens, pos) orelse return null;
    while (pos.* < tokens.len) {
        const op = tokens[pos.*];
        const prec = exprPrec(op);
        if (prec < min_prec or prec < 0) break;
        pos.* += 1;
        var rhs = exprParse(tokens, pos, prec + 1) orelse return null;
        // comparison/string ops on raw strings simplified to integer compare
        if (std.mem.eql(u8, op, "+")) {
            lhs = std.math.add(i64, lhs, rhs) catch return null;
        } else if (std.mem.eql(u8, op, "-")) {
            lhs = std.math.sub(i64, lhs, rhs) catch return null;
        } else if (std.mem.eql(u8, op, "*")) {
            lhs = std.math.mul(i64, lhs, rhs) catch return null;
        } else if (std.mem.eql(u8, op, "/")) {
            if (rhs == 0) return null;
            if (lhs == std.math.minInt(i64) and rhs == -1) return null;
            lhs = @divTrunc(lhs, rhs);
        } else if (std.mem.eql(u8, op, "%")) {
            if (rhs == 0) return null;
            if (lhs == std.math.minInt(i64) and rhs == -1) return null;
            lhs = @mod(lhs, rhs);
        } else if (std.mem.eql(u8, op, "<")) lhs = boolInt(lhs < rhs) else if (std.mem.eql(u8, op, "<=")) lhs = boolInt(lhs <= rhs) else if (std.mem.eql(u8, op, ">")) lhs = boolInt(lhs > rhs) else if (std.mem.eql(u8, op, ">=")) lhs = boolInt(lhs >= rhs) else if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) lhs = boolInt(lhs == rhs) else if (std.mem.eql(u8, op, "!=")) lhs = boolInt(lhs != rhs) else if (std.mem.eql(u8, op, "&")) {
            lhs = if (lhs != 0 and rhs != 0) lhs else 0;
        } else if (std.mem.eql(u8, op, "|")) {
            lhs = if (lhs != 0) lhs else rhs;
        }
        _ = &rhs;
    }
    return lhs;
}

fn exprAtom(tokens: []const [:0]const u8, pos: *usize) ?i64 {
    if (pos.* >= tokens.len) return null;
    const t = tokens[pos.*];
    if (std.mem.eql(u8, t, "(")) {
        pos.* += 1;
        const v = exprParse(tokens, pos, 0) orelse return null;
        if (pos.* < tokens.len and std.mem.eql(u8, tokens[pos.*], ")")) pos.* += 1;
        return v;
    }
    pos.* += 1;
    return exprToken(t);
}

fn boolInt(b: bool) i64 {
    return if (b) 1 else 0;
}

// ============================ xargs ============================
fn appletXargs(args: Args, alloc: Allocator) u8 {
    var delim: ?u8 = null; // -0 null sep
    var max_per: ?usize = null; // -n
    // find command start
    var i: usize = 1;
    var cmd_start: usize = args.len;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-0")) {
            delim = 0;
        } else if (std.mem.eql(u8, a, "-n")) {
            if (i + 1 >= args.len) {
                u.err("xargs: -n requires a number\n");
                return 1;
            }
            i += 1;
            max_per = u.parseUint(args[i]) orelse {
                u.failPath("xargs", args[i], "invalid number");
                return 1;
            };
        } else if (std.mem.startsWith(u8, a, "-n") and a.len > 2) {
            max_per = u.parseUint(a[2..]) orelse {
                u.failPath("xargs", a[2..], "invalid number");
                return 1;
            };
        } else if (a.len > 1 and a[0] == '-') {
            // unknown flag; ignore
        } else {
            cmd_start = i;
            break;
        }
    }

    // read all stdin
    const data = u.readAll(alloc, u.STDIN) orelse return 1;
    defer alloc.free(data);

    // split into tokens
    var tokens = std.ArrayList([]const u8).empty;
    defer tokens.deinit(alloc);
    const sep: u8 = delim orelse 0xFF; // 0xFF sentinel meaning "whitespace"
    if (delim != null) {
        var it = std.mem.splitScalar(u8, data, sep);
        while (it.next()) |t| {
            if (t.len == 0) continue;
            tokens.append(alloc, t) catch {};
        }
    } else {
        var it = std.mem.tokenizeAny(u8, data, " \t\r\n");
        while (it.next()) |t| tokens.append(alloc, t) catch {};
    }

    // base command
    var base = std.ArrayList([*:0]u8).empty;
    defer base.deinit(alloc);
    if (cmd_start >= args.len) {
        base.append(alloc, @constCast("echo")) catch {};
    } else {
        var k = cmd_start;
        while (k < args.len) : (k += 1) base.append(alloc, @constCast(args[k].ptr)) catch {};
    }

    var rc: u8 = 0;
    if (max_per) |n| {
        if (n == 0) {
            u.err("xargs: -n must be at least 1\n");
            return 1;
        }
    }
    const per = max_per orelse (if (tokens.items.len == 0) @as(usize, 1) else tokens.items.len);
    if (per == 0) return 1; // defensive; -n 0 is rejected above

    // run in batches
    var pos: usize = 0;
    while (true) {
        var cargv = std.ArrayList(?[*:0]u8).empty;
        defer cargv.deinit(alloc);
        for (base.items) |b| cargv.append(alloc, b) catch {};
        // append up to `per` tokens
        var added: usize = 0;
        while (pos < tokens.items.len and added < per) : (pos += 1) {
            added += 1;
            // need NUL-terminated token; dupe
            const z = alloc.dupeSentinel(u8, tokens.items[pos], 0) catch continue;
            cargv.append(alloc, z.ptr) catch {};
        }
        cargv.append(alloc, null) catch {};

        // always run at least once
        const pid = sys.fork();
        if (pid == 0) {
            // child
            _ = sys.execvp(base.items[0], @ptrCast(cargv.items.ptr));
            // exec failed
            sys.exitChild(127);
        } else if (pid > 0) {
            var status: c_int = 0;
            _ = sys.waitpid(pid, &status, 0);
            if (status != 0) rc = 1;
        }

        if (pos >= tokens.items.len) break;
        if (tokens.items.len == 0) break;
    }
    return rc;
}

// ============================ registry ============================
pub const applets = [_]Applet{
    // --- pure C applets (csrc/applets_c.c) ---
    .{ .name = "true", .kind = .c, .func_c = zbox_applet_true, .help = "Do nothing, successfully" },
    .{ .name = "false", .kind = .c, .func_c = zbox_applet_false, .help = "Do nothing, unsuccessfully" },
    .{ .name = "yes", .kind = .c, .func_c = zbox_applet_yes, .help = "Repeatedly output a line" },
    .{ .name = "sleep", .kind = .c, .func_c = zbox_applet_sleep, .help = "Pause for seconds" },
    .{ .name = "basename", .kind = .c, .func_c = zbox_applet_basename, .help = "Strip directory and suffix" },
    .{ .name = "dirname", .kind = .c, .func_c = zbox_applet_dirname, .help = "Strip last component" },
    .{ .name = "uname", .kind = .c, .func_c = zbox_applet_uname, .help = "System information" },
    .{ .name = "hostname", .kind = .c, .func_c = zbox_applet_hostname, .help = "Print hostname" },
    .{ .name = "whoami", .kind = .c, .func_c = zbox_applet_whoami, .help = "Print current user" },
    .{ .name = "date", .kind = .c, .func_c = zbox_applet_date, .help = "Print date and time" },
    .{ .name = "printenv", .kind = .c, .func_c = zbox_applet_printenv, .help = "Print environment" },

    // --- Zig applets ---
    .{ .name = "echo", .func_zig = appletEcho, .help = "Display a line of text" },
    .{ .name = "printf", .func_zig = appletPrintf, .help = "Format and print data" },
    .{ .name = "pwd", .func_zig = appletPwd, .help = "Print working directory" },
    .{ .name = "cat", .func_zig = appletCat, .help = "Concatenate files" },
    .{ .name = "ls", .func_zig = appletLs, .help = "List directory contents" },
    .{ .name = "cp", .func_zig = appletCp, .help = "Copy files/directories" },
    .{ .name = "mv", .func_zig = appletMv, .help = "Move/rename files" },
    .{ .name = "rm", .func_zig = appletRm, .help = "Remove files/directories" },
    .{ .name = "mkdir", .func_zig = appletMkdir, .help = "Create directories" },
    .{ .name = "rmdir", .func_zig = appletRmdir, .help = "Remove empty directories" },
    .{ .name = "touch", .func_zig = appletTouch, .help = "Create/update file timestamps" },
    .{ .name = "ln", .func_zig = appletLn, .help = "Create links" },
    .{ .name = "readlink", .func_zig = appletReadlink, .help = "Print symlink target" },
    .{ .name = "realpath", .func_zig = appletRealpath, .help = "Canonicalize paths" },
    .{ .name = "chmod", .func_zig = appletChmod, .help = "Change file mode" },
    .{ .name = "chown", .func_zig = appletChown, .help = "Change file owner/group" },
    .{ .name = "head", .func_zig = appletHead, .help = "Output first lines" },
    .{ .name = "tail", .func_zig = appletTail, .help = "Output last lines" },
    .{ .name = "wc", .func_zig = appletWc, .help = "Count lines/words/bytes" },
    .{ .name = "env", .func_zig = appletEnv, .help = "Print/run with environment" },
    .{ .name = "seq", .func_zig = appletSeq, .help = "Print a sequence of numbers" },
    .{ .name = "tee", .func_zig = appletTee, .help = "Copy stdin to files" },
    .{ .name = "sync", .func_zig = appletSync, .help = "Flush filesystem buffers" },
    .{ .name = "grep", .func_zig = appletGrep, .help = "Match lines in text" },
    .{ .name = "find", .func_zig = appletFind, .help = "Search filesystem" },
    .{ .name = "which", .func_zig = appletWhich, .help = "Locate executables in PATH" },
    .{ .name = "test", .func_zig = appletTest, .help = "Evaluate conditional expression" },
    .{ .name = "[", .func_zig = appletTest, .help = "Evaluate conditional expression" },
    .{ .name = "sort", .func_zig = appletSort, .help = "Sort lines" },
    .{ .name = "uniq", .func_zig = appletUniq, .help = "Filter duplicate lines" },
    .{ .name = "tr", .func_zig = appletTr, .help = "Translate characters" },
    .{ .name = "kill", .func_zig = appletKill, .help = "Send signals" },
    .{ .name = "id", .func_zig = appletId, .help = "Print user/group ids" },
    .{ .name = "clear", .func_zig = appletClear, .help = "Clear the terminal" },

    // --- extended applets (Zig) ---
    .{ .name = "tac", .func_zig = appletTac, .help = "Concatenate and reverse lines" },
    .{ .name = "rev", .func_zig = appletRev, .help = "Reverse each line" },
    .{ .name = "nl", .func_zig = appletNl, .help = "Number lines" },
    .{ .name = "fold", .func_zig = appletFold, .help = "Wrap lines to width" },
    .{ .name = "cut", .func_zig = appletCut, .help = "Select fields/characters" },
    .{ .name = "paste", .func_zig = appletPaste, .help = "Merge lines of files" },
    .{ .name = "base64", .func_zig = appletBase64, .help = "Base64 encode/decode" },
    .{ .name = "cmp", .func_zig = appletCmp, .help = "Compare files byte by byte" },
    .{ .name = "strings", .func_zig = appletStrings, .help = "Print printable strings" },
    .{ .name = "md5sum", .func_zig = appletMd5sum, .help = "MD5 checksum" },
    .{ .name = "sha1sum", .func_zig = appletSha1sum, .help = "SHA-1 checksum" },
    .{ .name = "sha256sum", .func_zig = appletSha256sum, .help = "SHA-256 checksum" },
    .{ .name = "sha512sum", .func_zig = appletSha512sum, .help = "SHA-512 checksum" },
    .{ .name = "stat", .func_zig = appletStat, .help = "Display file status" },
    .{ .name = "du", .func_zig = appletDu, .help = "Disk usage" },
    .{ .name = "df", .func_zig = appletDf, .help = "Filesystem usage" },
    .{ .name = "mktemp", .func_zig = appletMktemp, .help = "Create temp file/dir" },
    .{ .name = "unlink", .func_zig = appletUnlink, .help = "Remove a file" },
    .{ .name = "mkfifo", .func_zig = appletMkfifo, .help = "Create named pipe" },
    .{ .name = "chgrp", .func_zig = appletChgrp, .help = "Change group" },
    .{ .name = "nproc", .func_zig = appletNproc, .help = "Print CPU count" },
    .{ .name = "tty", .func_zig = appletTty, .help = "Print terminal name" },
    .{ .name = "killall", .func_zig = appletKillall, .help = "Kill by process name" },
    .{ .name = "expr", .func_zig = appletExpr, .help = "Evaluate expression" },
    .{ .name = "xargs", .func_zig = appletXargs, .help = "Build command lines" },
};

pub fn findApplet(name: []const u8) ?Applet {
    for (applets) |a| {
        if (std.mem.eql(u8, a.name, name)) return a;
    }
    return null;
}

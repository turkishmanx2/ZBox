// util.zig - output, string and formatting helpers shared by applets.
const std = @import("std");
const sys = @import("sys.zig");

pub const STDIN: c_int = 0;
pub const STDOUT: c_int = 1;
pub const STDERR: c_int = 2;

pub fn writeAll(fd: c_int, data: []const u8) void {
    var off: usize = 0;
    while (off < data.len) {
        const n = sys.write(fd, data.ptr + off, data.len - off);
        if (n < 0) return; // EPIPE / error: stop silently like many tools
        if (n == 0) return;
        off += @intCast(n);
    }
}

pub fn out(s: []const u8) void {
    writeAll(STDOUT, s);
}

pub fn outByte(c: u8) void {
    writeAll(STDOUT, &[_]u8{c});
}

pub fn err(s: []const u8) void {
    writeAll(STDERR, s);
}

pub fn outf(comptime fmt: []const u8, args: anytype) void {
    var buf: [8192]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch blk: {
        // truncated; print what fit
        break :blk buf[0..buf.len];
    };
    out(s);
}

pub fn errf(comptime fmt: []const u8, args: anytype) void {
    var buf: [8192]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch blk: {
        break :blk buf[0..buf.len];
    };
    err(s);
}

/// Print `prog: message\n` style diagnostic.
pub fn fail(prog: []const u8, msg: []const u8) void {
    errf("{s}: {s}\n", .{ prog, msg });
}

pub fn failPath(prog: []const u8, path: []const u8, msg: []const u8) void {
    errf("{s}: {s}: {s}\n", .{ prog, path, msg });
}

pub const ReadResult = struct { data: []u8, ok: bool };

/// Read entire stream `fd` into a freshly allocated buffer.
pub fn readAll(alloc: std.mem.Allocator, fd: c_int) ?[]u8 {
    var list = std.ArrayList(u8).empty;
    defer list.deinit(alloc);
    var chunk: [8192]u8 = undefined;
    while (true) {
        const n = sys.read(fd, &chunk, chunk.len);
        if (n < 0) return null; // read error
        if (n == 0) break;
        list.appendSlice(alloc, chunk[0..@intCast(n)]) catch return null;
    }
    return list.toOwnedSlice(alloc) catch null;
}

/// Read entire named file. `-` means stdin.
pub fn readFile(alloc: std.mem.Allocator, path: []const u8) ?[]u8 {
    if (std.mem.eql(u8, path, "-")) return readAll(alloc, STDIN);
    const zpath = sys.z(alloc, path) orelse return null;
    defer alloc.free(zpath);
    const fd = sys.open(zpath, sys.O_RDONLY);
    if (fd < 0) return null;
    defer _ = sys.close(fd);
    return readAll(alloc, fd);
}

pub fn baseName(path: []const u8) []const u8 {
    if (path.len == 0) return path;
    // strip trailing slashes
    var end = path.len;
    while (end > 1 and path[end - 1] == '/') end -= 1;
    var start: usize = 0;
    var i: usize = 0;
    while (i < end) : (i += 1) {
        if (path[i] == '/') start = i + 1;
    }
    return path[start..end];
}

pub fn dirName(alloc: std.mem.Allocator, path: []const u8) []const u8 {
    var len = path.len;
    if (len == 0) return ".";
    while (len > 1 and path[len - 1] == '/') len -= 1;
    var last: ?usize = null;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        if (path[i] == '/') last = i;
    }
    const idx = last orelse return ".";
    var dlen = idx;
    if (dlen == 0) return "/";
    while (dlen > 1 and path[dlen - 1] == '/') dlen -= 1;
    const copy = alloc.dupe(u8, path[0..dlen]) catch return ".";
    return copy;
}

pub fn pathJoin(alloc: std.mem.Allocator, a: []const u8, b: []const u8) ?[]const u8 {
    if (a.len == 0) return alloc.dupe(u8, b) catch null;
    const need_sep = a[a.len - 1] != '/';
    const total = a.len + (if (need_sep) @as(usize, 1) else 0) + b.len;
    const buf = alloc.alloc(u8, total) catch return null;
    @memcpy(buf[0..a.len], a);
    var off = a.len;
    if (need_sep) {
        buf[off] = '/';
        off += 1;
    }
    @memcpy(buf[off..][0..b.len], b);
    return buf;
}

/// Simple glob matcher supporting `*`, `?`, and `[...]` (with `!`/`^` negation).
pub fn globMatch(pattern: []const u8, name: []const u8) bool {
    return globMatchInner(pattern, name);
}

fn globMatchInner(pat: []const u8, s: []const u8) bool {
    var pi: usize = 0;
    var si: usize = 0;
    var star_pi: ?usize = null;
    var star_si: usize = 0;

    while (si < s.len) {
        if (pi < pat.len and (pat[pi] == '?' or pat[pi] == s[si])) {
            pi += 1;
            si += 1;
        } else if (pi < pat.len and pat[pi] == '[') {
            // find closing ]
            var j = pi + 1;
            if (j < pat.len and (pat[j] == '!' or pat[j] == '^')) j += 1;
            if (j < pat.len and pat[j] == ']') j += 1; // literal ] first
            while (j < pat.len and pat[j] != ']') j += 1;
            if (j < pat.len and matchClass(pat[pi + 1 .. j], s[si])) {
                pi = j + 1;
                si += 1;
            } else {
                // backtrack on star
                if (star_pi) |sp| {
                    pi = sp + 1;
                    star_si += 1;
                    si = star_si;
                } else return false;
            }
        } else if (pi < pat.len and pat[pi] == '*') {
            star_pi = pi;
            star_si = si;
            pi += 1;
        } else if (star_pi) |sp| {
            pi = sp + 1;
            star_si += 1;
            si = star_si;
        } else return false;
    }
    while (pi < pat.len and pat[pi] == '*') pi += 1;
    return pi == pat.len;
}

fn matchClass(class: []const u8, ch: u8) bool {
    if (class.len == 0) return false;
    var negate = false;
    var idx: usize = 0;
    if (class[0] == '!' or class[0] == '^') {
        negate = true;
        idx = 1;
    }
    var matched = false;
    var i = idx;
    while (i < class.len) : (i += 1) {
        if (i + 2 < class.len and class[i + 1] == '-') {
            if (class[i] <= ch and ch <= class[i + 2]) matched = true;
            i += 2;
        } else if (class[i] == ch) matched = true;
    }
    return matched != negate;
}

pub fn parseInt(s: []const u8) ?i64 {
    if (s.len == 0) return null;
    return std.fmt.parseInt(i64, s, 10) catch null;
}

pub fn parseUint(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    return std.fmt.parseInt(u64, s, 10) catch null;
}

/// Parse octal mode like 644 / 0755.
pub fn parseOctal(s: []const u8) ?u32 {
    if (s.len == 0) return null;
    return std.fmt.parseInt(u32, s, 8) catch null;
}

/// Format integer into buf, left-padding to `width`. `zero` pads with '0'.
pub fn padInt(buf: []u8, value: i64, width: usize, zero: bool) []const u8 {
    var tmp: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&tmp, "{d}", .{value}) catch return buf[0..0];
    const padn = if (s.len >= width) 0 else width - s.len;
    var oi: usize = 0;
    var i: usize = 0;
    // zero-padding goes after a leading '-' for negatives
    var num_start: usize = 0;
    if (zero and s.len > 0 and s[0] == '-' and oi < buf.len) {
        buf[oi] = '-';
        oi += 1;
        num_start = 1;
    }
    while (i < padn) : (i += 1) {
        if (oi >= buf.len) break;
        buf[oi] = if (zero) '0' else ' ';
        oi += 1;
    }
    const body = s[num_start..];
    var k: usize = 0;
    while (k < body.len and oi < buf.len) : (k += 1) {
        buf[oi] = body[k];
        oi += 1;
    }
    return buf[0..oi];
}

/// Pad a string on the right to `width` with spaces.
pub fn padRight(buf: []u8, s: []const u8, width: usize) []const u8 {
    var oi: usize = 0;
    var k: usize = 0;
    while (k < s.len and oi < buf.len) : (k += 1) {
        buf[oi] = s[k];
        oi += 1;
    }
    while (oi < width and oi < buf.len) : (oi += 1) buf[oi] = ' ';
    return buf[0..oi];
}

/// Pad a string on the left to `width` with spaces.
pub fn padLeft(buf: []u8, s: []const u8, width: usize) []const u8 {
    var oi: usize = 0;
    const padn = if (s.len >= width) 0 else width - s.len;
    var i: usize = 0;
    while (i < padn and oi < buf.len) : (i += 1) {
        buf[oi] = ' ';
        oi += 1;
    }
    var k: usize = 0;
    while (k < s.len and oi < buf.len) : (k += 1) {
        buf[oi] = s[k];
        oi += 1;
    }
    return buf[0..oi];
}

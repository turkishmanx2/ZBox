// sys.zig - libc externs, constants, and OS shims for ZBox applets.
const std = @import("std");

// ---------------- C shims from csrc/zbox_c.c ----------------
pub const ZBoxStat = extern struct {
    dev: u64,
    ino: u64,
    nlink: u64,
    mode: u32,
    uid: u32,
    gid: u32,
    rdev: u64,
    size: i64,
    blocks: i64,
    blksize: i64,
    atime_sec: i64,
    atime_nsec: i64,
    mtime_sec: i64,
    mtime_nsec: i64,
    ctime_sec: i64,
    ctime_nsec: i64,
};

extern fn zbox_stat(path: [*:0]const u8, out: *ZBoxStat, follow: c_int) c_int;
extern fn zbox_list_dir(path: [*:0]const u8, count: *usize) ?[*]?[*:0]u8;
extern fn zbox_free_list(list: ?[*]?[*:0]u8, count: usize) void;
extern fn zbox_touch(path: [*:0]const u8, create: c_int, set_times: c_int) c_int;
extern fn zbox_get_uid(name: [*:0]const u8) c_long;
extern fn zbox_get_gid(name: [*:0]const u8) c_long;
extern fn zbox_user_name(uid: c_uint, buf: [*]u8, bufsiz: usize) ?[*:0]u8;
extern fn zbox_copy_file(src: [*:0]const u8, dst: [*:0]const u8) c_int;
extern fn zbox_getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
extern fn zbox_version() [*:0]const u8;

// ---------------- raw libc ----------------
pub extern fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
pub extern fn close(fd: c_int) c_int;
pub extern fn read(fd: c_int, buf: [*]u8, count: usize) isize;
pub extern fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
pub extern fn unlink(path: [*:0]const u8) c_int;
pub extern fn rmdir(path: [*:0]const u8) c_int;
pub extern fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
pub extern fn mkdir(path: [*:0]const u8, mode: c_uint) c_int;
pub extern fn chmod(path: [*:0]const u8, mode: c_uint) c_int;
pub extern fn fchmod(fd: c_int, mode: c_uint) c_int;
pub extern fn chown(path: [*:0]const u8, owner: u32, group: u32) c_int;
pub extern fn lchown(path: [*:0]const u8, owner: u32, group: u32) c_int;
pub extern fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
pub extern fn link(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
pub extern fn readlink(path: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
pub extern fn getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
pub extern fn kill(pid: c_int, sig: c_int) c_int;
pub extern fn execvp(file: [*:0]const u8, argv: [*:null]?[*:0]const u8) c_int;
pub extern fn sync() void;

// errno access for Linux; used by applets that must distinguish error kinds.
pub extern fn __errno_location() *c_int;
pub const EXDEV: c_int = 18; // Linux: cross-device link / rename
pub extern fn getpid() c_int;
pub extern fn getuid() c_uint;
pub extern fn geteuid() c_uint;
pub extern fn getgid() c_uint;
pub extern fn getegid() c_uint;
pub extern fn getenv(name: [*:0]const u8) ?[*:0]u8;
pub extern fn getpagesize() c_int;
pub extern var environ: [*:null]?[*:0]u8;

// realpath(3): if resolved == NULL, libc mallocs. We pass a buffer.
pub extern fn realpath(noalias file_name: [*:0]const u8, noalias resolved_name: [*]u8) ?[*:0]u8;

// ---------------- open(2) flags (Linux) ----------------
pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_RDWR: c_int = 2;
pub const O_CREAT: c_int = 0o100;
pub const O_EXCL: c_int = 0o200;
pub const O_TRUNC: c_int = 0o1000;
pub const O_APPEND: c_int = 0o2000;
pub const O_NONBLOCK: c_int = 0o4000;
pub const O_DIRECTORY: c_int = 0o200000;
pub const O_NOFOLLOW: c_int = 0o400000;

pub const PATH_MAX: usize = 4096;

// ---------------- file type bits (S_IFMT) ----------------
pub const S_IFMT: u32 = 0o170000;
pub const S_IFSOCK: u32 = 0o140000;
pub const S_IFLNK: u32 = 0o120000;
pub const S_IFREG: u32 = 0o100000;
pub const S_IFBLK: u32 = 0o060000;
pub const S_IFDIR: u32 = 0o040000;
pub const S_IFCHR: u32 = 0o020000;
pub const S_IFIFO: u32 = 0o010000;

pub fn modeType(mode: u32) u32 {
    return mode & S_IFMT;
}
pub fn isDir(mode: u32) bool {
    return modeType(mode) == S_IFDIR;
}
pub fn isReg(mode: u32) bool {
    return modeType(mode) == S_IFREG;
}
pub fn isLnk(mode: u32) bool {
    return modeType(mode) == S_IFLNK;
}

// ---------------- signals ----------------
pub const SIGHUP: c_int = 1;
pub const SIGINT: c_int = 2;
pub const SIGQUIT: c_int = 3;
pub const SIGILL: c_int = 4;
pub const SIGABRT: c_int = 6;
pub const SIGFPE: c_int = 8;
pub const SIGKILL: c_int = 9;
pub const SIGSEGV: c_int = 11;
pub const SIGPIPE: c_int = 13;
pub const SIGALRM: c_int = 14;
pub const SIGTERM: c_int = 15;
pub const SIGUSR1: c_int = 10;
pub const SIGUSR2: c_int = 12;
pub const SIGCHLD: c_int = 17;
pub const SIGCONT: c_int = 18;
pub const SIGSTOP: c_int = 19;
pub const SIGTSTP: c_int = 20;

// ---------------- wrappers ----------------
pub fn version() []const u8 {
    return std.mem.span(zbox_version());
}

pub fn statPath(alloc: std.mem.Allocator, path: []const u8, follow: bool) ?ZBoxStat {
    const zpath = alloc.dupeSentinel(u8, path, 0) catch return null;
    defer alloc.free(zpath);
    var st: ZBoxStat = undefined;
    if (zbox_stat(zpath.ptr, &st, if (follow) 1 else 0) != 0) return null;
    return st;
}

pub const DirEntry = []const u8;

pub fn listDir(alloc: std.mem.Allocator, path: []const u8) ?[][]const u8 {
    const zpath = alloc.dupeSentinel(u8, path, 0) catch return null;
    defer alloc.free(zpath);
    var count: usize = 0;
    const raw = zbox_list_dir(zpath.ptr, &count) orelse return null;
    defer zbox_free_list(raw, count);
    var out = alloc.alloc([]const u8, count) catch return null;
    var n: usize = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const name_z = raw[i] orelse continue;
        const name = std.mem.span(name_z);
        const copy = alloc.dupe(u8, name) catch continue;
        out[n] = copy;
        n += 1;
    }
    return out[0..n];
}

pub fn freeNames(alloc: std.mem.Allocator, names: [][]const u8) void {
    for (names) |n| alloc.free(n);
    alloc.free(names);
}

pub fn touchPath(alloc: std.mem.Allocator, path: []const u8, create: bool, set_times: bool) bool {
    const zpath = alloc.dupeSentinel(u8, path, 0) catch return false;
    defer alloc.free(zpath);
    return zbox_touch(zpath.ptr, if (create) 1 else 0, if (set_times) 1 else 0) == 0;
}

pub fn copyFile(alloc: std.mem.Allocator, src: []const u8, dst: []const u8) bool {
    const zsrc = alloc.dupeSentinel(u8, src, 0) catch return false;
    defer alloc.free(zsrc);
    const zdst = alloc.dupeSentinel(u8, dst, 0) catch return false;
    defer alloc.free(zdst);
    return zbox_copy_file(zsrc.ptr, zdst.ptr) == 0;
}

pub fn getUid(alloc: std.mem.Allocator, name: []const u8) ?u32 {
    const zname = alloc.dupeSentinel(u8, name, 0) catch return null;
    defer alloc.free(zname);
    const v = zbox_get_uid(zname.ptr);
    if (v < 0 or v > 4_294_967_294) return null; // Linux uid_t max; (uid_t)-1 is reserved
    return @intCast(v);
}

pub fn getGid(alloc: std.mem.Allocator, name: []const u8) ?u32 {
    const zname = alloc.dupeSentinel(u8, name, 0) catch return null;
    defer alloc.free(zname);
    const v = zbox_get_gid(zname.ptr);
    if (v < 0 or v > 4_294_967_294) return null; // Linux gid_t max; (gid_t)-1 is reserved
    return @intCast(v);
}

pub fn userName(alloc: std.mem.Allocator, uid: u32) ?[]const u8 {
    var buf: [256]u8 = undefined;
    const p = zbox_user_name(uid, &buf, buf.len) orelse return null;
    const s = std.mem.span(p);
    return alloc.dupe(u8, s) catch null;
}

// additional syscalls for extended applets
pub extern fn mkstemp(template: [*:0]u8) c_int;
pub extern fn mkdtemp(template: [*:0]u8) ?[*:0]u8;
pub extern fn mkfifo(path: [*:0]const u8, mode: c_uint) c_int;
pub extern fn isatty(fd: c_int) c_int;
pub extern fn ttyname(fd: c_int) ?[*:0]u8;
pub extern fn fork() c_int;
pub extern fn waitpid(pid: c_int, status: ?*c_int, options: c_int) c_int;
pub extern fn _exit(code: c_int) noreturn;

pub fn exitChild(code: c_int) noreturn {
    _exit(code);
}
pub extern fn sysconf(name: c_int) c_long;

// C shims
extern fn zbox_statvfs(path: [*:0]const u8, out: *ZBoxStatvfs) c_int;
extern fn zbox_nproc() c_long;

pub const ZBoxStatvfs = extern struct {
    f_bsize: c_ulong,
    f_frsize: c_ulong,
    f_blocks: c_ulong,
    f_bfree: c_ulong,
    f_bavail: c_ulong,
    f_files: c_ulong,
    f_ffree: c_ulong,
    f_namemax: c_ulong,
};

pub fn statvfs(alloc: std.mem.Allocator, path: []const u8) ?ZBoxStatvfs {
    const zpath = alloc.dupeSentinel(u8, path, 0) catch return null;
    defer alloc.free(zpath);
    var out: ZBoxStatvfs = undefined;
    if (zbox_statvfs(zpath.ptr, &out) != 0) return null;
    return out;
}

pub fn nproc() usize {
    const n = zbox_nproc();
    return if (n < 1) 1 else @intCast(n);
}

pub fn z(alloc: std.mem.Allocator, s: []const u8) ?[:0]u8 {
    return alloc.dupeSentinel(u8, s, 0) catch return null;
}

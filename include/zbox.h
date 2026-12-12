/*
 * zbox.h - C API for the ZBox hybrid C/Zig toolset.
 *
 * Zig applets call into this small C layer for OS interactions whose
 * libc types are awkward to mirror in Zig (struct stat, DIR, passwd, ...).
 * A set of tiny pure-C applets is also exposed here (see applets_c.c).
 */
#ifndef ZBOX_H
#define ZBOX_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZBOX_VERSION "0.1.2"

/* Flat, layout-stable view of struct stat. All times are Unix seconds/nsec. */
typedef struct {
    unsigned long long dev;
    unsigned long long ino;
    unsigned long long nlink;
    unsigned int       mode;      /* full mode incl. file-type bits (st_mode) */
    unsigned int       uid;
    unsigned int       gid;
    unsigned long long rdev;
    long long          size;
    long long          blocks;    /* 512-byte blocks */
    long long          blksize;
    long long          atime_sec;
    long long          atime_nsec;
    long long          mtime_sec;
    long long          mtime_nsec;
    long long          ctime_sec;
    long long          ctime_nsec;
} ZBoxStat;

/* stat/lstat into `out`. `follow` != 0 -> follow symlinks (stat), else lstat.
 * Returns 0 on success, -1 on error. */
int zbox_stat(const char *path, ZBoxStat *out, int follow);

/* List directory `path`. Returns malloc'd array of `*count` malloc'd strings
 * (names only, no "." / ".."). Free with zbox_free_list. NULL on error. */
char **zbox_list_dir(const char *path, size_t *count);
void zbox_free_list(char **list, size_t count);

/* Create `path` if missing (mode 0666); if `set_times`, set mtime/atime to now.
 * Returns 0 on success, -1 on error. */
int zbox_touch(const char *path, int create, int set_times);

/* Resolve a user/group name (or numeric string) to id.
 * Returns id >= 0 on success, -1 if not found. */
long zbox_get_uid(const char *name);
long zbox_get_gid(const char *name);

/* User name for uid, written into `buf` (NUL-terminated). Returns buf or NULL. */
char *zbox_user_name(unsigned int uid, char *buf, size_t bufsiz);

/* Copy file `src` -> `dst` (truncating/creating dst, preserving mode).
 * Returns 0 on success, -1 on error. `dst_mode` used if dst created. */
int zbox_copy_file(const char *src, const char *dst);

/* Fill `buf` with current working directory. Returns buf or NULL. */
char *zbox_getcwd(char *buf, size_t size);

/* Flat view of struct statvfs. */
typedef struct {
    unsigned long f_bsize;
    unsigned long f_frsize;
    unsigned long f_blocks;
    unsigned long f_bfree;
    unsigned long f_bavail;
    unsigned long f_files;
    unsigned long f_ffree;
    unsigned long f_namemax;
} ZBoxStatvfs;

/* statvfs(2). Returns 0 on success, -1 on error. */
int zbox_statvfs(const char *path, ZBoxStatvfs *out);

/* Number of online CPUs (>=1). */
long zbox_nproc(void);

const char *zbox_version(void);

/* ---------------- pure-C applets (applets_c.c) ---------------- */
typedef int (*ZBoxAppletFn)(int argc, char **argv);

int zbox_applet_true(int argc, char **argv);
int zbox_applet_false(int argc, char **argv);
int zbox_applet_yes(int argc, char **argv);
int zbox_applet_sleep(int argc, char **argv);
int zbox_applet_basename(int argc, char **argv);
int zbox_applet_dirname(int argc, char **argv);
int zbox_applet_uname(int argc, char **argv);
int zbox_applet_hostname(int argc, char **argv);
int zbox_applet_whoami(int argc, char **argv);
int zbox_applet_date(int argc, char **argv);
int zbox_applet_printenv(int argc, char **argv);

#ifdef __cplusplus
}
#endif

#endif /* ZBOX_H */

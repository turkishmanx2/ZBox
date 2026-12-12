/* zbox_c.c - C shims bridging libc to Zig (see include/zbox.h). */
#define _GNU_SOURCE
#include "zbox.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#include <stdio.h>

#ifndef PATH_MAX
#define PATH_MAX 4096
#endif

const char *zbox_version(void) { return ZBOX_VERSION; }

static void fill_stat(const struct stat *st, ZBoxStat *out) {
    memset(out, 0, sizeof(*out));
    out->dev        = (unsigned long long)st->st_dev;
    out->ino        = (unsigned long long)st->st_ino;
    out->nlink      = (unsigned long long)st->st_nlink;
    out->mode       = (unsigned int)st->st_mode;
    out->uid        = (unsigned int)st->st_uid;
    out->gid        = (unsigned int)st->st_gid;
    out->rdev       = (unsigned long long)st->st_rdev;
    out->size       = (long long)st->st_size;
    out->blocks     = (long long)st->st_blocks;
    out->blksize    = (long long)st->st_blksize;
    out->atime_sec  = (long long)st->st_atim.tv_sec;
    out->atime_nsec = (long long)st->st_atim.tv_nsec;
    out->mtime_sec  = (long long)st->st_mtim.tv_sec;
    out->mtime_nsec = (long long)st->st_mtim.tv_nsec;
    out->ctime_sec  = (long long)st->st_ctim.tv_sec;
    out->ctime_nsec = (long long)st->st_ctim.tv_nsec;
}

int zbox_stat(const char *path, ZBoxStat *out, int follow) {
    struct stat st;
    int rc = follow ? stat(path, &st) : lstat(path, &st);
    if (rc != 0) return -1;
    fill_stat(&st, out);
    return 0;
}

char **zbox_list_dir(const char *path, size_t *count) {
    *count = 0;
    DIR *d = opendir(path);
    if (!d) return NULL;

    size_t cap = 16, n = 0;
    char **names = (char **)malloc(cap * sizeof(char *));
    if (!names) { closedir(d); return NULL; }

    struct dirent *de;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        if (n == cap) {
            cap *= 2;
            char **tmp = (char **)realloc(names, cap * sizeof(char *));
            if (!tmp) { /* bail with what we have */ break; }
            names = tmp;
        }
        names[n] = strdup(de->d_name);
        if (names[n]) n++;
    }
    closedir(d);
    *count = n;
    return names;
}

void zbox_free_list(char **list, size_t count) {
    if (!list) return;
    for (size_t i = 0; i < count; i++) free(list[i]);
    free(list);
}

int zbox_touch(const char *path, int create, int set_times) {
    if (create) {
        /* O_CREAT only; ignore errors here (e.g. EISDIR) since time-setting
         * below can still succeed on existing files/directories. */
        int fd = open(path, O_WRONLY | O_CREAT, 0666);
        if (fd >= 0) close(fd);
    }
    if (set_times) {
        /* NULL times -> set both atime and mtime to current time. */
        if (utimensat(AT_FDCWD, path, NULL, 0) != 0) return -1;
    }
    return 0;
}

/* ---- minimal NSS-free /etc/passwd + /etc/group parsing ----
 * Statically linked binaries cannot rely on runtime NSS modules, so we parse
 * the standard files directly. `field` is 0-based; we match `key` against
 * `match_field` (or numeric `match_num_field` when >= 0). */

static int parse_long_field(const char *s, long *out) {
    if (!s || !*s) return 0;
    char *end = NULL;
    long v = strtol(s, &end, 10);
    if (end == s) return 0;
    *out = v;
    return 1;
}

/* Scan `file` for a line where field `match_field` == `key` (string) OR
 * field `match_num_field` == `num`. Copy field `want_field` into `out`.
 * Returns 1 on success. */
static int scan_colon_file(const char *file, const char *key,
                           int match_field, int match_num_field, long num,
                           int want_field, char *out, size_t outsiz) {
    FILE *fp = fopen(file, "r");
    if (!fp) return 0;
    int found = 0;
    char line[4096];
    while (fgets(line, sizeof(line), fp)) {
        /* strip newline */
        size_t L = strlen(line);
        while (L > 0 && (line[L-1] == '\n' || line[L-1] == '\r')) line[--L] = '\0';
        if (L == 0 || line[0] == '#') continue;

        /* tokenize by ':' preserving empty fields */
        char *fields[16];
        int nf = 0;
        char *start = line;
        for (char *p = line;; p++) {
            if (*p == ':' || *p == '\0') {
                int last = (*p == '\0');
                *p = '\0';
                if (nf < 16) fields[nf++] = start;
                if (last) break;
                start = p + 1;
            }
        }

        int match = 0;
        if (key && match_field >= 0 && match_field < nf &&
            strcmp(fields[match_field], key) == 0)
            match = 1;
        if (match_num_field >= 0 && match_num_field < nf) {
            long v;
            if (parse_long_field(fields[match_num_field], &v) && v == num)
                match = 1;
        }
        if (!match) continue;
        if (want_field < 0 || want_field >= nf) continue;

        if (out && outsiz) snprintf(out, outsiz, "%s", fields[want_field]);
        found = 1;
        break;
    }
    fclose(fp);
    return found;
}

long zbox_get_uid(const char *name) {
    if (!name || !*name) return -1;
    /* numeric? */
    char *end = NULL;
    long v = strtol(name, &end, 10);
    if (end && *end == '\0' && end != name) return v;
    /* /etc/passwd: name:passwd:uid:gid:... ; match field0, want field2 */
    char buf[64];
    if (scan_colon_file("/etc/passwd", name, 0, -1, 0, 2, buf, sizeof(buf))) {
        long uid;
        if (parse_long_field(buf, &uid)) return uid;
    }
    return -1;
}

long zbox_get_gid(const char *name) {
    if (!name || !*name) return -1;
    char *end = NULL;
    long v = strtol(name, &end, 10);
    if (end && *end == '\0' && end != name) return v;
    /* /etc/group: name:passwd:gid:members ; match field0, want field2 */
    char buf[64];
    if (scan_colon_file("/etc/group", name, 0, -1, 0, 2, buf, sizeof(buf))) {
        long gid;
        if (parse_long_field(buf, &gid)) return gid;
    }
    return -1;
}

char *zbox_user_name(unsigned int uid, char *buf, size_t bufsiz) {
    /* /etc/passwd numeric uid match field2, want field0 */
    if (scan_colon_file("/etc/passwd", NULL, -1, 2, (long)uid, 0, buf, bufsiz))
        return buf;
    return NULL;
}

static int copy_fd_contents(int in_fd, int out_fd) {
    char buf[65536];
    for (;;) {
        ssize_t n = read(in_fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return 0;
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(out_fd, buf + off, (size_t)(n - off));
            if (w < 0) {
                if (errno == EINTR) continue;
                return -1;
            }
            if (w == 0) return -1;
            off += w;
        }
    }
}

int zbox_copy_file(const char *src, const char *dst) {
    /* Non-blocking open is harmless for regular files and avoids blocking on
       FIFOs; only regular-file inputs are accepted. */
    int in = open(src, O_RDONLY | O_NONBLOCK);
    if (in < 0) return -1;

    struct stat st;
    mode_t mode = 0666;
    int have_src_stat = fstat(in, &st) == 0;
    if (have_src_stat) mode = st.st_mode & 0777;
    if (!have_src_stat || !S_ISREG(st.st_mode)) {
        close(in);
        return -1;
    }

    /* Never truncate an alias of the input (same inode / symlink / hardlink). */
    struct stat dst_st;
    if (have_src_stat && stat(dst, &dst_st) == 0 &&
        st.st_dev == dst_st.st_dev && st.st_ino == dst_st.st_ino) {
        close(in);
        return -1;
    }

    int out = -1;
    int tmp = -1;
    int rc = -1;
    int tmp_created = 0;
    char tmp_path[] = "/tmp/zbox-copy-XXXXXX";

    /* First drain the source into a temporary file. A source read error must
       not truncate an existing destination. */
    tmp = mkstemp(tmp_path);
    if (tmp < 0) goto done;
    tmp_created = 1;
    if (copy_fd_contents(in, tmp) != 0) goto done;
    close(in);
    in = -1;
    if (lseek(tmp, 0, SEEK_SET) < 0) goto done;

    out = open(dst, O_WRONLY | O_CREAT | O_TRUNC, mode);
    if (out < 0) goto done;
    if (copy_fd_contents(tmp, out) != 0) goto done;

    /* Apply safe permissions; never propagate setuid/setgid/sticky bits. */
    if (fchmod(out, mode) != 0) goto done;
    if (close(out) != 0) { out = -1; goto done; }
    out = -1;
    rc = 0;

done:
    if (in >= 0) close(in);
    if (tmp >= 0) close(tmp);
    if (out >= 0) close(out);
    if (tmp_created) unlink(tmp_path);
    return rc;
}

char *zbox_getcwd(char *buf, size_t size) {
    return getcwd(buf, size);
}

int zbox_statvfs(const char *path, ZBoxStatvfs *out) {
    struct statvfs v;
    if (statvfs(path, &v) != 0) return -1;
    out->f_bsize  = (unsigned long)v.f_bsize;
    out->f_frsize = (unsigned long)v.f_frsize;
    out->f_blocks = (unsigned long)v.f_blocks;
    out->f_bfree  = (unsigned long)v.f_bfree;
    out->f_bavail = (unsigned long)v.f_bavail;
    out->f_files  = (unsigned long)v.f_files;
    out->f_ffree  = (unsigned long)v.f_ffree;
    out->f_namemax= (unsigned long)v.f_namemax;
    return 0;
}

long zbox_nproc(void) {
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    if (n < 1) n = 1;
    return n;
}

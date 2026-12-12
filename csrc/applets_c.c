/* applets_c.c - tiny applets implemented in pure C. */
#define _GNU_SOURCE
#include "zbox.h"

#include <errno.h>
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

/* ---------- true / false ---------- */
int zbox_applet_true(int argc, char **argv) { (void)argc; (void)argv; return 0; }
int zbox_applet_false(int argc, char **argv) { (void)argc; (void)argv; return 1; }

/* ---------- yes ---------- */
int zbox_applet_yes(int argc, char **argv) {
    const char *s = (argc > 1) ? argv[1] : "y";
    size_t len = strlen(s);
    /* build a repeating chunk; tolerate EPIPE-style breaks by exiting 0 */
    for (;;) {
        if (fwrite(s, 1, len, stdout) != len) return 0;
        if (fputc('\n', stdout) == EOF) return 0;
        if (fflush(stdout) != 0) return 0;
    }
}

/* ---------- sleep ---------- */
static int parse_duration(const char *s, struct timespec *ts) {
    /* accepts N or N.N (seconds); rejects invalid, negative, and NaN/Inf. */
    char *end = NULL;
    errno = 0;
    double secs = strtod(s, &end);
    if (end == s || !end || *end != '\0' || errno == ERANGE ||
        !isfinite(secs) || secs < 0 || secs >= (double)LLONG_MAX) return -1;
    ts->tv_sec = (time_t)secs;
    long nsec = (long)((secs - (double)ts->tv_sec) * 1e9);
    if (nsec < 0) nsec = 0;
    if (nsec > 999999999L) nsec = 999999999L;
    ts->tv_nsec = nsec;
    return 0;
}

int zbox_applet_sleep(int argc, char **argv) {
    struct timespec total = {0, 0};
    if (argc < 2) { fprintf(stderr, "usage: sleep SECONDS...\n"); return 1; }
    for (int i = 1; i < argc; i++) {
        struct timespec t;
        if (parse_duration(argv[i], &t) != 0) {
            fprintf(stderr, "sleep: invalid duration '%s'\n", argv[i]);
            return 1;
        }
        /* Normalize per addition; reject time_t overflow. */
        long carry = (total.tv_nsec + t.tv_nsec) / 1000000000L;
        long new_nsec = (total.tv_nsec + t.tv_nsec) % 1000000000L;
        if (t.tv_sec > LLONG_MAX - total.tv_sec - carry) {
            fprintf(stderr, "sleep: total duration is too large\n");
            return 1;
        }
        total.tv_sec += t.tv_sec + carry;
        total.tv_nsec = new_nsec;
    }
    while (nanosleep(&total, &total) != 0) {
        if (errno == EINTR) continue;
        perror("sleep");
        return 1;
    }
    return 0;
}

/* ---------- basename ---------- */
int zbox_applet_basename(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: basename PATH [SUFFIX]\n"); return 1; }
    const char *path = argv[1];
    size_t len = strlen(path);
    /* strip trailing slashes */
    while (len > 1 && path[len - 1] == '/') len--;
    /* find last slash within len */
    const char *base = path;
    for (size_t i = 0; i < len; i++)
        if (path[i] == '/') base = path + i + 1;
    size_t blen = len - (size_t)(base - path);
    /* optional suffix removal */
    if (argc >= 3) {
        size_t slen = strlen(argv[2]);
        if (slen > 0 && slen < blen &&
            strncmp(base + blen - slen, argv[2], slen) == 0)
            blen -= slen;
    }
    if (blen == 0 && len == 1 && path[0] == '/') { puts("/"); return 0; }
    printf("%.*s\n", (int)blen, base);
    return 0;
}

/* ---------- dirname ---------- */
int zbox_applet_dirname(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: dirname PATH\n"); return 1; }
    const char *path = argv[1];
    size_t len = strlen(path);
    /* strip trailing slashes */
    while (len > 1 && path[len - 1] == '/') len--;
    /* find last slash */
    long last = -1;
    for (size_t i = 0; i < len; i++)
        if (path[i] == '/') last = (long)i;
    if (last < 0) { puts("."); return 0; }
    /* strip slashes before the last component's slash */
    size_t dlen = (size_t)last;
    while (dlen > 1 && path[dlen - 1] == '/') dlen--;
    if (dlen == 0) { puts("/"); return 0; }
    printf("%.*s\n", (int)dlen, path);
    return 0;
}

/* ---------- uname ---------- */
int zbox_applet_uname(int argc, char **argv) {
    struct utsname u;
    if (uname(&u) != 0) { perror("uname"); return 1; }

    int show_all = 0, show_sys = 0, show_node = 0, show_rel = 0,
        show_ver = 0, show_mach = 0, show_os = 0, any = 0;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (a[0] != '-') continue;
        for (const char *p = a + 1; *p; p++) {
            switch (*p) {
                case 'a': show_all = 1; break;
                case 's': show_sys = 1; any = 1; break;
                case 'n': show_node = 1; any = 1; break;
                case 'r': show_rel = 1; any = 1; break;
                case 'v': show_ver = 1; any = 1; break;
                case 'm': show_mach = 1; any = 1; break;
                case 'p': case 'i': case 'o': show_os = 1; any = 1; break;
                default: break;
            }
        }
    }
    if (show_all) { show_sys = show_node = show_rel = show_ver = show_mach = show_os = 1; any = 1; }
    if (!any) show_sys = 1;

    int first = 1;
    #define EMIT(cond, str) do { if (cond) { if (!first) putchar(' '); fputs(str, stdout); first = 0; } } while (0)
    EMIT(show_sys, u.sysname);
    EMIT(show_node, u.nodename);
    EMIT(show_rel, u.release);
    EMIT(show_ver, u.version);
    EMIT(show_mach, u.machine);
    EMIT(show_os, "GNU/Linux");
    #undef EMIT
    putchar('\n');
    return 0;
}

/* ---------- hostname ---------- */
int zbox_applet_hostname(int argc, char **argv) {
    (void)argc; (void)argv;
    char buf[256];
    if (gethostname(buf, sizeof(buf)) != 0) { perror("hostname"); return 1; }
    buf[sizeof(buf) - 1] = '\0';
    puts(buf);
    return 0;
}

/* ---------- whoami ---------- */
int zbox_applet_whoami(int argc, char **argv) {
    (void)argc; (void)argv;
    uid_t uid = geteuid();
    char buf[256];
    /* NSS-free: zbox_user_name parses /etc/passwd */
    if (zbox_user_name((unsigned)uid, buf, sizeof(buf))) puts(buf);
    else printf("%u\n", (unsigned)uid);
    return 0;
}

/* ---------- date ---------- */
int zbox_applet_date(int argc, char **argv) {
    int utc = 0;
    const char *fmt = NULL;
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "-u") == 0 || strcmp(a, "--utc") == 0) utc = 1;
        else if (a[0] == '+') fmt = a + 1;
    }
    if (!fmt) fmt = "%a %b %e %H:%M:%S %Z %Y";

    time_t now = time(NULL);
    struct tm tmv;
    if (utc) gmtime_r(&now, &tmv); else localtime_r(&now, &tmv);

    char out[4096];
    size_t n = strftime(out, sizeof(out), fmt, &tmv);
    if (n == 0) { puts(""); return 1; }
    out[n] = '\0';
    puts(out);
    return 0;
}

/* ---------- printenv ---------- */
int zbox_applet_printenv(int argc, char **argv) {
    int first = 1;
    if (argc < 2) {
        for (char **e = environ; e && *e; e++) puts(*e);
        return 0;
    }
    if (argc >= 2 && strcmp(argv[1], "--") == 0) first = 2;
    if (first >= argc) {
        for (char **e = environ; e && *e; e++) puts(*e);
        return 0;
    }

    int rc = 0;
    for (int i = first; i < argc; i++) {
        size_t klen = strlen(argv[i]);
        int found = 0;
        for (char **e = environ; e && *e; e++) {
            if (strncmp(*e, argv[i], klen) == 0 && (*e)[klen] == '=') {
                puts(*e + klen + 1);
                found = 1;
                break;
            }
        }
        if (!found) rc = 1;
    }
    return rc;
}

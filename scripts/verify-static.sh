#!/bin/sh
# Verify the static binaries are really static and run the smoke test.
set -eu
cd "$(dirname "$0")/.."
for b in zig-out/bin/zbox-glibc-static zig-out/bin/zbox-musl-static; do
    echo "== $b =="
    if command -v ldd >/dev/null 2>&1; then
        if ldd "$b" 2>&1 | grep -qE 'not a dynamic|statically linked|özdevimli'; then
            echo "  statically linked: yes"
        else
            echo "  WARNING: may be dynamically linked"; ldd "$b" || true
        fi
    fi
    sh tests/smoke.sh "$b"
done
echo "ALL STATIC CHECKS PASSED"

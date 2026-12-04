#!/bin/sh
# Build fully static ZBox binaries for BOTH glibc and musl.
# Output: zig-out/bin/zbox-glibc-static and zig-out/bin/zbox-musl-static
set -eu
ZIG="${ZIG:-/usr/local/zig/zig}"
if ! command -v "$ZIG" >/dev/null 2>&1; then
    if command -v zig >/dev/null 2>&1; then ZIG=zig; fi
fi
"$ZIG" build static "$@"
echo "---"
ls -l zig-out/bin/zbox-*-static 2>/dev/null || true
echo "---"
file zig-out/bin/zbox-*-static 2>/dev/null || true

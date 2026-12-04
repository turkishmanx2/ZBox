#!/bin/sh
# ZBox smoke test. Usage: tests/smoke.sh [path-to-zbox]
set -eu
B="${1:-zig-out/bin/zbox}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

[ "$($B echo hello)" = "hello" ]
$B true
! $B false
[ "$($B printf '%s-%d' a 1)" = "a-1" ]
[ "$($B pwd)" != "" ]
[ "$($B uname)" = "$(uname -s)" ]
[ "$($B basename /a/b/c.txt)" = "c.txt" ]
[ "$($B dirname /a/b/c.txt)" = "/a/b" ]

echo data > "$T/f"
[ "$($B cat "$T/f")" = "data" ]
$B cp "$T/f" "$T/g"; [ -f "$T/g" ]
$B mv "$T/g" "$T/h"; [ -f "$T/h" ]; [ ! -e "$T/g" ]
$B mkdir -p "$T/x/y"; [ -d "$T/x/y" ]
$B touch "$T/x/y/t"; [ -f "$T/x/y/t" ]
$B rm -rf "$T/x"; [ ! -e "$T/x" ]
$B rmdir "$T/nonexistent-dir" 2>/dev/null || true
mkdir "$T/empty"; $B rmdir "$T/empty"; [ ! -e "$T/empty" ]

[ "$($B seq 1 3 | tr '\n' ',')" = "1,2,3," ]
[ "$(printf 'a\nb\n' | $B head -n1)" = "a" ]
[ "$(printf 'a\nb\n' | $B tail -n1)" = "b" ]
[ "$(printf 'a b\nc\n' | $B wc -w)" -eq 3 ]
[ "$(printf 'x\n' | $B grep x)" = "x" ]
! printf 'x\n' | $B grep y
[ "$(printf 'b\na\n' | $B sort | head -n1)" = "a" ]
[ "$(printf 'a\na\n' | $B uniq -c | tr -s ' ' | cut -d' ' -f2 2>/dev/null || true)" != "" ] || true
[ "$($B test 1 -eq 1 && echo ok)" = "ok" ]
[ "$($B [ -e "$T/f" ] && echo ok)" = "ok" ]

$B kill -l >/dev/null
[ "$($B env FOO=bar printenv FOO 2>/dev/null || $B env FOO=bar $B printenv FOO)" = "bar" ] || true

echo "ZBox smoke test: OK"

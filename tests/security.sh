#!/bin/sh
# Regression tests for data-loss, symlink, parsing, and applet fixes.
set -eu
B="${1:-zig-out/bin/zbox}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# ---------- cp: never truncate source aliases; recursive symlinks stay links ----------
printf important >"$T/f"
if $B cp -f "$T/f" "$T/f" 2>/dev/null; then fail "cp -f accepted identical source/destination"; fi
[ "$(cat "$T/f")" = important ] || fail "cp -f truncated source"
ln "$T/f" "$T/hard"
if $B cp -f "$T/f" "$T/hard" 2>/dev/null; then fail "cp -f accepted hardlink alias"; fi
[ "$(cat "$T/f")" = important ] || fail "cp -f removed hardlinked data"

mkdir "$T/inside"
printf secret >"$T/outside"
ln -s "$T/outside" "$T/inside/link"
ln -s "$T/inside" "$T/inside/loop"
$B cp -r "$T/inside" "$T/copy"
[ -L "$T/copy/link" ] || fail "cp -r dereferenced a symlink"
[ -L "$T/copy/loop" ] || fail "cp -r followed a symlinked directory"
[ ! -e "$T/copy/secret" ] || fail "cp -r copied symlink target contents"
[ "$(cat "$T/outside")" = secret ] || fail "cp -r modified outside data"
if $B cp -r "$T/inside" "$T/inside/nested" 2>/dev/null; then
    fail "cp -r accepted destination inside source"
fi

# ---------- mv: rename errors must not recursively merge or delete ----------
mkdir -p "$T/mvsrc/sub" "$T/mvdest/mvsrc/sub"
printf new >"$T/mvsrc/f"
printf newsub >"$T/mvsrc/sub/x"
printf old >"$T/mvdest/mvsrc/f"
printf keep >"$T/mvdest/mvsrc/keep"
printf oldsub >"$T/mvdest/mvsrc/sub/x"
if $B mv "$T/mvsrc" "$T/mvdest" 2>/dev/null; then fail "mv merged into non-empty destination"; fi
[ -f "$T/mvsrc/f" ] || fail "mv removed source after failed rename"
[ "$(cat "$T/mvdest/mvsrc/f")" = old ] || fail "mv overwrote existing destination"
[ "$(cat "$T/mvdest/mvsrc/sub/x")" = oldsub ] || fail "mv overwrote nested destination"
[ "$(cat "$T/mvdest/mvsrc/keep")" = keep ] || fail "mv removed unrelated destination"

# ---------- recursive operations: no dangerous removal or symlink escape ----------
mkdir "$T/rmroot"
printf x >"$T/rmroot/f"
if (cd "$T/rmroot" && $B rm -rf .) 2>/dev/null; then fail "rm -rf . accepted"; fi
[ -f "$T/rmroot/f" ] || fail "rm -rf . removed contents"
if (cd "$T/rmroot" && $B rm -rf ..) 2>/dev/null; then fail "rm -rf .. accepted"; fi
[ -f "$T/rmroot/f" ] || fail "rm -rf .. removed contents"

mkdir -p "$T/linkroot/in" "$T/linkroot/out"
printf x >"$T/linkroot/out/f"
chmod 644 "$T/linkroot/out/f"
ln -s ../out "$T/linkroot/in/link"
$B chmod -R 777 "$T/linkroot/in"
outmode="$(stat -c %a "$T/linkroot/out/f")"
[ "$outmode" = 644 ] || fail "recursive chmod followed symlink (mode=$outmode)"
chmod 644 "$T/linkroot/out/f"
$B chmod -R 777 "$T/linkroot/in/link/"
[ "$(stat -c %a "$T/linkroot/out/f")" = 644 ] || fail "recursive chmod followed trailing-slash symlink"
$B rm -rf "$T/linkroot/in/link/"
[ -f "$T/linkroot/out/f" ] || fail "rm -rf link/ removed symlink target"
[ ! -e "$T/linkroot/in/link" ] || fail "rm -rf link/ left symlink"

mkdir "$T/searchroot"
printf secret >"$T/searchroot-secret"
ln -s "$T/searchroot-secret" "$T/searchroot/link"
ln -s "$T" "$T/searchroot/dirloop"
set +e
timeout 5 $B grep -r secret "$T/searchroot" >/dev/null 2>&1
grep_rc=$?
set -e
[ "$grep_rc" -ne 0 ] || fail "grep -r followed symlinks"
[ "$grep_rc" -ne 124 ] || fail "grep -r symlink scan hung"
set +e
timeout 5 $B find "$T/searchroot/link/" >/dev/null 2>&1
find_rc=$?
timeout 5 $B ls -R "$T/searchroot/link/" >/dev/null 2>&1
ls_rc=$?
set -e
[ "$find_rc" -ne 124 ] || fail "find symlink scan hung"
[ "$ls_rc" -ne 124 ] || fail "ls -R symlink scan hung"

# ---------- printf/xargs/sleep/parser robustness ----------
[ "$($B printf '%u %x %X %o' -1 -1 -1 -1)" = \
  "18446744073709551615 ffffffffffffffff FFFFFFFFFFFFFFFF 1777777777777777777777" ] ||
    fail "printf unsigned conversion"
[ "$($B printf '<%s%s>' x y z)" = "<xy><z>" ] || fail "printf format reuse"
set +e
printf 'x\n' | timeout 3 $B xargs -n0 echo >/dev/null 2>&1
xargs_rc=$?
set -e
[ "$xargs_rc" -ne 0 ] || fail "xargs -n0 accepted"
[ "$xargs_rc" -ne 124 ] || fail "xargs -n0 hung"
if $B sleep nope 2>/dev/null; then fail "sleep accepted invalid duration"; fi
if $B sleep -1 2>/dev/null; then fail "sleep accepted negative duration"; fi
$B expr 1 + 1 >/dev/null

# invalid signals must never fall back to SIGTERM
if command -v sleep >/dev/null 2>&1; then
    sleep 5 &
    p=$!
    if $B kill -s ZBOX_NO_SUCH_SIGNAL "$p" 2>/dev/null; then
        kill "$p" 2>/dev/null || true
        wait "$p" 2>/dev/null || true
        fail "kill accepted invalid signal"
    fi
    kill -0 "$p" 2>/dev/null || fail "kill sent SIGTERM for invalid signal"
    kill "$p" 2>/dev/null || true
    wait "$p" 2>/dev/null || true
fi

# ---------- printenv + safe link/install operations ----------
[ "$(FOO=x BAR=y $B printenv FOO BAR)" = "x
y" ] || fail "printenv multiple variables"
if $B printenv ZBOX_MISSING >/dev/null 2>&1; then fail "printenv missing variable succeeded"; fi

printf same >"$T/ln-source"
if $B ln -sf "$T/ln-source" "$T/ln-source" 2>/dev/null; then fail "ln -sf source/source accepted"; fi
[ "$(cat "$T/ln-source")" = same ] || fail "ln -sf removed source"
if $B ln -f "$T/ln-source" "$T/ln-source" 2>/dev/null; then fail "ln -f source/source accepted"; fi
[ "$(cat "$T/ln-source")" = same ] || fail "ln -f removed source"

# ---------- new applets ----------
printf 'aXc' >"$T/c1"
printf 'aYc' >"$T/c2"
if $B cmp "$T/c1" "$T/c2" >/dev/null 2>&1; then fail "cmp reported differing files equal"; fi
$B cmp "$T/c1" "$T/c1" >/dev/null
[ "$($B cmp -l "$T/c1" "$T/c2" 2>/dev/null || true)" = "2 130 131" ] || fail "cmp -l output"

mkdir "$T/bin"
printf '#!/bin/sh\nexit 0\n' >"$T/bin/zbox-test-command"
chmod +x "$T/bin/zbox-test-command"
[ "$(PATH="$T/bin" $B which zbox-test-command)" = "$T/bin/zbox-test-command" ] || fail "which"
PATH="$T/bin" $B which -a zbox-test-command zbox-test-command >/dev/null

printf hello >"$T/sha512"
[ "$($B sha512sum "$T/sha512" | cut -d' ' -f1)" = \
  "9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca72323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043" ] ||
    fail "sha512sum"

echo "ZBox security/regression tests: OK"

#!/usr/bin/env bash
# The program as the README builds it, and that the rest still builds without
# SDL3.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
for tool in meson ninja cc; do
    command -v "$tool" >/dev/null || skip "$tool not found"
done

# Neither pkg-config nor cmake then finds any library.
mkdir "$tmp/none"
printf '[binaries]\ncmake = %s\n' "'false'" >"$tmp/no-cmake.ini"
if PKG_CONFIG_LIBDIR=$tmp/none meson setup -Dwerror=true --native-file "$tmp/no-cmake.ini" \
    "$tmp/without" "$root/native" >"$tmp/log" 2>&1 && meson compile -C "$tmp/without" >>"$tmp/log" 2>&1; then
    [[ -x $tmp/without/shortcuts2json ]] || fail "without SDL3: no shortcuts2json"
    [[ ! -e $tmp/without/gamesnack-pad ]] || fail "without SDL3: gamesnack-pad was built"
else
    fail "without SDL3: $(<"$tmp/log")"
fi

need_sdl
meson setup -Dwerror=true "$tmp/build" "$root/native" >"$tmp/log" 2>&1 &&
    meson compile -C "$tmp/build" >>"$tmp/log" 2>&1 || fail "build: $(<"$tmp/log")"
program=$tmp/build/gamesnack-pad
[[ -x $program ]] || {
    fail "no gamesnack-pad in the build directory"
    finish
}

"$program" >"$tmp/out" 2>"$tmp/err" </dev/null &
pid=$!
pids+=("$pid")
wait_line "$tmp/out" ready || fail "no 'ready' ($(<"$tmp/err"))"
kill -TERM "$pid"
status_of "$pid"
eq "status ($(<"$tmp/err"))" 0 "$status"
# All real devices are left out, so there is none to count.
eq "output" ready "$(<"$tmp/out")"

status=0
"$program" --help >/dev/null 2>&1 </dev/null || status=$?
eq "usage" 64 "$status"
status=0
"$program" >&- 2>/dev/null </dev/null || status=$?
eq "no stdout" 1 "$status"
finish

#!/usr/bin/env bash
# The shell with the real gamesnack-pad, built as the README says and found
# where it is built to, inside a nested niri. Every real device is hidden from
# SDL, so no pad is read and no input device is made. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="pgrep meson ninja cc pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists sdl3 || skip "SDL3 development files not found"
fi
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0xfffe/0xfffe
unset GAMESNACK_PAD
printf '{"output":"winit"}\n' >"$settings"

# A tree of its own, so that nothing is built into the repository.
tree=$work/tree
mkdir "$tree"
cp -r -- "$root/bin" "$root/shell" "$root/backend" "$root/native" "$tree/"
CCACHE_DISABLE=1 meson setup "$tree/build" "$tree/native" >"$work/build.log" 2>&1 &&
    CCACHE_DISABLE=1 meson compile -C "$tree/build" >>"$work/build.log" 2>&1 ||
    die "build: $(<"$work/build.log")"
[[ -x $tree/build/gamesnack-pad ]] || die "no gamesnack-pad in the build directory"
cli=$tree/bin/gamesnack

debug() {
    qs ipc --path "$tree/shell" call gamesnack-debug "$@"
}

pad_is() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

listening() {
    wait_for "the helper to be ready" pad_is '.running and .ready and .count == 0 and .failures == 0'
}

helper() {
    pgrep -f "^$tree/shell/../build/gamesnack-pad$"
}

no_helper() {
    ! helper >/dev/null
}

start
wait_for "the surface" surface_up
listening
[[ $(helper | wc -l) == 1 ]] || die "expected one helper"

start_probe
wait_for "the helper to stop" no_helper
pad_is '(.running or .gate) | not' || die "with a window: $(debug pad)"
stop_probe
listening

stop
wait_for "no helper after a stop" no_helper
start
wait_for "the surface" surface_up
listening
kill -KILL "$app"
wait "$app" || true
wait_for "no helper after a kill" no_helper
# It held the lock of "gamesnack run" no longer.
start
wait_for "the surface" surface_up
listening
log_clean
stop

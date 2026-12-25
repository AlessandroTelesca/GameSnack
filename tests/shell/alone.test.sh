#!/usr/bin/env bash
# Left alone for 60 seconds, inside a nested niri: all of GameSnack together
# uses under 1% of one CPU core and draws no frame. As it is in use: automatic
# mode on the empty desktop, the scanner on its timer, and gamesnack-pad looking
# after a connected pad (a virtual one of SDL, made inside the helper; without
# SDL3 there is no pad). Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="pgrep"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
unset GAMESNACK_NO_SCAN

rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 12
export SAMPLE=$work/games.json
jq -c . "$XDG_CACHE_HOME/gamesnack/library.json" >"$SAMPLE"
printf 'cat "$SAMPLE"\n' >"$GAMESNACK_ADAPTERS_DIR/sample.sh"
printf '{"output":"winit"%s}\n' "${GAMESNACK_TEST_SETTINGS:+,$GAMESNACK_TEST_SETTINGS}" >"$settings"

# gamesnack-pad with one virtual pad, and every real device hidden from SDL.
pad=""
if command -v gcc >/dev/null && command -v pkg-config >/dev/null && pkg-config --exists sdl3; then
    export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0xfffe/0xfffe
    # shellcheck disable=SC2046  # several words
    gcc -std=c11 -O2 -Wall -Wextra -Werror -o "$work/harness" "$root/tests/pad/harness.c" \
        "$root/native/padlogic.c" $(pkg-config --cflags --libs sdl3)
    export GAMESNACK_PAD=$work/pad
    printf '#!/bin/sh\nexec "%s" run plain\n' "$work/harness" >"$GAMESNACK_PAD"
    chmod +x "$GAMESNACK_PAD"
    pad=yes
fi

debug_is() {
    local reply
    reply=$(debug "$1" 2>/dev/null) && jq -e "$2" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# The CPU time in ms of GameSnack and every process below it, those which have
# ended included.
cpu() {
    local todo=("$app") pid ticks=0 used
    while ((${#todo[@]})); do
        pid=${todo[0]}
        todo=("${todo[@]:1}")
        used=$(awk '{ sub(/.*\) /, ""); print $12 + $13 + $14 + $15 }' "/proc/$pid/stat" 2>/dev/null) || used=0
        ticks=$((ticks + ${used:-0}))
        # shellcheck disable=SC2207  # numbers
        todo+=($(pgrep -P "$pid" || true))
    done
    echo $((ticks * 1000 / $(getconf CLK_TCK)))
}

size() {
    niri msg --json outputs | jq -c .winit.logical
}

# left_alone SECONDS DESCRIPTION: at most 1% of one core, and no frame. Once
# more if the nested window was given another size meanwhile, which is drawn.
left_alone() {
    local try drawn before used was
    for try in 1 2; do
        was=$(size)
        drawn=$(frames)
        before=$(cpu)
        sleep "$1"
        used=$(($(cpu) - before))
        drawn=$(($(frames) - drawn))
        printf '%s: %d ms of CPU and %d frames in %d s\n' "$2" "$used" "$drawn" "$1"
        ((used <= $1 * 10)) || die "$2: more than 1% of a core"
        ((drawn == 0)) && return
        [[ $(size) != "$was" ]] || break
    done
    die "$2: $drawn frames drawn"
}

WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "automatic mode" status_is '.nav'
wait_for "the art" debug_is report '.art == "hero" and .logo'
[[ -z $pad ]] || wait_for "the pad" debug_is pad '.ready and .count == 1'
(($(frames) > 0)) || die "no frames were counted at all"
# Qt draws once more some 4 s after the key surface was mapped.
sleep 6

left_alone 60 "alone on the empty desktop"
[[ -z $pad ]] || debug_is pad '.running and .ready and .failures == 0' || die "the pad helper: $(debug pad)"

# Under a window there is no helper either, and nothing at all to do.
start_probe
nav_ended "desktop left"
sleep 1
left_alone 5 "under a window"
stop_probe
log_clean
stop

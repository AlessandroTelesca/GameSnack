#!/usr/bin/env bash
# With 40 games and art as large as Steam's: once the animations are over,
# nothing is drawn and hardly any CPU is used. Also prints the memory. Exit code
# 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 40

report() {
    qs ipc --path "$root/shell" call gamesnack-debug report | grep -m1 '^{'
}

shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

select_game() {
    qs ipc --path "$root/shell" call gamesnack-debug select "$1" >/dev/null
}

memory() {
    awk -v what="$1" '/^(Rss|Pss|Private_Dirty):/ { printf "%s %s %d MiB, ", what, $1, $2 / 1024 } END { print "" }' \
        "/proc/$app/smaps_rollup"
}

# The CPU time of the process so far, in clock ticks.
ticks() {
    awk '{ sub(/.*\) /, ""); print $12 + $13 }' "/proc/$app/stat"
}

# The wire protocol goes to a file of its own: a frame is a wl_surface commit.
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "the art" shows '.count == 40 and .art == "hero" and .logo'
sleep 1
memory "at start:"

for i in {1..39}; do
    select_game "$i"
    sleep 0.15
done
wait_for "the last game" shows '.shown == "sample:39"'
sleep 2
memory "after all 40:"

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# idle DESCRIPTION
idle() {
    local frames_before messages ticks_before drawn used
    frames_before=$(frames)
    messages=$(wc -l <"$work/wire")
    ticks_before=$(ticks)
    sleep 10
    drawn=$(($(frames) - frames_before))
    messages=$(($(wc -l <"$work/wire") - messages))
    used=$(($(ticks) - ticks_before))
    printf '%s: %d frames, %d Wayland messages, %d ms of CPU in 10 s\n' \
        "$1" "$drawn" "$messages" $((used * 1000 / $(getconf CLK_TCK)))
    ((drawn == 0)) || die "$1: frames were drawn"
    ((used * 1000 / $(getconf CLK_TCK) <= 50)) || die "$1: CPU time was used"
}

(($(frames) > 0)) || die "no frames were counted at all"
idle "at rest"
nav_on
select_game 20
wait_for "the game" shows '.shown == "sample:20"'
sleep 1
idle "in navigation mode"
# Neither a cursor which blinks nor anything else.
press i
expect_ui "the panel" '.details'
sleep 1
idle "with the facts open"
press slash
enter "a"
expect_ui "the field" '.searching and .search == "a"'
sleep 2
idle "in the search field"
expect 0 "" nav off

stop

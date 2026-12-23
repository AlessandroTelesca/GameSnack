#!/usr/bin/env bash
# Hover, click and click-through, with a virtual pointer. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype gcc wayland-scanner pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
fi
enter_nested "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

pointer() {
    "$work/vpointer" "$width" "$height" "$@"
}

# card INDEX SELECTED: sets x, y, w, h of a card and the gap between cards. The
# arithmetic is that of shell/Shelf.qml.
card() {
    read -r x y w h gap < <(jq -nr --argjson W "$width" --argjson H "$height" --argjson i "$1" --argjson s "$2" '
        def r: . + 0.5 | floor;
        ([$W * 0.12, $H * 0.22] | min | r) as $cw
        | ($cw * 1.5 | r) as $ch
        | ($cw * 1.2 | r) as $gw
        | ($ch * 1.2 | r) as $gh
        | ($cw * 0.12 | r) as $gap
        | (($W - (5 * $cw + ($gw - $cw) + 4 * $gap)) / 2 | r) as $rx
        | (if $i == $s then $gw else $cw end) as $w
        | (if $i == $s then $gh else $ch end) as $h
        | [$rx + $i * ($cw + $gap) + (if $i > $s then $gw - $cw else 0 end),
           $H - ($H * 0.06 | r) - $h, $w, $h, $gap]
        | map(tostring) | join(" ")')
}

selected() {
    "$cli" status | jq .selected
}

# hover INDEX: onto its middle, which selects it.
hover() {
    card "$1" "$(selected)"
    pointer move $((x + w / 2)) $((y + h / 2))
    wait_for "hover to select card $1" status_is ".selected == $1"
    card "$1" "$1"
}

activations() {
    lines "$log" "gamesnack: activate "
}

# hits INDEX X Y: a click there activates that card.
hits() {
    local all seen floor
    all=$(activations)
    seen=$(lines "$log" "gamesnack: activate $1")
    floor=$(lines "$floor_log" "floor: click")
    pointer move "$2" "$3" click
    wait_for "a click at $2,$3 to activate card $1" more_than "$seen" "$log" "gamesnack: activate $1"
    (($(activations) == all + 1)) || die "click at $2,$3: activated more than once"
    (($(lines "$floor_log" "floor: click") == floor)) || die "click at $2,$3 also went through"
}

# passes X Y: a click there goes through to what is below, and only there.
passes() {
    local all seen before
    all=$(activations)
    before=$(selected)
    seen=$(lines "$floor_log" "floor: click $1 $2")
    pointer move "$1" "$2" click
    wait_for "a click at $1,$2 to go through" more_than "$seen" "$floor_log" "floor: click $1 $2"
    (($(activations) == all)) || die "click at $1,$2 reached GameSnack"
    status_is ".selected == $before" || die "pointer at $1,$2 changed the selection"
}

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up
start
wait_for "the surface" surface_up

# The mapping of the coordinates first: the nested output is flipped.
passes 100 200
passes $((width - 100)) $((height - 300))
pointer move 100 200 scroll 1
wait_for "scrolling to go through" grep -q "floor: wheel 100 200" "$floor_log"

start_probe
# A narrow column, so that the last card stays uncovered.
niri msg action set-column-width 20%

# Hover selects, and a click activates.
for i in 1 0 4; do
    hover "$i"
    hits "$i" $((x + w / 2)) $((y + h / 2))
done

# At rest, clicking a card leaves the keyboard where it was.
probe_focused || die "a click on a card took the focus from the window"
types a

# A window over the cards gets the click.
hover 4
niri msg action set-column-width 100%
niri msg --json windows | jq -e --argjson width "$width" '.[0].layout.window_size[0] > $width * 0.9' >/dev/null ||
    die "the probe does not cover the cards"
all=$(activations)
for i in 0 2 4; do
    card "$i" 4
    seen=$(lines "$probe_log" "probe: click")
    pointer move $((x + w / 2)) $((y + h / 2)) click
    wait_for "the window to get the click" more_than "$seen" "$probe_log" "probe: click"
done
(($(activations) == all)) || die "a click on the window reached a card"
status_is '.selected == 4' || die "hovering over the window selected a card"
stop_probe

# Every edge of a card, selected or not at the time the pointer arrives.
for i in 0 2 4; do
    hover "$i"
    hits "$i" $((x + 1)) $((y + 1))
    hits "$i" $((x + w - 2)) $((y + 1))
    hits "$i" $((x + 1)) $((y + h - 2))
    hits "$i" $((x + w - 2)) $((y + h - 2))
done

# Just outside every edge and in every gap, for three different selections: the
# input region follows the cards as they grow and move.
for sel in 0 4 2; do
    hover "$sel"
    for i in 0 1 2 3 4; do
        card "$i" "$sel"
        passes $((x + w / 2)) $((y - 2))
        passes $((x + w / 2)) $((y + h + 1))
        ((i == 4)) || passes $((x + w + gap / 2)) $((y + h / 2))
    done
    card 0 "$sel"
    passes $((x - 2)) $((y + h / 2))
    card 4 "$sel"
    passes $((x + w + 1)) $((y + h / 2))
done

# Where the grown card was, above a card of normal size, clicks go through, and
# the other way round once that card has grown.
hover 0
card 4 4
top=$((y + 2))
middle=$((x + w / 2))
card 4 0
passes "$middle" "$top"
hover 4
hits 4 "$middle" "$top"
card 0 4
passes $((x + w / 2)) "$top"

# Navigation mode ends with a click elsewhere, or with one on a window.
nav_on
passes 100 200
nav_ended "focus lost"
nav_on
hover 2
status_is '.nav' || die "hovering a card ended navigation mode"
all=$(activations)
# Held down, as by a hand: the keyboard is gone before the button is released.
pointer press
wait_for "the press to activate" more_than "$all" "$log" "gamesnack: activate "
nav_ended activated
pointer release
passes 100 200
(($(activations) == all + 1)) || die "activated more than once"
start_probe
niri msg action set-column-width 100%
nav_on
card 2 2
pointer move $((x + w / 2)) $((y + h / 2)) click
wait_for "the window to get the click" grep -q "probe: click" "$probe_log"
nav_ended "focus lost"
types b
no_windows "at the end"

stop_probe
stop
if grep -E '^ *(WARN|ERROR|CRITICAL|FATAL)' "$log"; then
    die "warnings or errors in the log"
fi

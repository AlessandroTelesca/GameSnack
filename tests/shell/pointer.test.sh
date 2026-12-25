#!/usr/bin/env bash
# Hover, click, scroll and click-through, with a virtual pointer. Exit code 77:
# skipped.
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

# GameSnack tells where its cards and its button are.
export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
# The shared setup puts a library there; this test starts without one.
rm -rf -- "$XDG_CACHE_HOME"

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

pointer() {
    "$work/vpointer" "$width" "$height" "$@"
}

report() {
    qs ipc --path "$root/shell" call gamesnack-debug report | grep -m1 '^{'
}

# shows JQ-FILTER
shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

# card INDEX: sets x, y, w, h of a card as it is now, and the gap between cards.
card() {
    read -r x y w h gap < <(report | jq -r --argjson i "$1" \
        '.gap as $gap | .cards[] | select(.index == $i) | "\(.hit.x) \(.hit.y) \(.hit.w) \(.hit.h) \($gap)"')
    [[ -n $x ]] || die "card $1 is not in the row: $(report)"
}

# play_button: sets x, y, w, h.
play_button() {
    read -r x y w h < <(report | jq -r '.play | "\(.x) \(.y) \(.w) \(.h)"')
}

selected() {
    "$cli" status | jq .selected
}

# hover INDEX: onto its middle, which selects it. The nested window also gets the
# real mouse while that rests on it, and a motion of that one takes the pointer
# off the card before it is selected: hence more than one try.
hover() {
    local try deadline
    for try in 1 2 3; do
        card "$1"
        # A pointer that comes back to the very same point counts as resting.
        pointer move $((x + w / 2 - 1)) $((y + h / 2)) move $((x + w / 2)) $((y + h / 2))
        deadline=$((SECONDS + 4))
        until status_is ".selected == $1"; do
            ((SECONDS < deadline)) || continue 2
            sleep 0.02
        done
        card "$1"
        return
    done
    die "timed out waiting for hover to select card $1 (tries: $try)"
}

activations() {
    lines "$log" "gamesnack: activate "
}

# hits INDEX X Y: a click there activates that game.
hits() {
    local all seen floor
    all=$(activations)
    seen=$(lines "$log" "gamesnack: activate $1")
    floor=$(lines "$floor_log" "floor: click")
    pointer move "$2" "$3" click
    wait_for "a click at $2,$3 to activate game $1" more_than "$seen" "$log" "gamesnack: activate $1"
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

# scrolls_through X Y
scrolls_through() {
    local before seen
    before=$(selected)
    seen=$(lines "$floor_log" "floor: wheel $1 $2")
    pointer move "$1" "$2" scroll 1
    wait_for "scrolling at $1,$2 to go through" more_than "$seen" "$floor_log" "floor: wheel $1 $2"
    status_is ".selected == $before" || die "scrolling at $1,$2 changed the selection"
}

# Settled: what is drawn is where the pointer finds it.
settled() {
    shows '.cards | all((.drawn.x - .hit.x | fabs) < 1 and (.drawn.y - .hit.y | fabs) < 1
        and (.drawn.w - .hit.w | fabs) < 1 and (.drawn.h - .hit.h | fabs) < 1)'
}

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up
start
wait_for "the surface" surface_up

# The mapping of the coordinates first: the nested output is flipped. Without a
# library nothing takes the pointer.
passes 100 200
passes $((width - 100)) $((height - 500))
scrolls_through 100 200
wait_for "the empty library" shows '.empty'
"$root/tests/ui/sample-library.sh" 5
wait_for "the games" shows '.count == 5'
wait_for "the cards to settle" settled

# The row as described: five covers on the screen, the selected one larger.
shows '.selected == 0 and (.cards | length) == 5 and .gap > 0
    and .cards[0].hit.w > .cards[1].hit.w and .cards[0].hit.h > .cards[1].hit.h
    and ([.cards[].hit | .x >= 0 and .y >= 0 and .x + .w <= '"$width"' and .y + .h <= '"$height"'] | all)
    and (([.cards[].hit | .y + .h] | unique | length) == 1
        or ([.cards[].hit | .y + .h / 2] | max - min) <= 1)' || die "the row: $(report)"

# A card which appears under a resting pointer is not selected: when the list
# changes, and at the start. The first move on it selects it.
resting() {
    sleep 0.6
    status_is '.selected == 0' || die "$1: a resting pointer selected a card"
}
card 2
cx=$((x + w / 2)) cy=$((y + h / 2))
"$root/tests/ui/sample-library.sh" 2
wait_for "two games" shows '.count == 2'
passes "$cx" "$cy"
"$root/tests/ui/sample-library.sh" 5
wait_for "five games" shows '.count == 5'
resting "a new card"
pointer move $((cx + 1)) "$cy"
wait_for "the first move" status_is '.selected == 2'
stop
start
wait_for "the surface" surface_up
wait_for "the games" shows '.count == 5'
wait_for "the cards to settle" settled
resting "at the start"
pointer move "$cx" "$cy"
wait_for "the first move" status_is '.selected == 2'

start_probe
# Floating low in height in a corner, so that it covers nothing of GameSnack: it
# may keep the full height it had as a column, over the right end of the row.
niri msg action move-window-to-floating
niri msg action set-window-height 200
niri msg action move-floating-window -x $((width - 340)) -y 0

# Hover selects, and a click activates.
for i in 1 0 4; do
    hover "$i"
    hits "$i" $((x + w / 2)) $((y + h / 2))
    wait_for "the cards to settle" settled
done

# At rest, clicking a card or the button leaves the keyboard where it was.
probe_focused || die "a click on a card took the focus from the window"
types a
hover 2
play_button
hits 2 $((x + w / 2)) $((y + h / 2))
probe_focused || die "a click on the button took the focus from the window"
types c

# The button plays whatever is selected, and nothing around it is GameSnack's.
for sel in 0 3; do
    hover "$sel"
    play_button
    hits "$sel" $((x + 2)) $((y + h / 2))
    hits "$sel" $((x + w - 3)) $((y + h / 2))
    hits "$sel" $((x + w / 2)) $((y + 1))
    hits "$sel" $((x + w / 2)) $((y + h - 2))
    passes $((x - 2)) $((y + h / 2))
    passes $((x + w + 1)) $((y + h / 2))
    passes $((x + w / 2)) $((y - 2))
    passes $((x + w / 2)) $((y + h + 1))
done

# A pointer merely crossing a card does not select it.
hover 0
card 3
cross=("$((x + w / 2))" "$((y + h / 2))")
pointer move "${cross[@]}" move $((width - 100)) $((height - 500))
sleep 0.4
status_is '.selected == 0' || die "crossing a card selected it"

# The wheel over a card moves the selection, elsewhere it goes through.
hover 2
pointer scroll 1
wait_for "the wheel to move on" status_is '.selected == 3'
pointer scroll -1
wait_for "the wheel to move back" status_is '.selected == 2'
pointer scroll -2
wait_for "two steps back" status_is '.selected == 0'
pointer scroll -1
sleep 0.3
status_is '.selected == 0' || die "the wheel went round past the first game"
card 0
scrolls_through $((x + w + gap / 2)) $((y + h / 2))
scrolls_through $((x + w / 2)) $((y - 2))
# Beside the row, and clear of the floating window.
scrolls_through $((width - 500)) $((height - 450))

# A window over the cards gets the click.
hover 4
niri msg action move-window-to-tiling
niri msg action set-column-width 100%
# Not at once: the window takes a moment to get there.
covered() {
    niri msg --json windows | jq -e --argjson width "$width" '.[0].layout.window_size[0] > $width * 0.9' >/dev/null
}
wait_for "the probe to cover the cards" covered
all=$(activations)
for i in 0 2 4; do
    card "$i"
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
        card "$i"
        passes $((x + w / 2)) $((y - 2))
        passes $((x + w / 2)) $((y + h + 1))
        ((i == 4)) || passes $((x + w + gap / 2)) $((y + h / 2))
    done
    card 0
    passes $((x - 2)) $((y + h / 2))
    card 4
    passes $((x + w + 1)) $((y + h / 2))
done

# Where the grown card was, above a card of normal size, clicks go through, and
# the other way round once that card has grown.
hover 4
top=$((y + 2))
middle=$((x + w / 2))
hover 0
passes "$middle" "$top"
# Card 0 as it was while normal: above it is free now that another is selected.
top0=$((y + 2))
middle0=$((x + w / 2))
hover 4
hits 4 "$middle" "$top"
passes "$middle0" "$top0"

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
nav_on
play_button
all=$(activations)
pointer move $((x + w / 2)) $((y + h / 2)) press
wait_for "the press on the button to activate" more_than "$all" "$log" "gamesnack: activate "
nav_ended activated
pointer release
(($(activations) == all + 1)) || die "the button activated more than once"
start_probe
niri msg action set-column-width 100%
nav_on
card 2
pointer move $((x + w / 2)) $((y + h / 2)) click
wait_for "the window to get the click" grep -q "probe: click" "$probe_log"
nav_ended "focus lost"
types b
no_windows "at the end"
stop_probe

# A longer list: the row scrolls, and the input region with it.
"$root/tests/ui/sample-library.sh" 12
wait_for "the longer list" shows '.count == 12'
# The pointer elsewhere, then resting on the fourth place of the row.
passes $((width - 100)) $((height - 500))
hover 0
# The card peeking in after the row is only there to be seen.
wait_for "the peek" shows '.peek.index == .places'
read -r px py < <(report | jq -r '.peek.drawn | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
passes "$px" "$py"
scrolls_through "$px" "$py"
sleep 0.3
status_is '.selected == 0' || die "the pointer on the peek selected it"
hover 0
pointer scroll 7
wait_for "seven steps" status_is '.selected == 7'
wait_for "the row to scroll" shows '.first > 0'
wait_for "the cards to settle" settled
read -r first places < <(report | jq -r '"\(.first) \(.places)"')
# The pointer still rests where it did, over whichever card is there now.
sleep 0.4
status_is '.selected == 7' || die "cards moving under a resting pointer changed the selection"
# Hovering never scrolls the row.
for ((i = first; i < first + places; i++)); do
    hover "$i"
    shows ".first == $first" || die "hovering scrolled the row"
    hits "$i" $((x + w / 2)) $((y + h / 2))
done
card "$first"
passes $((x - gap / 2 - 1)) $((y + h / 2))
card $((first + places - 1))
passes $((x + w + 1)) $((y + h / 2))

# The keys move the row under a resting pointer without losing to it.
hover $((first + 1))
nav_on
for _ in {1..12}; do
    press Right
done
wait_for "the last game" status_is '.selected == 11'
wait_for "the cards to settle" settled
sleep 0.4
status_is '.selected == 11' || die "a resting pointer took the selection from the keys"
shows '.peek == null' || die "a peek after the last game"
expect 0 "" nav off
nav_ended command

stop
if grep -E '^ *(.\[[0-9;]*m)* *(WARN|ERROR|CRITICAL|FATAL)' "$log" | grep -vF "gamesnack: library: "; then
    die "warnings or errors in the log"
fi

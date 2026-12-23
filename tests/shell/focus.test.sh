#!/usr/bin/env bash
# Keyboard focus: none at rest, taken by navigation mode without a click, given
# back afterwards. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep"
enter_nested "$@"

# The keys of navigation mode, ending with Return on the second card.
use_keys() {
    local seen
    seen=$(lines "$log" "gamesnack: activate ")
    press Right
    wait_for "Right" status_is '.selected == 1'
    press Right
    wait_for "Right" status_is '.selected == 2'
    press Left
    wait_for "Left" status_is '.selected == 1'
    press Return
    nav_ended activated
    (($(lines "$log" "gamesnack: activate ") == seen + 1)) || die "Return did not activate once"
    logged "gamesnack: activate 1" || die "Return activated the wrong card"
}

first_card() {
    local i
    nav_on
    for i in 1 2 3 4; do
        press Left
    done
    wait_for "the first card" status_is '.selected == 0'
    press Escape
    nav_ended escape
}

start
wait_for "the surface" surface_up
start_probe

# At rest.
types hello
press Right
typed+="<Right>"
wait_for "Right to reach the probe" probe_has "$typed"
status_is '. == {nav: false, selected: 0, output: "winit", visible: true}' || die "GameSnack reacted to typing"
no_key_surface || die "a key surface at rest"
(($(lines "$log" "gamesnack: activate ") == 0)) || die "activated at rest"
no_windows "at rest"

# With a window open.
nav_on
status_is '.nav' || die "nav on: status"
surface_up || die "nav changed the visible surface"
key_surface_up || die "no key surface"
[[ $(niri msg --json focused-window) == null ]] || die "the window kept the focus"
no_windows "nav on"
use_keys
types a
first_card
types b
nav_on
expect 0 "" nav off
nav_ended command
types c

# A second "on" changes nothing.
nav_on
expect 0 "" nav on
press Right
wait_for "Right" status_is '.selected == 1'
key_surface_up || die "second on: key surface"

# Focusing a window ends it: with a key binding, which takes the keyboard away,
# and through niri's IPC, which does not.
first_id=$probe_id
qs --path "$root/tests/shell/probe" >"$work/probe2.log" 2>&1 </dev/null &
second=$!
pids+=("$second")
windows_are() { niri msg --json windows | jq -e "length == $1" >/dev/null; }
wait_for "a second window" windows_are 2
for action in "focus-window --id $first_id" focus-column-right focus-window-previous; do
    seen=$(lines "$log" "nav watches the windows")
    nav_on
    wait_for "the window watch" more_than "$seen" "$log" "nav watches the windows"
    # shellcheck disable=SC2086  # several words
    niri msg action $action
    nav_ended "focus lost"
    wait_for "a window to have the focus" probe_focused
done
watch_gone() { ! pgrep -P "$app" -f event-stream >/dev/null; }
wait_for "the window watch to end" watch_gone
kill "$second"
wait "$second" || true
wait_for "the second window to close" windows_are 1
types d
stop_probe

# Without any window.
first_card
nav_on
use_keys
first_card
nav_on
expect 0 "" nav off
nav_ended command

# Opening a window ends it.
nav_on
start_probe
nav_ended "focus lost"
types e

# Quick toggling, ending off.
for _ in {1..10}; do
    "$cli" nav on
    "$cli" nav off
done
status_is '.nav | not' || die "after quick on/off"
wait_for "the key surface to go away" no_key_surface
surface_up || die "after quick on/off: surface"
types f

# Quick toggling, ending on.
for _ in {1..11}; do
    "$cli" nav toggle
done
status_is '.nav' || die "after quick toggles"
last_is_keyboard() {
    [[ $(grep -E 'gamesnack: nav (on|off|has)' "$log" | tail -n 1) == *"nav has the keyboard" ]]
}
wait_for "the keyboard after quick toggles" last_is_keyboard
key_surface_up || die "after quick toggles: key surface"
surface_up || die "after quick toggles: surface"
seen=$("$cli" status | jq .selected)
press Right
wait_for "Right after quick toggles" status_is ".selected == $seen + 1"
no_windows "after quick toggles"
press Escape
nav_ended escape
types g

# Under a fullscreen window niri gives no focus: the mode must not stay on.
niri msg action fullscreen-window
expect 0 "" nav on
nav_ended "no focus"
(($(lines "$log" "no keyboard focus") == 1)) || die "expected one line about the focus"
types h
no_windows "at the end"

stop
wait_for "the surface to go away" no_surface
if grep -E '^ *(WARN|ERROR|CRITICAL|FATAL)' "$log" | grep -vF "gamesnack: nav: no keyboard focus"; then
    die "warnings or errors in the log"
fi

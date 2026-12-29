#!/usr/bin/env bash
# Inside a real, headless Mango: GameSnack draws its layer surface and starts a
# game, navigation mode turns itself on on an empty tag and off when a window
# comes, and the keys come back to it after launchers, a lock screen, the
# overview and tag switches, which Mango does not do by itself. Exit code 77:
# skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="grim pgrep"
enter_mango "$@"

# For the games: systemd is out of reach here, so they are started on their own.
export GAMESNACK_LAUNCH_WAIT_MS=1500
configure '{"output":"HEADLESS-1","autoNavigation":true}'

# The colours of a picture of the monitor, as a sum of its bytes: not black.
picture_is_drawn() {
    [[ $(grim -o "$first" -t ppm - | tail -c +24 | tr -d '\0' | head -c 4000 | wc -c) -gt 100 ]]
}

start
wait_for "the surface" surface_up
came_on 0
wait_for "the key surface" key_surface_up
wait_for "a picture" picture_is_drawn
no_windows "at the start"
keys_work

# Search, typed as on a desktop.
press slash
enter an
wait_for "the search" status_is '.search == "an"'
press Escape
wait_for "the search cleared" status_is '.search == ""'

# A game: a stub, which leaves a mark. No window comes of it, so the keys are
# wanted again after a while.
seen=$(keyboards)
press Return
wait_for "the game to start" test -e "$work/started"
wait_for "the activation" logged "gamesnack: activate "
came_on "$seen"
keys_work

# A window ends it, and gets the typing. Once it is gone, the mode is back.
seen=$(keyboards)
start_probe
nav_ended "desktop left"
types hi
press Right
typed+="<Right>"
wait_for "Right to reach the window" probe_has "$typed"
stop_probe
came_on "$seen"
keys_work

# Another tag, which is empty: Mango takes the keys on the switch.
seen=$(keyboards)
tag 2
came_on "$seen"
keys_work
# Back, a window, and over to the empty tag and back again.
start_probe
nav_ended "desktop left"
seen=$(keyboards)
tag 3
came_on "$seen"
keys_work
tag 2
nav_ended "desktop left"
types two
seen=$(keyboards)
stop_probe
came_on "$seen"
keys_work

# A launcher which is merely on-demand: it gets the keys and keeps them, and
# gives them back by closing.
for focus in ondemand exclusive; do
    seen=$(keyboards)
    popup "$focus"
    popup_gets_the_keys
    sleep 1
    popup_gets_the_keys
    (($(keyboards) == seen)) || die "$focus: GameSnack took the keys while the launcher was open"
    status_is '.nav' || die "$focus: navigation mode ended"
    kill_popup
    came_on "$seen"
    keys_work
done

# One which lets go of the keyboard and stays on screen: GameSnack gets them
# once it is gone, or with the next switch of the tag.
seen=$(keyboards)
popup exclusive
popup_call release
sleep 1
seen=$(keyboards)
tag 4
came_on "$seen"
keys_work
kill_popup

# Three in a row.
for i in 1 2 3; do
    seen=$(keyboards)
    popup exclusive
    popup_gets_the_keys
    kill_popup
    came_on "$seen"
    # Not so fast that it looks like a fight over the keys.
    sleep 0.5
done
keys_work
(($(lines "$log" "taken again and again") == 0)) || die "GameSnack took this for a fight over the keys"

# Something on demand which takes the keys whenever it loses them, and was there
# before GameSnack had them: not over and over. It is on screen while GameSnack
# is put away and brought back.
"$cli" hide
wait_for "put away" status_is '.hidden'
greedy_log=$work/greedy.log
: >"$greedy_log"
qs --path "$root/tests/mango/greedy" >>"$greedy_log" 2>&1 </dev/null &
greedy_pid=$!
pids+=("$greedy_pid")
wait_for "it to be there" grep -qF "greedy: has the keyboard" "$greedy_log"
"$cli" show
sleep 3
took=$(lines "$greedy_log" "greedy: has the keyboard")
printf 'something greedy got the keys %d times in 3 s\n' "$took"
((took <= 8)) || die "the keys went back and forth $took times"
kill "$greedy_pid"
wait "$greedy_pid" || true
seen=$(keyboards)
tag 7
came_on "$seen"
keys_work

# A lock screen: it keeps the keys, and nothing of them reaches GameSnack.
lock_log=$work/lock.log
: >"$lock_log"
qs --path "$root/tests/shell/lock" >>"$lock_log" 2>&1 </dev/null &
lock_pid=$!
pids+=("$lock_pid")
wait_for "the lock" grep -qF "lock: locked" "$lock_log"
sleep 1
seen=$(keyboards)
selected=$("$cli" status | jq .selected)
press Left
wait_for "the lock to get the key" grep -qF "lock: key" "$lock_log"
status_is ".selected == $selected" || die "a key for the lock screen reached GameSnack"
qs ipc --path "$root/tests/shell/lock" call lock unlock
came_on "$seen"
keys_work
kill "$lock_pid"
wait "$lock_pid" || true

# The overview covers the desktop: also an empty tag's, when another has a window.
start_probe
nav_ended "desktop left"
seen=$(keyboards)
tag 6
came_on "$seen"
mmsg dispatch toggleoverview >/dev/null
wait_for "navigation mode to end in the overview" status_is '.nav | not'
seen=$(keyboards)
# Leaving it goes to the window.
mmsg dispatch toggleoverview >/dev/null
wait_for "the window again" probe_focused
stays_off "back at the window"
stop_probe
came_on "$seen"
keys_work

# A minimized window is not on the desktop; restored, it is.
start_probe
nav_ended "desktop left"
seen=$(keyboards)
mmsg dispatch minimized >/dev/null
came_on "$seen"
keys_work
mmsg dispatch restore_minimized >/dev/null
nav_ended "desktop left"
seen=$(keyboards)
stop_probe
came_on "$seen"

# "nav off" holds on this empty desktop, until it is left.
"$cli" nav off
nav_ended command
stays_off "after nav off"
seen=$(keyboards)
start_probe
stop_probe
came_on "$seen"

# Put away and back.
"$cli" hide
wait_for "put away" status_is '.hidden and (.nav | not)'
wait_for "the surface to go" no_surface
seen=$(keyboards)
"$cli" show
wait_for "back" surface_up
came_on "$seen"
keys_work

# The settings page, which stays while a launcher has the keys and has them
# again after it.
seen=$(keyboards)
"$cli" settings
wait_for "the page" status_is '.settings and .nav'
popup exclusive
status_is '.settings' || die "the page closed under a launcher"
seen=$(keyboards)
kill_popup
came_on "$seen"
status_is '.settings and .nav' || die "not the page with the keys"
press Escape
wait_for "the page to close" status_is '.settings | not'

# The streams from Mango end, as when it is restarted: said once, taken up again.
mapfile -t streams < <(watchers)
((${#streams[@]} == 2)) || die "not two watching mmsg: ${streams[*]}"
kill "${streams[@]}"
wait_for "the loss" logged "gamesnack: no event stream from Mango"
wait_for "the streams again" logged "gamesnack: Mango's event stream is back"
(($(lines "$log" "gamesnack: no event stream from Mango") == 1)) || die "said more than once"
wait_for "the mode again" status_is '.nav'
wait_for "its keyboard" key_surface_up
sleep 0.5
keys_work
start_probe
nav_ended "desktop left"
seen=$(keyboards)
stop_probe
came_on "$seen"

stop
wait_for "the surface to go away" no_surface
log_clean "gamesnack: no event stream from Mango"
! grep -qF "Binding loop" "$log" || die "a binding loop"
[[ -z $(watchers) ]] || die "mmsg outlived GameSnack"

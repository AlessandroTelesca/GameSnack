#!/usr/bin/env bash
# Inside a real Hyprland with two monitors, GameSnack on the second:
# navigation mode turns itself on only while that one is focused, asking for it
# fetches the focus there and takes it back, a game starts, the settings page
# stays when the other monitor is clicked, and a change of monitor is tried
# there. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="pgrep gcc wayland-scanner pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
fi
export HYPRLAND_OUTPUTS=2
enter_hyprland "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

# The monitor GameSnack is on, and the other.
home=HEADLESS-2
other=WAYLAND-1
export GAMESNACK_MONITOR_TRIAL_MS=20000 GAMESNACK_LAUNCH_WAIT_MS=1500
configure "{\"output\":\"$home\",\"autoNavigation\":true}"

page() {
    debug page | grep -m1 -E '^(\{|null)'
}

on_page() {
    local reply
    reply=$(page 2>/dev/null) && jq -e ". as \$p | $1" <<<"$reply" >/dev/null
}

expect_page() {
    local deadline=$((SECONDS + 10))
    until on_page "$2"; do
        ((SECONDS < deadline)) || die "$1: $(page) $("$cli" status)"
        sleep 0.02
    done
}

# click MONITOR X Y: a point of that monitor.
click() {
    local offset=0
    [[ $1 == WAYLAND-1 ]] || offset=1920
    "$work/vpointer" 3840 1080 move $((offset + $2)) "$3" wait 200 click
}

focus_monitor "$other"
start
wait_for "the surface" surface_up "$home"
stays_off "while the other monitor is focused"

# The focus moves here: on its own, and away again.
seen=$(keyboards)
focus_monitor "$home"
came_on "$seen"
wait_for "the key surface" key_surface_up "$home"
keys_work
focus_monitor "$other"
nav_ended "desktop left"
monitor_is "$other" || die "the focus was moved"
seen=$(keyboards)
focus_monitor "$home"
came_on "$seen"
keys_work
# A launcher there, closed again.
seen=$(keyboards)
popup exclusive
kill_popup
came_on "$seen"
monitor_is "$home" || die "the focus was moved"

# Asked for from the other monitor: there and back.
focus_monitor "$other"
nav_ended "desktop left"
nav_on
wait_for "the focus to be fetched" monitor_is "$home"
wait_for "the key surface" key_surface_up "$home"
keys_work
press Escape
nav_ended escape
wait_for "the focus to go back" monitor_is "$other"

# By "nav" again, and "nav off".
nav_on
wait_for "the focus to be fetched" monitor_is "$home"
"$cli" nav off
nav_ended command
wait_for "the focus to go back" monitor_is "$other"

# A game started with the keys keeps the focus where it is.
nav_on
seen=$(keyboards)
press Return
wait_for "the game to start" test -e "$work/started"
wait_for "the activation" logged "gamesnack: activate "
wait_for "the launch" logged "gamesnack: launch "
monitor_is "$home" || die "the focus went away with a game"

# Put away: back to where it was fetched from.
focus_monitor "$other"
nav_on
"$cli" hide
wait_for "put away" status_is '.hidden and (.nav | not)'
wait_for "the focus to go back" monitor_is "$other"
"$cli" show
wait_for "back" surface_up "$home"

# The settings page: a click on the other monitor takes the focus and the keys,
# and leaves the page.
"$cli" settings
wait_for "the page" status_is '.settings and .nav'
wait_for "the focus to be fetched" monitor_is "$home"
expect_page "the page" '$p != null'
wait_for "its keyboard" key_surface_up "$home"
sleep 0.3
click "$other" 900 500
wait_for "the other monitor" monitor_is "$other"
nav_ended "focus lost"
status_is '.settings' || die "the page closed by a click on the other monitor"
expect_page "the hint" '.hints.text == "Click to continue"'
read -r x y < <(page | jq -r '.rect | "\(.x + 8 | floor) \(.y + 8 | floor)"')
click "$home" "$x" "$y"
wait_for "the keys by a click" status_is '.settings and .nav'
monitor_is "$home" || die "not on the page's monitor"

# The monitor is changed on the page: tried there, with the keys, and kept or not.
# By the keys: the row of the monitor, its list, and the other one.
for try in {1..20}; do
    on_page '.focus == "monitor"' && break
    press Down
done
expect_page "on the row" '.focus == "monitor"'
press Return
expect_page "the monitors" '.sub == "monitors"'
for key in Down Down Up Up Up; do
    on_page ".focus == \"output:$other\"" && break
    press "$key"
    sleep 0.1
done
expect_page "on the other monitor" ".focus == \"output:$other\""
press Return
wait_for "the surface there" surface_up "$other"
wait_for "the question" on_page '.sub == "confirm"'
wait_for "the focus there" monitor_is "$other"
wait_for "the keys there" key_surface_up "$other"
sleep 0.3
press Escape
wait_for "the way back" jq -e ".output == \"$home\"" "$settings"
wait_for "the surface back" surface_up "$home"
"$cli" nav off
no_windows "at the end"
stop
# Of GAMESNACK_DEBUG alone: the surface on the new monitor is there before the
# one on the old is gone.
log_clean "registered for target gamesnack-debug" "Quickshell was built against Qt"
! grep -qF "Binding loop" "$log" || die "a binding loop"

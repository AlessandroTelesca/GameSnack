#!/usr/bin/env bash
# Inside a real Hyprland, navigation mode asked for: it gets the keys over a
# window and on an empty workspace and gives them back, ends when anything takes
# them, the settings page stays without the keyboard until it is clicked, the
# search is typed, and the gamepad's buttons act only while GameSnack has the
# keys. A script stands in for gamesnack-pad. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="pgrep gcc wayland-scanner pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
fi
enter_hyprland "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

# The pad: what is written into the fifo is what the helper says.
export FAKE_PAD=$work/fake-pad
mkdir "$FAKE_PAD"
mkfifo "$FAKE_PAD/fifo"
exec 8<>"$FAKE_PAD/fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'PAD'
#!/usr/bin/env bash
exec 3<>"$FAKE_PAD/fifo"
while IFS= read -r -t 0.05 -u 3 _; do :; done
trap 'exit 0' TERM
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do
    printf '%s\n' "$line"
done
PAD
chmod +x "$GAMESNACK_PAD"

# pad BUTTON: pressed and let go.
pad() {
    printf 'press %s\nrelease %s\n' "$1" "$1" >&8
}

helper_running() {
    pgrep -f "^bash $GAMESNACK_PAD\$" >/dev/null
}

helper_gone() {
    ! helper_running
}

# pad_does_nothing WHAT: a press moves nothing and turns nothing on.
pad_does_nothing() {
    local before
    before=$("$cli" status | jq -c '{nav, selected, settings}')
    pad right
    pad guide
    sleep 0.6
    status_is "{nav, selected, settings} == $before" || die "$1: the pad acted: $("$cli" status)"
}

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

# typed_to_window TEXT: it gets the keys, and none went elsewhere.
window_has_the_keys() {
    types "$1"
}

start
wait_for "the surface" surface_up
stays_off "with the setting off"
wait_for "the pad's helper" helper_running

# ------------------------------------------------------------------ over a window

start_probe
window_has_the_keys one
wait_for "the helper to stop with a window" helper_gone
nav_on
key_surface_up || die "no key surface"
wait_for "the helper in navigation mode" helper_running
press Right
wait_for "Right" status_is '.selected == 1'
pad right
wait_for "Right of the pad" status_is '.selected == 2'
press slash
enter an
wait_for "the search" status_is '.search == "an"'
press Escape Escape
nav_ended escape
window_has_the_keys two

# A window which opens takes the keys; a second one here.
nav_on
qs --path "$root/tests/shell/probe" >"$work/probe2.log" 2>&1 </dev/null &
second=$!
pids+=("$second")
nav_ended "focus lost"
kill "$second"
wait "$second" || true

# ------------------------------------------------------------------ on an empty workspace

workspace 2
stays_off "an empty workspace"
nav_on
keys_work
"$cli" nav off
nav_ended command

# The pad asks for the mode, and then uses it.
wait_for "the helper" helper_running
sleep 0.5
pad guide
wait_for "the mode by the pad" status_is '.nav'
wait_for "the key surface" key_surface_up
sleep 0.3
keys_work
selected=$("$cli" status | jq .selected)
pad left
wait_for "Left of the pad" status_is ".selected == $((selected - 1))"

# Another workspace ends it, empty as it is.
workspace 3
nav_ended "focus lost"

# A launcher takes the keys: the mode ends, and the pad does nothing.
for focus in ondemand exclusive; do
    nav_on
    popup "$focus"
    nav_ended "focus lost"
    popup_gets_the_keys
    selected=$("$cli" status | jq .selected)
    pad right
    sleep 0.6
    status_is ".selected == $selected and (.nav | not)" || die "$focus: the pad acted"
    popup_gets_the_keys
    kill_popup
    stays_off "after the $focus launcher"
done

# A lock screen: the pad does nothing that reaches anyone.
lock_log=$work/lock.log
: >"$lock_log"
qs --path "$root/tests/shell/lock" >>"$lock_log" 2>&1 </dev/null &
lock_pid=$!
pids+=("$lock_pid")
wait_for "the lock" grep -qF "lock: locked" "$lock_log"
selected=$("$cli" status | jq .selected)
pad right
pad guide
sleep 1.5
status_is ".selected == $selected" || die "the pad acted under a lock screen: $("$cli" status)"
qs ipc --path "$root/tests/shell/lock" call lock unlock
kill "$lock_pid"
wait "$lock_pid" || true
"$cli" nav off
status_is '.nav | not' || die "nav off"

# ------------------------------------------------------------------ the settings page

# On an empty workspace, as a window would be over the page.
workspace 4
"$cli" settings
wait_for "the page" status_is '.settings and .nav'
expect_page "the page" '$p != null'
wait_for "its keyboard" key_surface_up
sleep 0.3
press Down
expect_page "a row" '$p.focus != null'
before=$(page | jq -c '{section, sub, focus}')
popup exclusive
nav_ended "focus lost"
status_is '.settings' || die "the page closed under a launcher"
expect_page "the hint" '.hints.text == "Click to continue"'
popup_gets_the_keys
kill_popup
status_is '.settings and (.nav | not)' || die "the page changed after the launcher: $("$cli" status)"
# A press on the page, by its corner, where nothing is to be pressed; the pause
# as a hand would have it between getting there and pressing.
read -r x y < <(page | jq -r '.rect | "\(.x + 8 | floor) \(.y + 8 | floor)"')
"$work/vpointer" 1920 1080 move "$x" "$y" wait 200 click
wait_for "the keys by a click" status_is '.settings and .nav'
expect_page "the hint again" '.hints.text != "Click to continue"'
press Escape
wait_for "the page to close" status_is '.settings | not'
"$cli" nav off

# Over a window it is asked for as well, and has the keys.
workspace 1
"$cli" settings
wait_for "the page over a window" status_is '.settings and .nav'
wait_for "its keyboard" key_surface_up
sleep 0.3
press Escape
wait_for "the page to close" status_is '.settings | not'
"$cli" nav off

# ------------------------------------------------------------------ put away

workspace 1
nav_on
"$cli" hide
wait_for "put away" status_is '.hidden and (.nav | not)'
wait_for "the surface to go" no_surface
window_has_the_keys three
"$cli" toggle
wait_for "back" surface_up
"$cli" toggle
wait_for "put away again" status_is '.hidden'
"$cli" nav on
wait_for "back with the keys" status_is '.nav and (.hidden | not)'
"$cli" nav off
stop_probe
no_windows "at the end"
stop
# The pad's button under the lock screen asked for the mode, which got no keys.
log_clean "gamesnack: nav: no keyboard focus" "Quickshell was built against Qt"
! grep -qF "Binding loop" "$log" || die "a binding loop"

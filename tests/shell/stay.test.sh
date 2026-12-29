#!/usr/bin/env bash
# The settings page without the keyboard, inside a nested niri: it stays as it
# was left, takes no key, gets the keys back by a press on it or with the empty
# desktop, and closes only when asked to. The nested niri has one output, so
# another monitor is told of by a fake niri. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype wl-copy gcc wayland-scanner pkg-config"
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

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
# A second monitor to try, drawn on the only one there is.
export GAMESNACK_TEST_OUTPUTS="TWIN-1=winit"
export GAMESNACK_MONITOR_TRIAL_MS=6000

# ------------------------------------------------------------------ helpers

output_size() {
    niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"'
}

pointer() {
    local width height
    read -r width height < <(output_size)
    "$work/vpointer" "$width" "$height" "$@"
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
        ((SECONDS < deadline)) || die "$1: $(page) $(debug ui) $("$cli" status)"
        sleep 0.02
    done
}

row() {
    printf '(.rows[] | select(.id == "%s"))' "$1"
}

keyboard_there() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.keyboard' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

keys_there() {
    wait_for "the keyboard" keyboard_there
    status_is '.nav and .settings' || die "not the page with the keys: $("$cli" status)"
}

open_page() {
    "$cli" settings || die "gamesnack settings failed"
    expect_page "the page" '$p != null'
    keys_there
}

closed() {
    expect_page "$1" '$p == null'
    status_is '.settings | not' || die "$1: still said to be open"
}

at() {
    expect_page "the focus on $1" ".focus == \"$1\""
}

# to ID: by the keys, from the top.
to() {
    local try now
    press Home
    expect_page "Home" '.focus == ([.rows[] | select(.kind != "note")][0].id)'
    for try in {1..45}; do
        now=$(page | jq -r .focus)
        [[ $now != "$1" ]] || return 0
        press Down
        expect_page "a row down" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

tabs_to() {
    local try now
    press Home
    press Up
    at @tabs
    for try in {1..6}; do
        now=$(page | jq -r .section)
        [[ $now != "$1" ]] || break
        press Right
        expect_page "a section on" ".section != \"$now\""
    done
    expect_page "section $1" ".section == \"$1\""
}

rect() {
    read -r x y w h < <(page | jq -r "$1 | \"\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)\"")
    [[ $h == [0-9]* ]] || die "no $1: $(page)"
}

# click JQ-PATH: the middle of that rectangle, once it rests.
click() {
    local first try
    for try in {1..20}; do
        rect "$1"
        first="$x $y $w $h"
        sleep 0.05
        rect "$1"
        [[ "$x $y $w $h" != "$first" ]] || break
    done
    pointer move $((x + w / 2)) $((y + h / 2)) click
}

# All that the page is, but for the focus which shows.
state() {
    page | jq -c '{section, sub, title, focus, contentY, status,
        rows: [.rows[] | {id, value, mark, on, field: (.field // null
            | if . then {length, text, cursor, selected} else . end)}]}'
}

# away_from WHAT STATE: the keys are gone, the page is as it was, and shows it.
away_from() {
    wait_for "$1: no navigation mode" status_is '.nav | not'
    wait_for "$1: no key surface" no_key_surface
    status_is '.settings' || die "$1: the page is gone: $("$cli" status)"
    expect_page "$1: the hint" '.hints.text == "Click to continue"'
    expect_page "$1: no focus ring or caret" \
        '([.rows[] | .focused] | any | not) and ([.rows[] | .field.caret // false] | any | not)
            and ([.tabs[] | .filled] | any | not)'
    [[ $(state) == "$2" ]] || die "$1: the page changed: $(state), was $2"
}

# Back by a press on the row, which is where the page was.
back_by() {
    click "$(row "$1").rect"
    keys_there
    at "$1"
    expect_page "the hint again" '.hints.text != "Click to continue"'
}

field_is() {
    expect_page "the text of $1" "$(row "$1").field.text == \"$2\""
}

windows_are() {
    niri msg --json windows | jq -e "length == $1" >/dev/null
}

second_probe() {
    qs --path "$root/tests/shell/probe" >"$work/probe2.log" 2>&1 </dev/null &
    second=$!
    pids+=("$second")
    wait_for "a second window" windows_are 2
}

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up
start
wait_for "the surface" surface_up

# ------------------------------------------------------------------ asked for, over a window

# The window is in the left half, the page at the right.
start_probe
types one
open_page
tabs_to games
to add
press Return
expect_page "the form" '.sub == "game"'
at name
enter "My Game"
field_is name "My Game"
press Down
at command
enter "run-me --now"
field_is command "run-me --now"
press Left Left Left
expect_page "the cursor" "$(row command).field.cursor == 9"
was=$(state)

# A click on the window.
pointer move 200 300 click
away_from "a click on a window" "$was"
# Nothing is swallowed, also not what would close or move the page.
types two
press Escape Right
typed+="<Escape><Right>"
wait_for "Escape and Right to reach the window" probe_has "$typed"
[[ $(state) == "$was" ]] || die "keys for the window moved the page: $(state)"
# The pointer on its way over the page leaves its focus.
rect "$(row name).rect"
pointer move $((x + w / 2)) $((y + h / 2))
pointer move $((x + w / 2 + 5)) $((y + h / 2))
sleep 0.3
[[ $(state) == "$was" ]] || die "hover moved the focus without the keys: $(state)"
# A press brings the keys, to where the cursor was.
back_by command
[[ $(state) == "$was" ]] || die "not continued: $(state), was $was"
enter "X"
field_is command "run-me --Xnow"
# Pasting, as of a path copied elsewhere.
printf '/p' | wl-copy
chord ctrl v
field_is command "run-me --X/pnow"

# Through niri's IPC, which leaves the keyboard: a second window, and back.
first_id=$probe_id
was=$(state)
second_probe
away_from "a new window" "$was"
# Both into the left column, or the new window would lie over the page.
niri msg action consume-or-expel-window-left
back_by command
niri msg action focus-window --id "$first_id"
away_from "focus-window" "$was"
# Another field than the one it was on: its text goes on at the end.
click "$(row name).rect"
keys_there
at name
enter "!"
field_is name "My Game!"
kill "$second"
wait "$second" || true
wait_for "the second window to close" windows_are 1

# Another workspace and back.
was=$(state)
niri msg action focus-workspace-down
away_from "another workspace" "$was"
niri msg action focus-workspace-up
wait_for "the window to have the focus" probe_focused
away_from "back on the workspace" "$was"
types three
back_by name
enter "?"
field_is name "My Game!?"

# A click beside the page, on the wallpaper of the same monitor.
was=$(state)
pointer move 1000 1000 click
away_from "a click on the wallpaper" "$was"

# Asking for navigation mode continues it, too.
expect 0 "" nav toggle
keys_there
[[ $(state) == "$was" ]] || die "not continued by nav toggle: $(state), was $was"
expect 0 "" settings
[[ $(state) == "$was" ]] || die "not continued by gamesnack settings: $(state)"

# Scrolled down. Home would move the cursor of a field, so row by row.
for id in command cover hero logo save cancel; do
    press Down
    at "$id"
done
expect_page "scrolled" ".contentY > 0"
was=$(state)
pointer move 200 300 click
away_from "scrolled" "$was"
# A press on no control of the page, such as its title, does nothing but that.
rect .rect
pointer move $((x + 200)) $((y + 45)) click
keys_there
[[ $(state) == "$was" ]] || die "not continued by a press on the title: $(state), was $was"
# Discard changes.
press Return
expect_page "discarded" '.sub == "" and .section == "games"'

# The key of SteamGridDB, which is typed unseen.
tabs_to artwork
to key
press Return
expect_page "the key field" '.sub == "key"'
enter "SeCrEt"
expect_page "typed" "$(row field).field.length == 6"
was=$(state)
pointer move 200 300 click
away_from "typing a key" "$was"
types four
back_by field
enter "123"
expect_page "typed on" "$(row field).field.length == 9"
if grep -q "SeCrEt" "$log"; then
    die "the key is in the log"
fi

# ------------------------------------------------------------------ what closes it

# The sign, without the keys: closed, and the keys stay away.
pointer move 200 300 click
wait_for "no navigation mode" status_is '.nav | not'
click .close
closed "the sign without the keys"
sleep 0.4
status_is '.nav | not' || die "closing fetched the keys"
types five

# The sign and Escape, with them.
open_page
click .close
closed "the sign"
status_is '.nav' || die "the sign ended navigation mode"
press Escape
nav_ended escape
open_page
press Escape
closed "Escape"
press Escape
nav_ended escape

# "nav off", "hide" and the monitor going, without the keys.
open_page
pointer move 200 300 click
wait_for "no navigation mode" status_is '.nav | not'
expect 0 "" nav off
closed "nav off"
open_page
pointer move 200 300 click
wait_for "no navigation mode" status_is '.nav | not'
expect 0 "" hide
wait_for "hidden" status_is '.hidden and (.settings | not)'
expect 0 "" show
wait_for "the surface" surface_up
closed "after hide and show"
open_page
pointer move 200 300 click
wait_for "no navigation mode" status_is '.nav | not'
printf '{"output":"NOPE-1","autoNavigation":false}\n' >"$settings"
wait_for "the output gone" status_is '(.visible or .settings) | not'
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface" surface_up
closed "after the monitor came back"

# Another monitor on trial, given up on the old one without the keys: the page
# comes back there and takes nothing.
open_page
to monitor
press Return
expect_page "the monitors" '.sub == "monitors"'
to output:TWIN-1
before=$(lines "$log" "nav has the keyboard")
press Return
# Once the page is on the new monitor, with its keys.
wait_for "the move" status_is '.output == "TWIN-1"'
wait_for "the keys there" more_than "$before" "$log" "nav has the keyboard"
expect_page "the trial" '.sub == "confirm"'
keys_there
pointer move 200 300 click
wait_for "no navigation mode" status_is '.nav | not'
status_is '.settings' || die "the trial lost the page"
wait_for "the way back" jq -e '.output == "winit"' "$settings"
expect_page "the page back" '$p != null and .section == "display"'
status_is '.settings and (.nav | not)' || die "the page took the keys: $("$cli" status)"
types six
stop_probe
"$cli" nav off
closed "the end"
# TWIN-1 is made up, and niri cannot focus it.
log_clean "gamesnack: nav: niri msg could not"
stop

# ------------------------------------------------------------------ automatic

printf '{"output":"winit"}\n' >"$settings"
start
wait_for "the surface" surface_up
wait_for "automatic mode" status_is '.nav'
open_page
tabs_to games
to add
press Return
expect_page "the form" '.sub == "game"'
enter "Auto"
field_is name "Auto"
was=$(state)
start_probe
away_from "a window on the empty desktop" "$was"
types seven
before=$(lines "$log" "nav has the keyboard")
stop_probe
wait_for "the keys by themselves" more_than "$before" "$log" "nav has the keyboard"
keys_there
[[ $(state) == "$was" ]] || die "not continued on the empty desktop: $(state), was $was"
enter "matic"
field_is name "Automatic"
# The setting switched off on the page: a window takes the keys and leaves it.
press Escape
expect_page "out of the form" '.sub == ""'
tabs_to behaviour
to autoNavigation
press Return
wait_for "off" jq -e '.autoNavigation == false' "$settings"
status_is '.nav and .settings' || die "switched off: $("$cli" status)"
was=$(state)
start_probe
away_from "a window, the setting off" "$was"
logged "nav off: desktop left" || die "not ended by the window"
types eight
stop_probe
sleep 0.4
status_is '(.nav | not) and .settings' || die "setting off: $("$cli" status)"
back_by autoNavigation
# That was a press on the switch.
wait_for "on again" jq -e '.autoNavigation != false' "$settings"
press Escape
closed "Escape"
log_clean
stop

# ------------------------------------------------------------------ another monitor

mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
if [[ $* == "msg --json event-stream" ]]; then
    exec tail -n +1 -s 0.05 -f "$FAKE_DIR/events"
fi
printf '%s\n' "$*" >>"$FAKE_DIR/calls"
[[ $* != "msg --json focused-output" ]] || echo '{"name":"winit"}'
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake
events=$work/fake/events
: >"$FAKE_DIR/calls"
printf '{"WorkspacesChanged":{"workspaces":[{"id":1,"output":"winit","is_active":true,"is_focused":true},{"id":2,"output":"OTHER-1","is_active":true,"is_focused":false}]}}\n' >"$events"
echo '{"WindowsChanged":{"windows":[]}}' >>"$events"
other() {
    echo '{"WorkspaceActivated":{"id":2,"focused":true}}' >>"$events"
}
here() {
    echo '{"WorkspaceActivated":{"id":1,"focused":true}}' >>"$events"
}

for auto in false true; do
    printf '{"output":"winit","autoNavigation":%s}\n' "$auto" >"$settings"
    app_path=$work/fake:$PATH
    start
    wait_for "the surface" surface_up
    open_page
    tabs_to games
    to add
    press Return
    expect_page "the form" '.sub == "game"'
    enter "Elsewhere"
    field_is name "Elsewhere"
    was=$(state)
    other
    away_from "another monitor ($auto)" "$was"
    before=$(lines "$log" "nav has the keyboard")
    here
    if [[ $auto == true ]]; then
        wait_for "the keys by themselves" more_than "$before" "$log" "nav has the keyboard"
        keys_there
    else
        sleep 0.4
        status_is '.nav | not' || die "the keys without being asked for"
        back_by name
    fi
    [[ $(state) == "$was" ]] || die "not continued ($auto): $(state), was $was"
    ! grep -q focus-monitor "$FAKE_DIR/calls" || die "the focus was moved: $(cat "$FAKE_DIR/calls")"
    log_clean
    stop
done

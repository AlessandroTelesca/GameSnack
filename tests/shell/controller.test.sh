#!/usr/bin/env bash
# The gamepad in the shell, inside a nested niri: every button in every state,
# and above all that a press does nothing unless the desktop really has the
# focus. A script stands in for gamesnack-pad and prints what is written into a
# fifo; no pad and no input device is involved. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep gcc wayland-scanner pkg-config"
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
# How long a launch is on its way: long enough to be looked at.
export GAMESNACK_LAUNCH_WAIT_MS=2000
printf '{"output":"winit"}\n' >"$settings"
popup_log=$work/popup.log
lock_log=$work/lock.log

export FAKE_PAD=$work/fake-pad
mkdir "$FAKE_PAD"
mkfifo "$FAKE_PAD/fifo"
exec 8<>"$FAKE_PAD/fifo"
pad_events=$FAKE_PAD/events
: >"$pad_events"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'PAD'
#!/usr/bin/env bash
# Stands in for gamesnack-pad. The mode, read at the start, says how it behaves.
mode=$(<"$FAKE_PAD/mode")
note() { printf '%s\n' "$1" >>"$FAKE_PAD/events"; }
exec 3<>"$FAKE_PAD/fifo"
case $mode in
    # Lines which are still in the pipe when it is stopped.
    parting) trap 'printf "press a\npress right\npress y\npress guide\n"; note "stop $$"; exit 0' TERM ;;
    stubborn) trap '' TERM ;;
    *) trap 'note "stop $$"; exit 0' TERM ;;
esac
# What was written while nobody listened is gone, as with a pad.
while IFS= read -r -t 0.05 -u 3 _; do :; done
note "start $$ ${EPOCHREALTIME/[.,]/}"
case $mode in
    crash) exit 3 ;;
    hang) exec sleep 60 ;;
    flood)
        echo ready
        exec yes 'press right'
        ;;
    endless)
        echo ready
        exec tr '\0' x </dev/zero
        ;;
esac
echo "connected 1"
echo ready
# Without a time limit, which could cut a line in two. The traps run all the
# same.
while IFS= read -r -u 3 line; do
    printf '%s\n' "$line"
    note "sent $line"
done
PAD
chmod +x "$GAMESNACK_PAD"

# pad_mode NAME: of the helpers started from now on.
pad_mode() {
    printf '%s\n' "$1" >"$FAKE_PAD/mode"
}
pad_mode plain

game() {
    jq -nc --arg id "$1" --arg title "$2" --argjson last "$3" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $last, launch: ["true"]}'
}
{
    game steam:one "Anchor Point" 900
    game steam:two "Boulder" 800
    game lutris:three "Cobalt Road" 700
    game lutris:four "Dune Orchard" 600
    game manual:five "Echo Gate" 500
    game manual:six "Fjord" 400
} | jq -cs . >"$XDG_CACHE_HOME/gamesnack/library.json"

starts() {
    lines "$pad_events" "start "
}

# The process of the latest helper.
helper_pid() {
    grep '^start ' "$pad_events" | tail -n 1 | cut -d' ' -f2
}

gone() {
    ! kill -0 "$1" 2>/dev/null
}

no_helper() {
    ! pgrep -f "$work/pad" >/dev/null
}

# pad_is JQ-FILTER: of what GameSnack says about its helper.
pad_is() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

expect_pad() {
    local deadline=$((SECONDS + 10))
    until pad_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(debug pad) $(tail -n 5 "$pad_events")"
        sleep 0.02
    done
}

# A helper is listening.
listening() {
    expect_pad "the helper" '.running and .ready'
}

# And a button would act.
acting() {
    expect_pad "a pad that acts" '.ready and .mayAct'
}

# No helper, and none wanted.
stopped() {
    expect_pad "the gate to close" '(.gate or .running) | not'
    wait_for "the helper to end" no_helper
}

send() {
    printf '%s\n' "$@" >&8
}

seen() {
    debug pad | grep -m1 '^{' | jq .seen
}

seen_is() {
    pad_is ".seen == $1"
}

# deliver LINE...: button lines, and waits until GameSnack has read them all.
deliver() {
    local before
    before=$(seen)
    send "$@"
    local deadline=$((SECONDS + 10))
    until seen_is $((before + $#)); do
        ((SECONDS < deadline)) ||
            die "$# lines ($1) not read, from line ${BASH_LINENO[*]}, seen $before: $(debug pad) $(debug ui) $(tail -n 8 "$pad_events")"
        sleep 0.02
    done
}

# tap KEY...: each pressed and released.
tap() {
    local key
    for key in "$@"; do
        deliver "press $key" "release $key"
    done
}

every=()
quiet=() # all but guide and start, which may ask for navigation mode
for key in up down left right a b x y lb rb start back guide; do
    every+=("press $key" "repeat $key" "release $key")
    [[ $key == @(start|guide) ]] || quiet+=("press $key" "repeat $key" "release $key")
done

# Everything a button could change.
snapshot() {
    printf '%s %s %s %s %s\n' \
        "$(debug ui | grep -m1 '^{' | jq -c 'del(.pageSize)')" \
        "$(debug view | grep -m1 '^{' | jq -c '{category, selectedId, favorites, hidden}')" \
        "$(debug pad | grep -m1 '^{' | jq -c .active)" \
        "$(lines "$log" "gamesnack: activate ")" "$(lines "$log" "gamesnack: nav o")"
}

# untouched DESCRIPTION [LINE...]: the lines, or all buttons, and nothing comes
# of them, also not a little later.
untouched() {
    local what=$1 before after
    shift
    (($#)) || set -- "${every[@]}"
    before=$(snapshot)
    deliver "$@"
    sleep 0.4
    after=$(snapshot)
    [[ $after == "$before" ]] || die "$what: a button did something: $before -> $after"
}

activations() {
    lines "$log" "gamesnack: activate "
}

pick() {
    local index
    index=$(debug view | grep -m1 '^{' | jq --arg id "$1" '.ids | index($id)')
    [[ $index == [0-9]* ]] || die "$1 is not listed: $(debug view)"
    debug select "$index" >/dev/null
    expect_view "picked $1" ".selectedId == \"$1\""
}

# The id at that place of the list.
id_at() {
    debug view | grep -m1 '^{' | jq -r ".ids[$1]"
}

keyboards() {
    lines "$log" "nav has the keyboard"
}

came_on() {
    wait_for "automatic mode to get the keyboard" more_than "$1" "$log" "nav has the keyboard"
}

# renew MODE: a new helper in that mode, by way of a window.
renew() {
    local seen_keys
    pad_mode "$1"
    start_probe
    stopped
    seen_keys=$(keyboards)
    stop_probe
    came_on "$seen_keys"
    acting
}

# The launch is over and navigation mode is back.
launch_over() {
    expect_ui "the end of a launch" '.launching == "" and .nav'
    pad_mode plain
    acting
}

start
wait_for "the surface" surface_up
came_on 0
acting
expect_pad "one pad" '.count == 1 and (.active | not)'
(($(starts) == 1)) || die "one helper expected"

# The covers.
pick steam:one
tap right
expect_view "right" ".selectedId == \"$(id_at 1)\""
expect_pad "the pad was used" '.active'
tap left left
expect_view "left, stopping at the first" '.selected == 0'
press Right
expect_pad "a key was used" '.active | not'
tap left
tap down
expect_view "down" '.category == "recent"'
tap up
expect_view "up" '.category == "all"'
tap rb
expect_view "rb" '.category == "recent"'
tap lb
expect_view "lb" '.category == "all"'
tap lb
expect_view "lb, round" '.category == "source:manual"'
tap rb
expect_view "rb, round" '.category == "all"'
pick steam:two
tap y
expect_view "y" '.favorites == ["steam:two"]'
tap y
expect_view "y again" '.favorites == []'
untouched "nothing is assigned to these" "press back" "release back" \
    "press guide" "release guide" "press b" "release b"
expect_ui "b leaves automatic mode on" '.nav'

# Repeat: only directions, and only while the press that began it has acted.
pick steam:one
deliver "press right" "repeat right" "repeat right"
expect_view "repeat" '.selected == 3'
deliver "release right" "repeat right"
expect_view "no repeat after the release" '.selected == 3'
deliver "repeat left"
expect_view "no repeat without a press" '.selected == 3'
untouched "a repeat of other buttons" "repeat a" "repeat b" "repeat x" "repeat y" "repeat lb" "repeat rb"
tap left
expect_view "and on" '.selected == 2'

# Lines which mean nothing, and the pads that come and go.
send "hello" "press z" "press right extra" " press right" "PRESS right" "press" "release" "connected x" ""
tap right
expect_view "unknown lines are ignored" '.selected == 3'
send "connected 2"
expect_pad "two pads" '.count == 2'
send "disconnected 1"
expect_pad "one pad" '.count == 1 and .active'
send "disconnected 0"
expect_pad "none" '.count == 0 and (.active | not)'
send "connected 1"
expect_pad "one again" '.count == 1'

# A pointer that moves takes over from the pad.
read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
tap left
expect_pad "the pad" '.active'
read -r x y < <(debug report | grep -m1 '^{' | jq -r '.cards[1].hit | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
"$work/vpointer" "$width" "$height" move "$x" "$y" move $((x + 3)) "$y"
expect_pad "the pointer" '.active | not'
# Away, so that no hover moves the selection below.
"$work/vpointer" "$width" "$height" move 2 2

# The facts.
pick steam:one
tap x
expect_ui "x opens" '.details and .nav'
tap right
expect_view "right with the facts" ".selectedId == \"$(id_at 1)\""
tap left down
expect_view "down with the facts" '.category == "recent"'
tap up rb
expect_view "rb with the facts" '.category == "recent"'
tap lb
expect_ui "still open" '.details'
untouched "nothing with the facts" "press back" "release back" "press guide" "release guide"
pick steam:one
tap y
expect_view "y with the facts" '.favorites == ["steam:one"]'
tap y
tap x
expect_ui "x closes" '(.details | not) and .nav'
tap x
expect_ui "open again" '.details'
tap b
expect_ui "b closes" '(.details | not) and .nav'

# A plays, from the facts, and not twice. The helper goes, and what it still has
# to say does nothing.
renew parting
pick steam:one
tap x
seen_starts=$(starts)
send "press a"
wait_for "the launch" logged "gamesnack: launch steam:one"
nav_ended activated
pad_mode plain
stopped
(($(activations) == 1)) || die "a launch: expected one activation"
sleep 0.4
(($(activations) == 1)) || die "a launch: a line from the pipe acted"
status_is '.nav | not' || die "a launch: a line from the pipe turned the mode on"
view_is '.selectedId == "steam:one" and .favorites == []' || die "a launch: a line from the pipe acted: $(debug view)"
(($(starts) == seen_starts)) || die "a launch: a helper was started during it"
launch_over

# A plays from the covers, on the press.
pick steam:two
send "press a" "release a" "press a" "release a"
wait_for "the launch" logged "gamesnack: launch steam:two"
nav_ended activated
(($(activations) == 2)) || die "A twice at once: expected one activation"
stopped
launch_over

# Start opens the settings page, over whatever is there, and while it is open no
# button does anything to the shelf.
page_is() {
    pad_is true && status_is ".settings == $1"
}
# What a button could change on the shelf.
shelf() {
    printf '%s %s %s\n' \
        "$(debug ui | grep -m1 '^{' | jq -c '{searching, search, details, undoable, launching}')" \
        "$(debug view | grep -m1 '^{' | jq -c '{category, selectedId, favorites, hidden}')" \
        "$(activations)"
}
# behind DESCRIPTION: Start, every button but those which leave the page or
# change what it stands on, and Start again.
behind() {
    local what=$1 before
    before=$(shelf)
    tap start
    wait_for "the page ($what)" page_is true
    acting
    # On the tabs: left and right, LB and RB step through the sections.
    tap up left right lb rb rb lb
    deliver "press right" "repeat right" "release right" "press left" "repeat left" "release left"
    # On a row, where X has nothing to undo and Y nothing to do.
    tap down x y back guide
    deliver "repeat a" "repeat x" "repeat y" "repeat start" "repeat b"
    # A list of its own, and B out of it again.
    tap a x y down up b
    sleep 0.4
    status_is '.nav and .settings' || die "$what: the page did not stay: $("$cli" status)"
    [[ $(shelf) == "$before" ]] || die "$what: something happened behind the page: $(shelf), was $before"
    tap start
    wait_for "the page to close ($what)" page_is false
    [[ $(shelf) == "$before" ]] || die "$what: not as before: $(shelf), was $before"
    status_is '.nav' || die "$what: closing the page ended navigation mode"
}
pick steam:two
behind "the covers"
tap x
expect_ui "the facts" '.details'
behind "the facts"
# B closes the page, not the facts below it.
tap start
wait_for "the page" page_is true
tap b
wait_for "B closes the page" page_is false
expect_ui "the facts are still there" '.details'
tap b
expect_ui "closed" '(.details | not) and .nav'

# The search field: directions choose among the results, A keeps them, B closes,
# the others do nothing.
field() {
    pick steam:one
    press slash
    enter "rd"
    expect_view "the results" '.search == "rd" and .ids == ["lutris:four","manual:six"]'
    expect_ui "the field" '.searching'
    acting
}
field
tap right
expect_view "right in the field" '.selectedId == "manual:six"'
tap left
expect_view "left in the field" '.selectedId == "lutris:four"'
tap down
expect_view "down in the field" '.selectedId == "manual:six"'
tap up
expect_view "up in the field" '.selectedId == "lutris:four"'
untouched "not in the field" "press lb" "release lb" "press rb" "release rb" "press x" "release x" \
    "press y" "release y" "press guide" "release guide" "press back" "release back"
behind "the field"
expect_ui "the field is as it was" '.searching and .search == "rd"'
tap a
expect_ui "a keeps the results" '(.searching | not) and .search == "rd" and .nav'
sleep 0.3
(($(activations) == 2)) || die "A in the field started a game"
behind "the results"

# The results.
tap right
expect_view "right in the results" '.selectedId == "manual:six"'
tap left
expect_view "left in the results" '.selectedId == "lutris:four"'
tap y
expect_view "y in the results" '.favorites == ["lutris:four"]'
tap y
untouched "nothing in the results" "press back" "release back" "press guide" "release guide"
tap right
tap x
expect_ui "details in the results" '.details'
tap b
expect_ui "b closes the panel first" '(.details | not) and .search == "rd"'
tap b
expect_ui "then the results" '.search == "" and .nav'
field
tap b
expect_ui "b closes the field" '(.searching | not) and .search == "" and .nav'
field
tap a down
expect_view "down ends the results" '.search == "" and .category != "all"'
tap up
for key in up lb rb; do
    debug setCategory all >/dev/null
    field
    tap a "$key"
    expect_view "$key ends the results" '.search == "" and .category != "all"'
done
debug setCategory all >/dev/null
field
tap a
send "press a"
wait_for "the launch" logged "gamesnack: launch lutris:four"
nav_ended activated
(($(activations) == 3)) || die "A in the results: expected one activation"
stopped
launch_over

# Escape or "nav off" hold the mode off: only guide and start bring it back, and
# the button is used up.
pick "$(id_at 0)"
press Escape
nav_ended escape
listening
untouched "held off" "${quiet[@]}"
for key in guide start; do
    before=$(snapshot)
    selected=$(status_is true && "$cli" status | jq .selected)
    seen_keys=$(keyboards)
    deliver "press $key" "press right" "release $key" "release right"
    came_on "$seen_keys"
    status_is ".nav and .selected == $selected" || die "$key did more than ask: $("$cli" status)"
    key_surface_up || die "$key: not a session asked for"
    acting
    # Start asks for the page as well.
    if [[ $key == start ]]; then
        status_is '.settings' || die "start: no page"
        tap b
        wait_for "B closes the page" status_is '.nav and (.settings | not)'
    else
        status_is '.settings | not' || die "guide: the page opened"
    fi
    tap right
    wait_for "the pad in it" status_is ".selected == $((selected + 1))"
    # Such a session B ends, after the panel.
    tap x b
    expect_ui "b closes the panel first" '(.details | not) and .nav'
    send "press b"
    nav_ended escape
    listening
    sleep 0.4
    status_is '.nav | not' || die "B: the mode came back by itself"
done
expect 0 "" nav off
untouched "after nav off" "${quiet[@]}"
seen_keys=$(keyboards)
send "press guide"
came_on "$seen_keys"
expect 0 "" nav off

# A window: no helper. Closing it brings both back.
pad_mode plain
seen_keys=$(keyboards)
start_probe
stopped
stop_probe
came_on "$seen_keys"
acting
pick "$(id_at 0)"
start_probe
stopped
# Navigation mode asked for over the window: the pad works there.
nav_on
acting
tap right
expect_view "over a window" ".selectedId == \"$(id_at 1)\""
send "press b"
nav_ended escape
stopped
# A helper which does not listen to TERM, and goes on talking: nothing it says
# gets through, and it is killed.
pad_mode stubborn
seen_keys=$(keyboards)
stop_probe
came_on "$seen_keys"
acting
pick steam:one
deaf=$(helper_pid)
before=$(activations)
start_probe
expect_pad "the gate to close" '(.gate or .running) | not'
selected=$("$cli" status | jq .selected)
pad_mode plain
send "press a" "press right" "press y" "press guide"
wait_for "the deaf helper to have said it" grep -qxF "sent press guide" "$pad_events"
sleep 0.4
(($(activations) == before)) || die "a window: a press started a game"
status_is "(.nav | not) and .selected == $selected" || die "a window: a press did something"
view_is '.favorites == []' || die "a window: a press marked a favorite"
wait_for "the deaf helper to be killed" gone "$deaf"
types pad
no_helper || die "a window: a helper runs"

# The configured output is gone: no helper.
stop_probe
acting
renew parting
before=$(activations)
pad_mode plain
printf '{"output":"NOPE-1"}\n' >"$settings"
nav_ended "output gone"
wait_for "the surface to go away" no_surface
wait_for "the helper to end" no_helper
seen_starts=$(starts)
send "press a" "press guide"
sleep 0.6
(($(starts) == seen_starts && $(activations) == before)) || die "no output: the pad did something"
status_is '.nav | not' || die "no output: navigation mode"
seen_keys=$(keyboards)
printf '{"output":"winit"}\n' >"$settings"
wait_for "the surface" surface_up
came_on "$seen_keys"
acting
(($(activations) == before)) || die "output back: something late"

# Another surface holds the keyboard.
mkdir "$work/popup"
cat >"$work/popup/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        implicitWidth: 200
        implicitHeight: 100
        color: "#404040"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-popup"
        WlrLayershell.keyboardFocus: Quickshell.env("POPUP_FOCUS") === "exclusive"
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

        Item {
            anchors.fill: parent
            focus: true
            readonly property bool focused: Window.active
            onFocusedChanged: if (focused) console.info("popup: has the keyboard")
        }
    }
}
QML
popup() {
    : >"$popup_log"
    POPUP_FOCUS=$1 qs --path "$work/popup" >>"$popup_log" 2>&1 </dev/null &
    popup_pid=$!
    pids+=("$popup_pid")
    wait_for "the popup to get the keyboard" grep -qF "popup: has the keyboard" "$popup_log"
}
close_popup() {
    kill "$popup_pid"
    wait "$popup_pid" || true
}

pick steam:one
for focus in exclusive on-demand; do
    popup "$focus"
    expect_pad "$focus popup: no keyboard" '(.keyboard | not) and .running'
    untouched "$focus popup"
    deliver "press right"
    seen_keys=$(keyboards)
    close_popup
    came_on "$seen_keys"
    acting
    # Held from before: it does not start to repeat now.
    untouched "$focus popup closed" "repeat right" "release right"
done
# Held off, with a popup over the empty desktop: asking is not heard, and it
# stays held off.
expect 0 "" nav off
popup exclusive
listening
complaints=$(lines "$log" "nav: no keyboard focus")
send "press guide"
wait_for "the request to fail" more_than "$complaints" "$log" "nav: no keyboard focus"
nav_ended "no focus"
close_popup
sleep 0.5
status_is '.nav | not' || die "an unheard request lifted the hold"
# Over a window, not even that: a surface holds the keyboard.
start_probe
stopped
popup exclusive
listening
untouched "a popup over a window"
close_popup
stop_probe

# The lock screen: a real session lock, without a password.
lock() {
    : >"$lock_log"
    qs --path "$root/tests/shell/lock" >>"$lock_log" 2>&1 </dev/null &
    lock_pid=$!
    pids+=("$lock_pid")
    wait_for "the lock" grep -qF "lock: locked" "$lock_log"
    expect_pad "the keyboard to be taken" '.keyboard | not'
}
unlock() {
    qs ipc --path "$root/tests/shell/lock" call lock unlock >/dev/null
    wait_for "the unlock" grep -qF "lock: unlocked" "$lock_log"
    kill "$lock_pid"
    wait "$lock_pid" || true
}

wait_for "automatic mode" status_is '.nav'
acting
pick steam:one
# With automatic mode on, then with the field open.
for state in covers field; do
    [[ $state == covers ]] || field
    lock
    listening
    untouched "locked ($state)"
    deliver "press right"
    before=$(snapshot)
    seen_keys=$(keyboards)
    unlock
    came_on "$seen_keys"
    acting
    sleep 0.5
    [[ $(snapshot) == "$before" ]] || die "unlocked ($state): something arrived late: $(snapshot)"
    untouched "unlocked, a button held from before ($state)" "repeat right" "release right"
    tap right
    expect_pad "and the pad works" '.active'
done
press Escape
expect_ui "the field closed" '(.searching | not) and .nav'

# With a window: nothing, not even asking.
start_probe
stopped
lock
listening
untouched "locked over a window"
unlock
wait_for "the window to have the focus" probe_focused
stopped
status_is '.nav | not' || die "unlocked over a window: navigation mode"
stop_probe

# Held off on an empty desktop: asking is the most that a press does, and nothing
# comes of it.
wait_for "automatic mode" status_is '.nav'
expect 0 "" nav off
lock
listening
untouched "locked, held off" "${quiet[@]}"
before=$(activations)
complaints=$(lines "$log" "nav: no keyboard focus")
send "press guide" "press a" "press right"
wait_for "the request to fail" more_than "$complaints" "$log" "nav: no keyboard focus"
nav_ended "no focus"
unlock
sleep 0.6
status_is '.nav | not' || die "a press on the lock screen turned navigation mode on"
(($(activations) == before)) || die "a press on the lock screen started a game"

# The overview: niri has the keyboard.
seen_keys=$(keyboards)
start_probe
stop_probe
came_on "$seen_keys"
acting
niri msg action toggle-overview
expect_pad "the overview" '.keyboard | not'
untouched "the overview"
niri msg action toggle-overview

# A window opens while A is being pressed. The presses start when niri reports
# the window, which is when GameSnack learns of it too.
acting
before=$(activations)
burst=()
for _ in {1..10}; do
    burst+=("press a" "release a")
done
for round in {1..20}; do
    acting
    exec {stream}< <(exec niri msg --json event-stream)
    stream_pid=$!
    pids+=("$stream_pid")
    : >"$probe_log"
    qs --path "$root/tests/shell/probe" >>"$probe_log" 2>&1 </dev/null &
    probe_pid=$!
    pids+=("$probe_pid")
    while IFS= read -r -t 10 -u "$stream" event && [[ $event != '{"WindowOpenedOrChanged":'* ]]; do :; done
    send "${burst[@]}"
    [[ $event == '{"WindowOpenedOrChanged":'* ]] || die "burst $round: no window"
    exec {stream}<&-
    kill "$stream_pid" 2>/dev/null || true
    stopped
    sleep 0.2
    (($(activations) == before)) || die "burst $round: a press around a new window started a game"
    seen_keys=$(keyboards)
    kill "$probe_pid"
    wait "$probe_pid" || true
    wait_for "the probe to close" probe_gone
    came_on "$seen_keys"
done

# Stopping GameSnack leaves no helper behind, however it ends.
listening
stop
wait_for "no helper after a stop" no_helper
start
wait_for "the surface" surface_up
listening
kill -KILL "$app"
wait "$app" || true
wait_for "no helper after a kill" no_helper
start
wait_for "the surface" surface_up
listening
log_clean "gamesnack: nav: no keyboard focus"
stop

# No frames and hardly any CPU while a helper runs and its pad is left alone.
: >"$log"
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "automatic mode" status_is '.nav'
acting
sleep 1
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
ticks() {
    awk '{ sub(/.*\) /, ""); print $12 + $13 }' "/proc/$app/stat"
}
(($(frames) > 0)) || die "no frames were counted at all"
drawn=$(frames)
used=$(ticks)
sleep 5
drawn=$(($(frames) - drawn))
used=$((($(ticks) - used) * 1000 / $(getconf CLK_TCK)))
((drawn == 0)) || die "$drawn frames drawn while idle"
((used <= 30)) || die "$used ms of CPU used in 5 s while idle"
stop

# Fails, and fails again, in every way: one line, longer and longer waits, and
# nothing else suffers.
controller_lines() {
    lines "$log" "gamesnack: controller:"
}
started_times() {
    (($(starts) >= $1))
}
for mode in crash flood endless hang; do
    : >"$log"
    : >"$pad_events"
    pad_mode "$mode"
    GAMESNACK_PAD_READY_MS=500 start
    wait_for "the surface" surface_up
    wait_for "three attempts ($mode)" started_times 3
    mapfile -t at < <(grep '^start ' "$pad_events" | cut -d' ' -f3)
    ((at[1] - at[0] >= 900000 && at[2] - at[1] >= 1900000)) ||
        die "$mode: started again too soon: $((at[1] - at[0])) $((at[2] - at[1])) µs"
    (($(controller_lines) == 1)) || die "$mode: expected one line, got $(controller_lines)"
    (($(starts) == 3)) || die "$mode: $(starts) starts"
    wait_for "the last to end ($mode)" gone "$(helper_pid)"
    status_is '.games == 6' || die "$mode: GameSnack does not answer"
    wait_for "automatic mode ($mode)" status_is '.nav'
    press End
    wait_for "the keyboard still works ($mode)" status_is '.selected == 5'
    # The next one is fine, and is used.
    pad_mode plain
    listening
    acting
    tap left
    wait_for "the pad works again ($mode)" status_is '.selected == 4'
    case $mode in
        crash) logged "gamesnack-pad ended (status 3)" || die "crash: no reason" ;;
        flood | endless) logged "gamesnack-pad says too much" || die "$mode: no reason" ;;
        hang) logged "gamesnack-pad did not get ready" || die "hang: no reason" ;;
    esac
    stop
    wait_for "no helper ($mode)" no_helper
    log_clean "gamesnack: controller:"
done

# No helper at all, or one that cannot be run: one line, and no more attempts.
: >"$work/no-exec"
for missing in "$work/absent" "$work/no-exec"; do
    : >"$log"
    GAMESNACK_PAD=$missing start
    wait_for "the surface" surface_up
    wait_for "the line about it" logged "gamesnack: no controller support: cannot run $missing"
    expect_pad "given up" '.unavailable and (.running | not) and .count == 0'
    seen_keys=$(keyboards)
    start_probe
    stop_probe
    came_on "$seen_keys"
    sleep 0.5
    (($(lines "$log" "no controller support") == 1)) || die "$missing: expected one line"
    (($(controller_lines) == 0)) || die "$missing: treated as a crash"
    log_clean
    stop
done

# Niri's event stream is lost: no helper, though keys still work.
mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
[[ $* != "msg --json event-stream" || ! -e $FAKE_DIR/broken ]] || exit 1
exec "$REAL_NIRI" "$@"
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake REAL_NIRI
REAL_NIRI=$(command -v niri)
: >"$log"
pad_mode parting
app_path=$work/fake:$PATH
start
wait_for "the surface" surface_up
came_on 0
acting
pad_mode plain
pick "$(id_at 0)"
before=$(activations)
touch "$work/fake/broken"
kill "$(pgrep -P "$app" -f "msg --json event-stream")"
nav_ended "desktop left"
stopped
nav_on
seen_starts=$(starts)
send "press a" "press right"
press Right
wait_for "the keyboard without the stream" status_is '.selected == 1'
sleep 0.6
(($(starts) == seen_starts && $(activations) == before)) || die "no stream: the pad did something"
status_is '.selected == 1' || die "no stream: the pad moved"
pad_is '(.gate or .mayAct or .running) | not' || die "no stream: $(debug pad)"
rm "$work/fake/broken"
acting
tap right
wait_for "the stream is back" status_is '.selected == 2'
log_clean "gamesnack: no event stream from niri"
stop

# Two outputs, and windows that come at the worst moment, as told by a fake niri.
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
if [[ $* == "msg --json event-stream" ]]; then
    exec tail -n +1 -s 0.05 -f "$FAKE_DIR/events"
fi
printf '%s\n' "$*" >>"$FAKE_DIR/calls"
[[ $* != "msg --json focused-output" ]] || echo '{"name":"OTHER-1"}'
FAKE
events=$work/fake/events
calls=$work/fake/calls
: >"$calls"
initial() {
    printf '{"WorkspacesChanged":{"workspaces":[{"id":1,"output":"winit","is_active":true,"is_focused":%s},{"id":2,"output":"OTHER-1","is_active":true,"is_focused":%s}]}}\n' \
        "$([[ $1 == 1 ]] && echo true || echo false)" "$([[ $1 == 2 ]] && echo true || echo false)" >"$events"
    echo '{"WindowsChanged":{"windows":[]}}' >>"$events"
}
activate() {
    printf '{"WorkspaceActivated":{"id":%s,"focused":true}}\n' "$1" >>"$events"
}
opened() {
    printf '{"WindowOpenedOrChanged":{"window":{"id":%s,"workspace_id":%s,"is_focused":true,"is_floating":false}}}\n' \
        "$1" "$2" >>"$events"
}
closed() {
    printf '{"WindowClosed":{"id":%s}}\n' "$1" >>"$events"
}
initial 2
: >"$log"
pad_mode plain
# Long, so that what is told here surely arrives first.
GAMESNACK_PAD_CONFIRM_MS=600 start
wait_for "the surface" surface_up
listening
# On the other output's empty desktop nothing but guide and start does anything,
# and nothing is asked of niri.
untouched "the other output" "${quiet[@]}"
[[ ! -s $calls ]] || die "the other output: niri was asked: $(<"$calls")"
status_is '.nav | not' || die "the other output: navigation mode"
send "press guide"
wait_for "the move" grep -qxF "msg action focus-monitor winit" "$calls"
acting
status_is '.nav' || die "guide from the other output"
expect 0 "" nav off
# A window there: no helper.
opened 7 2
stopped
closed 7
listening

# A window which GameSnack hears of just after the press.
activate 1
wait_for "automatic mode" status_is '.nav'
acting
before=$(activations)
deliver "press a"
opened 8 1
stopped
sleep 0.9
(($(activations) == before)) || die "A just before a window started a game"
closed 8
acting
# The same without a window starts it.
send "press a"
wait_for "the game to start" more_than "$before" "$log" "gamesnack: activate "
expect_ui "the end of the launch" '.launching == "" and .nav'
# And for guide.
expect 0 "" nav off
listening
on=$(lines "$log" "gamesnack: nav on")
deliver "press guide"
opened 9 1
stopped
sleep 0.9
(($(lines "$log" "gamesnack: nav on") == on)) || die "guide just before a window turned the mode on"
closed 9
wait_for "automatic mode" status_is '.nav'
acting

# Windows opening and closing in series start no helpers.
seen_starts=$(starts)
for id in {20..59}; do
    opened "$id" 1
    closed "$id"
done
opened 60 1
stopped
(($(starts) <= seen_starts + 1)) || die "a storm of windows: $(($(starts) - seen_starts)) helpers"
closed 60
listening
log_clean
stop
wait_for "no helper at the end" no_helper

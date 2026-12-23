#!/usr/bin/env bash
# Navigation mode turning itself on and off with the desktop of GameSnack's
# output, inside a nested niri. That has one output, so the two-output cases use
# a fake "niri" in GameSnack's PATH. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep"
enter_nested "$@"

popup_log=$work/popup.log
: >"$popup_log"

# setting VALUE: the autoNavigation setting, for the nested output.
setting() {
    printf '{"output":"winit","autoNavigation":%s}\n' "$1" >"$settings"
}

# The key surface of automatic mode, and only of it, asks for exclusive focus.
auto_surface_up() {
    [[ $(layers gamesnack-keys) == '[{"namespace":"gamesnack-keys","output":"winit","layer":"Bottom","keyboard_interactivity":"Exclusive"}]' ]]
}

keyboards() {
    lines "$log" "nav has the keyboard"
}

# came_on SEEN: automatic mode has got the keyboard once more than SEEN times.
came_on() {
    wait_for "automatic mode to get the keyboard" more_than "$1" "$log" "nav has the keyboard"
    status_is '.nav' || die "automatic mode is not on"
    auto_surface_up || die "not the key surface of automatic mode"
}

# stays_off WHAT: nothing turns navigation mode on within several debounce times.
stays_off() {
    local end=$((${EPOCHREALTIME/[.,]/} + 500000))
    while ((${EPOCHREALTIME/[.,]/} < end)); do
        status_is '.nav | not' || die "$1: navigation mode came on"
        sleep 0.02
    done
    no_key_surface || die "$1: a key surface"
}

keys_work() {
    local seen
    seen=$("$cli" status | jq .selected)
    if ((seen < 4)); then
        press Right
        wait_for "Right" status_is ".selected == $((seen + 1))"
    else
        press Left
        wait_for "Left" status_is ".selected == $((seen - 1))"
    fi
}

# open: a window, which ends automatic mode and gets the typing.
open() {
    local seen
    seen=$("$cli" status | jq .selected)
    start_probe
    nav_ended "desktop left"
    types hi
    press Right
    typed+="<Right>"
    wait_for "Right to reach the window" probe_has "$typed"
    status_is ".selected == $seen" || die "a key for the window reached GameSnack"
}

# close: that window, after which the mode is back.
close() {
    local before
    before=$(keyboards)
    stop_probe
    came_on "$before"
}

# to_empty and to_window ACTION...: a niri action, and the mode that follows.
to_empty() {
    local before
    before=$(keyboards)
    niri msg action "$@"
    came_on "$before"
    keys_work
}

to_window() {
    niri msg action "$@"
    nav_ended "desktop left"
}

# popup FOCUS: a layer surface of another process on top which takes the keys.
popup() {
    : >"$popup_log"
    POPUP_FOCUS=$1 qs --path "$work/popup" >>"$popup_log" 2>&1 </dev/null &
    popup_pid=$!
    pids+=("$popup_pid")
    wait_for "the popup to get the keyboard" grep -qF "popup: has the keyboard" "$popup_log"
}

popup_gets_the_keys() {
    local seen
    seen=$("$cli" status | jq .selected)
    press Right
    wait_for "the popup to get Right" grep -qF "popup: key 16777236" "$popup_log"
    status_is ".selected == $seen" || die "a key for the popup reached GameSnack"
}

close_popup() {
    local before
    before=$(keyboards)
    kill "$popup_pid"
    wait "$popup_pid" || true
    came_on "$before"
    keys_work
}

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
            Keys.onPressed: event => console.info("popup: key " + event.key)
            readonly property bool focused: Window.active
            onFocusedChanged: if (focused) console.info("popup: has the keyboard")
        }
    }
}
QML

# On at start-up on an empty desktop.
printf '{"output":"winit"}\n' >"$settings"
start
wait_for "the surface" surface_up
came_on 0
surface_up || die "the visible surface changed"
keys_work
press Left
wait_for "the first entry" status_is '.selected == 0'
no_windows "automatic mode"

# A window ends it and gets the keys; closing it brings the mode back.
open
close
keys_work

# Workspaces, with a window on the first one.
open
to_empty focus-workspace-down
to_window focus-workspace-up
wait_for "the window to have the focus" probe_focused
types a
# Floating windows are windows.
niri msg action toggle-window-floating
to_empty focus-workspace-down
to_window focus-workspace-up
# Moved away, then followed.
to_empty move-window-to-workspace-down --focus false
to_window focus-workspace-down
# niri removes empty workspaces, but there is always one below the last window.
to_empty focus-workspace-down
to_window focus-workspace-up
close
keys_work

# Ten quick openings and closings.
for _ in {1..10}; do
    : >"$probe_log"
    qs --path "$root/tests/shell/probe" >>"$probe_log" 2>&1 </dev/null &
    probe_pid=$!
    pids+=("$probe_pid")
    wait_for "a window" probe_window >/dev/null
    kill "$probe_pid"
    wait "$probe_pid" || true
    wait_for "the window to close" probe_gone
done
wait_for "automatic mode after quick openings" status_is '.nav'
wait_for "its key surface" auto_surface_up
keys_work
no_windows "after quick openings"

# Escape keeps it off until the desktop has been left.
press Escape
nav_ended escape
stays_off "after Escape"
before=$(keyboards)
start_probe
close
(($(keyboards) == before + 1)) || die "expected the keyboard once"
keys_work

# So does "nav off"; "nav" turns it on again.
expect 0 "" nav off
nav_ended command
stays_off "after nav off"
nav_on
key_surface_up || die "nav did not make an ordinary session"
keys_work
press Escape
nav_ended escape
stays_off "after Escape in a session asked for"
# While the desktop is in use, "nav off" holds nothing.
start_probe
expect 0 "" nav off
close

# A launch ends it. Without a window it is back after some seconds.
press Return
nav_ended activated
stays_off "after a launch"
launched=$SECONDS
until status_is '.nav'; do
    ((SECONDS < launched + 15)) || die "not back after a launch without a window"
    sleep 0.1
done
((SECONDS - launched >= 8)) || die "back too soon after a launch"
wait_for "its key surface" auto_surface_up
# With a window, it is back when the window is closed.
press Return
nav_ended activated
start_probe
close

# Surfaces of others have the keys while they are there, and no longer.
for focus in exclusive on-demand; do
    popup "$focus"
    popup_gets_the_keys
    status_is '.nav' || die "$focus popup: navigation mode ended"
    auto_surface_up || die "$focus popup: the key surface is gone"
    close_popup
done

# The overview: niri has the keys, and nothing happens meanwhile.
press Right
wait_for "not the first entry" status_is '.selected > 0'
seen=$("$cli" status | jq .selected)
logged_lines=$(wc -l <"$log")
before=$(keyboards)
niri msg action toggle-overview
press Right
niri msg action toggle-overview
came_on "$before"
press Left
# Keys arrive in order: had Right reached GameSnack, Left would only undo it.
wait_for "Left after the overview" status_is ".selected == $((seen - 1))"
(($(wc -l <"$log") - logged_lines <= 1)) || die "the overview filled the log"

# A session asked for, ended by a popup: automatic mode takes over.
expect 0 "" nav off
nav_ended command
nav_on
popup exclusive
wait_for "automatic mode" auto_surface_up
logged "nav off: focus lost" || die "the session asked for did not end"
popup_gets_the_keys
close_popup

# The setting, changed while running.
setting false
nav_ended setting
stays_off "setting off"
start_probe
stop_probe
stays_off "setting off, desktop left and back"
nav_on
key_surface_up || die "setting off: not an ordinary session"
press Escape
nav_ended escape
before=$(keyboards)
setting true
came_on "$before"

# A value that is neither: the defaults, of which the output is not there.
setting '"yes"'
wait_for "the complaint" logged 'has an "autoNavigation" that is not true or false, using defaults'
wait_for "the defaults" status_is '.output == "DP-2" and (.nav | not)'
wait_for "no key surface" no_key_surface
(($(lines "$log" 'has an "autoNavigation"') == 1)) || die "expected one line about the setting"
before=$(keyboards)
setting true
came_on "$before"
no_windows "before the restarts"
stop

# Off at start-up, by the setting or a window.
setting false
start
wait_for "the surface" surface_up
stays_off "started with the setting off"
stop
setting true
start_probe
start
wait_for "the surface" surface_up
stays_off "started with a window"
close

# The event stream ends and comes back.
outages() {
    lines "$log" "gamesnack: no event stream from niri"
}
stream_pid() {
    pgrep -P "$app" -f "msg --json event-stream"
}
(($(outages) == 0)) || die "an outage before any"
before=$(keyboards)
kill "$(stream_pid)"
nav_ended "desktop left"
came_on "$before"
keys_work
(($(outages) == 1)) || die "expected one line about the outage"
(($(lines "$log" "event stream is back") == 1)) || die "expected one line about the return"
stop

# Two outputs, as told by a fake niri.
mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
if [[ $* == "msg --json event-stream" ]]; then
    echo >>"$FAKE_DIR/streams"
    [[ ! -e $FAKE_DIR/broken ]] || exit 1
    exec tail -n +1 -s 0.05 -f "$FAKE_DIR/events"
fi
printf '%s\n' "$*" >>"$FAKE_DIR/calls"
[[ $* != "msg --json focused-output" ]] || echo '{"name":"OTHER-1"}'
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake
events=$work/fake/events
calls=$work/fake/calls
: >"$calls"
: >"$work/fake/streams"

# initial ID: the whole state, with that workspace focused. 1 is on the
# configured output, 2 on the other one.
initial() {
    printf '{"WorkspacesChanged":{"workspaces":[{"id":1,"output":"winit","is_active":true,"is_focused":%s},{"id":2,"output":"OTHER-1","is_active":true,"is_focused":%s}]}}\n' \
        "$([[ $1 == 1 ]] && echo true || echo false)" "$([[ $1 == 2 ]] && echo true || echo false)" >"$events"
    echo '{"WindowsChanged":{"windows":[]}}' >>"$events"
}
activate() {
    printf '{"WorkspaceActivated":{"id":%s,"focused":true}}\n' "$1"
}
opened() {
    printf '{"WindowOpenedOrChanged":{"window":{"id":%s,"workspace_id":%s,"is_focused":false,"is_floating":true}}}\n' "$1" "$2"
}
closed() {
    printf '{"WindowClosed":{"id":%s}}\n' "$1"
}

initial 2
app_path=$work/fake:$PATH
start
wait_for "the surface" surface_up
stays_off "the other output focused at start-up"
before=$(keyboards)
activate 1 >>"$events"
came_on "$before"
keys_work
activate 2 >>"$events"
nav_ended "desktop left"
stays_off "moved to the other output"
# There and back at once: not long enough.
on=$(lines "$log" "gamesnack: nav on")
printf '%s\n%s\n' "$(activate 1)" "$(activate 2)" >>"$events"
stays_off "passing through"
(($(lines "$log" "gamesnack: nav on") == on)) || die "passing through turned the mode on"
[[ ! -s $calls ]] || die "automatic mode asked niri for something: $(<"$calls")"

# Only windows on the configured output count.
before=$(keyboards)
activate 1 >>"$events"
came_on "$before"
opened 7 2 >>"$events"
keys_work
status_is '.nav' || die "a window on the other output ended the mode"
opened 8 1 >>"$events"
nav_ended "desktop left"
stays_off "a window on the configured output"
before=$(keyboards)
closed 8 >>"$events"
came_on "$before"
activate 2 >>"$events"
nav_ended "desktop left"
[[ ! -s $calls ]] || die "automatic mode asked niri for something: $(<"$calls")"

# "nav" from the other output still goes there, and niri reporting that move
# does not end the session.
nav_on
key_surface_up || die "not an ordinary session"
[[ $(<"$calls") == $'msg --json focused-output\nmsg action focus-monitor winit' ]] ||
    die "calls of nav: $(<"$calls")"
activate 1 >>"$events"
keys_work
status_is '.nav' || die "moving there ended the session"
key_surface_up || die "moving there changed the session"
press Escape
nav_ended escape
wait_for "the way back" grep -qxF "msg action focus-monitor OTHER-1" "$calls"
activate 2 >>"$events"
stays_off "back on the other output"

# The stream stays away: one line, fewer and fewer attempts, no automatic mode,
# and "nav" still works.
activate 1 >>"$events"
wait_for "automatic mode" status_is '.nav'
streams() {
    (($(wc -l <"$FAKE_DIR/streams") >= $1))
}
attempts=$(wc -l <"$FAKE_DIR/streams")
# The fake stream is the "tail" it turned into.
outages=$(outages)
touch "$FAKE_DIR/broken"
since=$SECONDS
kill "$(pgrep -P "$app" -x tail)"
nav_ended "desktop left"
wait_for "two more attempts" streams $((attempts + 2))
((SECONDS - since >= 2)) || die "attempts without backing off"
(($(outages) == outages + 1)) || die "expected one line about the outage"
stays_off "without a stream"
nav_on
keys_work
press Escape
nav_ended escape
initial 1
before=$(keyboards)
rm "$FAKE_DIR/broken"
came_on "$before"
(($(outages) == outages + 1)) || die "expected one line about the whole outage"
stop
wait_for "the surface to go away" no_surface

if grep -E '^ *(WARN|ERROR|CRITICAL|FATAL)' "$log" |
    grep -vF -e "gamesnack: settings: " -e "gamesnack: no event stream from niri"; then
    die "warnings or errors in the log"
fi

#!/usr/bin/env bash
# "Controller" on the settings page, inside a nested niri: each button's action
# listed, changed by pressing the button, swapped in one change; what may not be
# taken; every way the wait for a button ends; and that the press which answers
# it does nothing else. A script stands in for gamesnack-pad and prints what is
# written into a fifo; no pad and no input device is involved. Exit code 77:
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

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
jq -nc '[{id: "steam:620", source: "steam", title: "Portal Two", lastPlayed: 900, launch: ["true"]}]' \
    >"$XDG_CACHE_HOME/gamesnack/library.json"

mkfifo "$FAKE_DIR/pad.fifo"
exec 8<>"$FAKE_DIR/pad.fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'PAD'
#!/usr/bin/env bash
exec 3<>"$FAKE_DIR/pad.fifo"
while IFS= read -r -t 0.05 -u 3 _; do :; done
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do printf '%s\n' "$line"; done
PAD
chmod +x "$GAMESNACK_PAD"

# Notes each change the shell writes.
export REAL_SETTINGS=$root/backend/settings.sh
export GAMESNACK_SETTINGS_SCRIPT=$work/settings.sh
cat >"$GAMESNACK_SETTINGS_SCRIPT" <<'SCRIPT'
printf '%s ' "$@" | tr '\n' ' ' >>"$FAKE_DIR/writes"
echo >>"$FAKE_DIR/writes"
exec bash "$REAL_SETTINGS" "$@"
SCRIPT
: >"$FAKE_DIR/writes"
export GAMESNACK_CAPTURE_MS=4000

# Another surface which takes the keyboard.
mkdir "$work/popup"
cat >"$work/popup/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        implicitWidth: 100
        implicitHeight: 60
        color: "#404040"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-popup"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Item {
            anchors.fill: parent
            focus: true
            readonly property bool focused: Window.active
            onFocusedChanged: if (focused) console.info("popup: has the keyboard")
        }
    }
}
QML

# ------------------------------------------------------------------ helpers

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

pointer() {
    "$work/vpointer" "$width" "$height" "$@"
}

page() {
    debug page | grep -m1 -E '^(\{|null)'
}

pad() {
    debug pad | grep -m1 '^{'
}

# on_page JQ-FILTER: $p in it is the report itself.
on_page() {
    local reply
    reply=$(page 2>/dev/null) && jq -e ". as \$p | $1" <<<"$reply" >/dev/null
}

expect_page() {
    local deadline=$((SECONDS + 10))
    until on_page "$2"; do
        ((SECONDS < deadline)) || die "$1: $(page) $(pad) $(cat "$FAKE_DIR/writes")"
        sleep 0.02
    done
}

# pad_is JQ-FILTER
pad_is() {
    local reply
    reply=$(pad 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_pad() {
    local deadline=$((SECONDS + 10))
    until pad_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(pad)"
        sleep 0.02
    done
}

seen() {
    pad | jq .seen
}

deliver() {
    local before
    before=$(seen)
    printf '%s\n' "$@" >&8
    local deadline=$((SECONDS + 10))
    until (($(seen) >= before + $#)); do
        ((SECONDS < deadline)) || die "pad lines not read: $(pad)"
        sleep 0.02
    done
}

tap() {
    local button
    for button in "$@"; do
        deliver "press $button" "release $button"
    done
}

# row ID: of the report.
row() {
    printf '(.rows[] | select(.id == "%s"))' "$1"
}

at() {
    expect_page "the focus on $1" ".focus == \"$1\""
}

# to ID: by Up and Down.
to() {
    local try now key
    for try in {1..30}; do
        now=$(page | jq -r .focus)
        [[ $now != "$1" ]] || return 0
        key=$(page | jq -r --arg to "$1" --arg now "$now" \
            '[.rows[].id] as $ids | if ($ids | index($to)) < ($ids | index($now) // -1) then "Up" else "Down" end')
        press "$key"
        expect_page "a row on the way to $1" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

# mark ACTION BUTTONS: what the row of the action shows.
mark() {
    expect_page "$1 on $2" "$(row "action:$1").mark == \"$2\""
}

marks() {
    mark accept "$1"
    mark back "$2"
    mark details "$3"
    mark favorite "$4"
    mark previousCategory "$5"
    mark nextCategory "$6"
    mark settings "$7"
    mark nav "$8"
}

# says ID PATTERN
says() {
    expect_page "$1 says $2" "$(row "$1").detail | test(\"$2\")"
}

# Without the look at the file, which the page asks for.
writes() {
    grep -cv -e "^--json check" "$FAKE_DIR/writes" || true
}

# saved JQ-FILTER: the buttons of settings.json.
saved() {
    local deadline=$((SECONDS + 10))
    until jq -e ".buttons | $1" "$settings" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || die "not saved: $1: $(cat "$settings") $(page)"
        sleep 0.02
    done
}

waiting() {
    expect_page "the wait for a button" '.waiting'
    expect_pad "capture" '.capturing'
}

# over PATTERN: the wait has ended, and the row says so.
over() {
    expect_page "the end of the wait" '.waiting | not'
    expect_pad "no capture" '.capturing | not'
    [[ -z ${1-} ]] || says "action:details" "$1"
}

keyboard_there() {
    pad_is '.keyboard'
}

# The page, and by the pad to its last section.
opened() {
    "$cli" settings || die "gamesnack settings failed"
    expect_page "the page" '$p != null'
    wait_for "the keyboard" keyboard_there
    expect_pad "a pad that acts" '.ready and .mayAct'
    tap lb
    expect_page "the section" '.section == "controller" and .focus == "action:accept"'
}

# By the keyboard: the wait for a button for "details".
ask() {
    to action:details
    press Return
    waiting
}

# ------------------------------------------------------------------ the list

start
wait_for "the surface" surface_up
opened
expect_page "the tab" '[.tabs[] | select(.marked)] | map(.text) == ["Controller"]'
expect_page "the rows" '[.rows[].id] == ["note:intro", "action:accept", "action:back", "action:details",
    "action:favorite", "action:previousCategory", "action:nextCategory", "action:settings", "action:nav", "all"]'
says note:intro "^Choose an action, then press the button you want for it. The d-pad and left stick always move and cannot be changed.$"
marks A B X Y LB RB Start Guide
expect_page "nothing to put back" "($(row all).enabled | not) and ([.rows[] | select(.reset != null)] == [])"
expect_page "in words" "$(row all).label == \"Reset all buttons\""
says action:nav "^Turns on GameSnack's keyboard and pad control.$"
expect_page "no row is lit" '[.rows[] | select(.lit)] == []'

# ------------------------------------------------------------------ by pressing

tap down down
at action:details
# The press which asks is not the answer, held down as long as it likes.
deliver "press a"
waiting
expect_page "asking" "$(row action:details).mark == \"Press a button…\" and (.hints.text | test(\"Press a button\"))"
says action:details "^Press a button on the gamepad .not the d-pad.. To cancel, press Esc or wait 4 s.$"
# The wait does not look like the focus.
expect_page "lit" "$(row action:details) | .lit and .focused and .fill == \"#29d0bcff\" and (.markCut | not)"
expect_page "that one only" '[.rows[] | select(.lit) | .id] == ["action:details"]'
deliver "repeat a" "release a"
waiting
(($(writes) == 0)) || die "the press which opened it was taken: $(cat "$FAKE_DIR/writes")"
# The d-pad is refused, and does not move the focus either.
deliver "press left" "repeat left" "release left"
says action:details "d-pad is fixed"
expect_page "a sign before what was refused" "$(row action:details).sign != null"
waiting
at action:details
# The answer, swapped with what it did before.
deliver "press y"
over "^Details is now on Y. Favorite moved to X.$"
expect_page "no longer lit" "$(row action:details) | (.lit | not) and .sign == null and .fill != \"#29d0bcff\""
marks A B Y X LB RB Start Guide
saved '. == {x: "favorite", y: "details"}'
(($(writes) == 1)) || die "not one change: $(cat "$FAKE_DIR/writes")"
# It does nothing more while it is held and let go.
deliver "repeat y" "release y"
sleep 0.3
marks A B Y X LB RB Start Guide
(($(writes) == 1)) || die "the answer acted as well"
expect_page "focus stays" '.focus == "action:details" and .sub == ""'

# Accept and Back change places: in two changes, one of them would be refused.
to action:accept
tap a
waiting
tap b
expect_page "swapped" "$(row action:accept).detail == \"Play / choose is now on B. Back moved to A.\""
marks B A Y X LB RB Start Guide
saved '.a == "back" and .b == "accept"'
(($(writes) == 2)) || die "not one change: $(cat "$FAKE_DIR/writes")"
# The hints follow at once.
expect_page "hints" '.hints.text | test("B Change") and test("A Close")'
tap b
waiting
tap a
marks A B Y X LB RB Start Guide

# A button which now is Back closes nothing with the press that gave it that.
tap down
at action:back
tap a
waiting
deliver "press x"
over
deliver "repeat x" "release x"
sleep 0.3
expect_page "the page is there" '.focus == "action:back"'
mark back X
# The next press is Back.
tap x
expect_page "closed by it" '$p == null'
opened
tap down
at action:back

# One back to how it was, and then all.
expect_page "a way back" "$(row action:back).reset != null"
press Delete
says action:back "^Back is now on B. Favorite moved to X.$"
marks A B Y X LB RB Start Guide
to all
press Return
says all "^All buttons are back to their defaults.$"
marks A B X Y LB RB Start Guide
saved '. == null'
# A button which did nothing takes the action, and the old one is left with it.
ask
tap back
over "^Details is now on Back button. X now does nothing.$"
to all
press Return
marks A B X Y LB RB Start Guide
saved '. == null'

# ------------------------------------------------------------------ every way out

before=$(writes)
# Escape, and the row itself.
ask
press Escape
over
expect_page "the page is there" '.section == "controller" and .focus == "action:details"'
press Return
waiting
press Return
over
# A button which was down when it was asked is no answer.
deliver "press y"
ask
deliver "repeat y" "release y"
waiting
press Escape
over
# What was said is over once the section is left.
ask
press Escape
over
tap lb
expect_page "another section" '.section != "controller"'
tap rb
expect_page "back" '.section == "controller"'
expect_page "nothing said any more" '[.rows[] | select(.id | startswith("action:")) | select(.id != "action:nav")
    | .detail] | all(. == "")'
to action:details
# The focus moves on.
ask
press Down
over
at action:favorite
# Nobody presses anything.
ask
over "No button was pressed. Nothing changed."
expect_page "a sign before it" "$(row action:details).sign != null"
# Another surface takes the keyboard, which ends navigation mode and the wait.
ask
: >"$work/popup.log"
qs --path "$work/popup" >>"$work/popup.log" 2>&1 </dev/null &
popup_pid=$!
pids+=("$popup_pid")
wait_for "the popup to get the keyboard" grep -qF "popup: has the keyboard" "$work/popup.log"
expect_pad "no capture" "(.capturing | not) and (.keyboard | not)"
tap y
kill "$popup_pid"
wait "$popup_pid" || true
# The page stays, without the keyboard, until it is told to close.
expect_page "kept" '.section == "controller" and (.waiting | not) and .hints.text == "Click to continue"'
expect 0 "" nav off
expect_page "closed" '$p == null'
opened
ask
press Escape
over
# The pad is unplugged, and there is none.
ask
printf 'disconnected 0\n' >&8
over "gamepad is gone"
press Return
says action:details "No gamepad is connected."
over
printf 'connected 1\n' >&8
expect_pad "the pad again" '.ready'
# Another section, by the pointer.
ask
read -r x y < <(page | jq -r '.tabs[] | select(.text == "Display") | .rect | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y" click
over
expect_page "there" '.section == "display"'
press Left
expect_page "back" '.section == "controller"'
press Down
# The page is closed: by its sign, by the chord, with navigation mode.
ask
read -r x y < <(page | jq -r '.close | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y" click
expect_page "closed" '$p == null'
expect_pad "no capture" '.capturing | not'
opened
expect_page "not waiting" '.waiting | not'
ask
chord ctrl comma
expect_page "closed" '$p == null'
expect_pad "no capture" '.capturing | not'
opened
ask
expect 0 "" nav off
expect_page "closed" '$p == null'
expect_pad "no capture" '.capturing | not'
(($(writes) == before)) || die "a cancelled wait changed something: $(cat "$FAKE_DIR/writes")"

# ------------------------------------------------------------------ what has to keep a button

printf '{"output": "winit", "buttons": {"x": ""}}\n' >"$settings"
opened
mark details None
ask
tap a
says action:details "a button is needed for “Play / choose”"
over
mark accept A
(($(writes) == before)) || die "written all the same"
press Return
waiting
tap y
over "^Details is now on Y. Favorite has no button now.$"
mark details Y
mark favorite None
saved '.y == "details" and .x == ""'
log_clean "gamesnack: nav: no keyboard focus"
no_windows "at the end"
stop

# ------------------------------------------------------------------ at rest

export GAMESNACK_CAPTURE_MS=30000
printf '{"output": "winit"}\n' >"$settings"
: >"$log"
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
idle() {
    local frames_before
    # Qt draws once more, some 4 s after a surface which takes the keys was first
    # mapped.
    sleep 5
    frames_before=$(frames)
    sleep 4
    (($(frames) == frames_before)) || die "$1: $(($(frames) - frames_before)) frames were drawn"
}
opened
(($(frames) > 0)) || die "no frames were counted at all"
tap a
waiting
idle "waiting for a button"
waiting
stop

#!/usr/bin/env bash
# The adapter for Hyprland (shell/compositor/Hyprland.qml) on its own, run by a
# Quickshell without a screen, with a stub "hyprctl" and an event socket of the
# test's own. Needs no Hyprland. Exit code 77: skipped.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"

for tool in qs jq; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

fake=$tmp/fake
mkdir -p "$fake" "$tmp/bin" "$tmp/probe" "$tmp/qs-runtime/hypr/sig"
chmod 700 "$tmp/qs-runtime"

# "-j NAME" says what is in $FAKE/NAME; "dispatch" says "ok" to what starts with
# the line of $FAKE/dialect, and notes its arguments.
cat >"$tmp/bin/hyprctl" <<'HYPRCTL'
#!/usr/bin/env bash
case $1 in
    -j) cat -- "$FAKE/$2" ;;
    dispatch)
        shift
        printf '%s\n' "$*" >>"$FAKE/dispatched"
        if [[ $1 == "$(<"$FAKE/dialect")"* ]]; then
            echo ok
        else
            echo "error: not so"
        fi
        ;;
    *) exit 2 ;;
esac
HYPRCTL
chmod +x "$tmp/bin/hyprctl"

cp "$root/shell/compositor/Adapter.qml" "$root/shell/compositor/Hyprland.qml" "$tmp/probe/"
cat >"$tmp/probe/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root
    property var client: null

    SocketServer {
        active: true
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/sig/.socket2.sock"
        handler: Socket {
            Component.onCompleted: root.client = this
        }
    }

    // Once the socket listens.
    Timer {
        running: true
        interval: 200
        onTriggered: loader.active = true
    }

    LazyLoader {
        id: loader
        Hyprland {
            onWindowOpened: id => console.info("probe: opened " + id)
            onWindowClosed: id => console.info("probe: closed " + id)
            onWindowActivated: console.info("probe: activated")
            onWorkspaceFocused: (output, switched) => console.info("probe: workspace " + output + " " + switched)
            onFocusMayHaveMoved: console.info("probe: moved")
        }
    }

    IpcHandler {
        target: "probe"
        function state(): string {
            const hyprland = loader.item;
            if (!hyprland) return "";
            return JSON.stringify({ connected: hyprland.connected, output: hyprland.focusedOutput,
                window: hyprland.focusedWindowId,
                empty: ["A-1", "B-2"].filter(name => hyprland.isEmpty(name)) });
        }
        function held(on: bool): void {
            loader.item.keysHeld = on;
        }
        function say(line: string): void {
            root.client.write(line + "\n");
            root.client.flush();
        }
        function hangUp(): void {
            root.client.connected = false;
        }
        function answers(layers: string, monitors: string): string {
            const hyprland = loader.item;
            return JSON.stringify([hyprland.parseLayers(layers), hyprland.parseFocusedOutput(monitors),
                hyprland.keysComeBack, hyprland.automaticSupported]);
        }
        function move(output: string): string {
            return JSON.stringify(loader.item.focusOutputCommand(output));
        }
    }
}
QML

# monitor NAME FOCUSED WORKSPACE [SPECIAL]: as a newer Hyprland says it.
monitor() {
    jq -nc --arg name "$1" --argjson focused "$2" --arg ws "$3" --arg special "${4-}" \
        '{$name, $focused, activeWorkspace: {address: $ws}, specialWorkspace: {address: $special}}'
}
# window ADDRESS WORKSPACE
window() {
    jq -nc --arg address "$1" --arg ws "$2" '{$address, mapped: true, hidden: false, workspace: {address: $ws}}'
}
# array JSON...
array() {
    (($#)) || {
        echo '[]'
        return
    }
    printf '%s\n' "$@" | jq -sc .
}

# now ACTIVE MONITORS CLIENTS: what hyprctl says from now on.
now() {
    printf '%s\n' "$2" >"$fake/monitors"
    printf '%s\n' "$3" >"$fake/clients"
    printf '%s\n' "$1" >"$fake/activewindow"
}

probe() {
    XDG_RUNTIME_DIR="$tmp/qs-runtime" qs ipc --path "$tmp/probe" call probe "$@" 2>/dev/null
}

# step EVENT ACTIVE MONITORS CLIENTS
step() {
    now "${@:2}"
    probe say "$1"
}

# until_ DESCRIPTION COMMAND...
until_() {
    local what=$1 i
    shift
    for ((i = 0; i < 300; i++)); do
        ! "$@" || return 0
        sleep 0.02
    done
    fail "timed out waiting for $what ($(probe state))"
    cat "$tmp/qs.log"
    finish
}

state_is() {
    [[ $(probe state) == "$1" ]]
}

# state DESCRIPTION CONNECTED OUTPUT WINDOW EMPTY...
state() {
    local what=$1 connected=$2 output=$3 window=$4 empty
    shift 4
    empty=$(printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(. != ""))')
    until_ "$what" state_is "{\"connected\":$connected,\"output\":\"$output\",\"window\":$window,\"empty\":$empty}"
}

count() {
    grep -c -- "$1" "$tmp/qs.log" || true
}

counts() {
    (($(count "$1") == $2))
}

both=$(array "$(monitor A-1 true 1)" "$(monitor B-2 false 2)")
one=$(window 0xa 1)
now '{}' "$both" '[]'

env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$tmp/qs-runtime" HYPRLAND_INSTANCE_SIGNATURE=sig \
    QT_QPA_PLATFORM=offscreen NO_COLOR=1 FAKE="$fake" PATH="$tmp/bin:$PATH" \
    qs --path "$tmp/probe" >"$tmp/qs.log" 2>&1 </dev/null &
shell=$!
ended() {
    kill "$shell" 2>/dev/null || true
    rm -rf -- "${tmp:?}"
}
trap ended EXIT

state "an empty desktop" true A-1 null A-1 B-2
(($(count "probe: opened") == 0)) || fail "a window opened on an empty desktop"

step 'openwindow>>a,1,x,y' '{"address":"0xa"}' "$both" "$(array "$one")"
state "a window" true A-1 '"0xa"' B-2
until_ "opened" counts "probe: opened 0xa" 1
until_ "activated: it gets no keys from a surface which has them" counts "probe: activated" 1
probe held true
state "while a surface has the keys" true A-1 null B-2
probe held false
state "the keys let go of" true A-1 '"0xa"' B-2

step 'workspace>>3' '{}' "$(array "$(monitor A-1 true 3)" "$(monitor B-2 false 2)")" "$(array "$one")"
state "another workspace" true A-1 null A-1 B-2
until_ "the switch" counts "probe: workspace A-1 true" 1

step 'activespecial>>special:s,A-1' '{}' "$(array "$(monitor A-1 true 3 special:s)" "$(monitor B-2 false 2)")" \
    "$(array "$one" "$(window 0xb special:s)")"
state "the special workspace over it" true A-1 null B-2
until_ "that switch" counts "probe: workspace A-1 true" 2
step 'activespecial>>,A-1' '{}' "$(array "$(monitor A-1 true 3)" "$(monitor B-2 false 2)")" \
    "$(array "$one" "$(window 0xb special:s)")"
state "and gone" true A-1 null A-1 B-2
until_ "a window which opened in sight there" counts "probe: activated" 2

step 'focusedmon>>B-2,2' '{}' "$(array "$(monitor A-1 false 3)" "$(monitor B-2 true 2)")" "$(array "$one")"
state "the other monitor" true B-2 null A-1 B-2
until_ "that it is another monitor" counts "probe: workspace B-2 false" 1
until_ "closed" counts "probe: closed 0xb" 1

# As an older Hyprland says it: workspaces by number.
step 'movewindow>>a,2' '{"address":"0xa"}' \
    '[{"name":"A-1","focused":true,"activeWorkspace":{"id":1,"name":"1"},"specialWorkspace":{"id":0,"name":""}}]' \
    '[{"address":"0xa","mapped":true,"workspace":{"id":1,"name":"1"}}]'
state "an older answer" true A-1 '"0xa"'
step 'activewindowv2>>c' '{"address":"0xc"}' "$both" "$(array "$one" "$(window 0xc 1)")"
until_ "another window there" counts "probe: activated" 3

# What is no news is not asked about; layers may move the keys.
moved=$(count "probe: moved")
now '{}' "$both" '[]'
probe say 'windowtitle>>a'
probe say 'garbage'
sleep 0.3
(($(count "probe: moved") == moved)) || fail "asked for nothing"
probe say 'closelayer>>launcher'
until_ "a layer gone" counts "probe: moved" $((moved + 1))
# A Quickshell behind the system's Qt says so.
! grep WARN "$tmp/qs.log" | grep -qv "Quickshell was built against Qt" || fail "warnings: $(cat "$tmp/qs.log")"

answers=$(probe answers \
    '{"A-1":{"levels":{"0":[{"namespace":"paper"}],"1":[{"namespace":"gamesnack"}],"2":[{"namespace":"bar"}],"3":[]}},"B-2":{"levels":{"3":[{"namespace":"launcher"}]}}}' \
    " $both")
eq "answers" '[["A-1 2 bar","B-2 3 launcher"],"A-1",false,true]' "$answers"

# The command which focuses an output, run: in each dialect, and the name in Lua
# cannot end its string.
mapfile -d '' -t command < <(probe move 'DP-1"})' | jq -j '.[] + "\u0000"')
for dialect in hl.dsp focusmonitor; do
    echo "$dialect" >"$fake/dialect"
    : >"$fake/dispatched"
    FAKE="$fake" PATH="$tmp/bin:$PATH" "${command[@]}" || fail "$dialect: the command failed"
    eq "$dialect: the first try" 'hl.dsp.focus({ monitor = "DP-1\034\125\041" })' "$(sed -n 1p "$fake/dispatched")"
done
eq "the older words" 'focusmonitor DP-1"})' "$(sed -n 2p "$fake/dispatched")"
echo nothing >"$fake/dialect"
! FAKE="$fake" PATH="$tmp/bin:$PATH" "${command[@]}" || fail "a refusal of both is success"

# The socket ends: all is empty, said once, and it is taken up again.
probe hangUp
state "lost" false "" null
state "back" true A-1 null A-1 B-2
eq "the outage is said once" 1 "$(count "no event socket")"
eq "and that it is over" 1 "$(count "event socket is back")"

# An answer which is none counts as lost as well.
echo broken >"$fake/clients"
probe say 'openwindow>>d'
state "a broken answer" false "" null
now '{}' "$both" '[]'
state "and a good one again" true A-1 null A-1 B-2
size=$(wc -l <"$tmp/qs.log")
sleep 1
eq "nothing said at rest" "$size" "$(wc -l <"$tmp/qs.log")"

finish

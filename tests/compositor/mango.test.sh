#!/usr/bin/env bash
# The adapter for Mango (shell/compositor/Mango.qml) on its own, run by a
# Quickshell without a screen, with a stub "mmsg" which says what a real one did
# (mango.recorded), then broken lines, and ends. Needs no Mango. Exit code 77:
# skipped.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"

for tool in qs setpriv; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

recorded=$root/tests/compositor/mango.recorded
fake=$tmp/fake
mkdir -p "$fake" "$tmp/bin" "$tmp/probe" "$tmp/qs-runtime"
chmod 700 "$tmp/qs-runtime"

# It gives the lines of the file for its stream and this start of it, as they
# come, and ends at "END".
cat >"$tmp/bin/mmsg" <<'MMSG'
#!/usr/bin/env bash
[[ $1 == watch ]] || exit 2
starts=0
[[ ! -e $FAKE/$2.starts ]] || read -r starts <"$FAKE/$2.starts"
starts=$((starts + 1))
printf '%s\n' "$starts" >"$FAKE/$2.starts"
printf '%s\n' "$$" >>"$FAKE/pids"
: >>"$FAKE/$2.$starts"
while :; do
    while IFS= read -r line; do
        [[ $line != END ]] || exit 0
        printf '%s\n' "$line"
    done
    sleep 0.05
done <"$FAKE/$2.$starts"
MMSG
chmod +x "$tmp/bin/mmsg"

cp "$root/shell/compositor/Adapter.qml" "$root/shell/compositor/Mango.qml" "$tmp/probe/"
cat >"$tmp/probe/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Mango {
        id: mango
        onWindowOpened: id => console.info("probe: opened " + id)
        onWindowClosed: id => console.info("probe: closed " + id)
        onWindowActivated: console.info("probe: activated")
        onWorkspaceFocused: (output, switched) => console.info("probe: workspace " + output + " " + switched)
        onFocusMayHaveMoved: console.info("probe: moved")
    }

    IpcHandler {
        target: "probe"
        function state(): string {
            return JSON.stringify({ connected: mango.connected, output: mango.focusedOutput,
                window: mango.focusedWindowId,
                empty: ["HEADLESS-1", "HEADLESS-2"].filter(name => mango.isEmpty(name)) });
        }
        function held(on: bool): void {
            mango.keysHeld = on;
        }
        function answers(layers: string, monitors: string): string {
            return JSON.stringify([mango.parseLayers(layers), mango.parseFocusedOutput(monitors),
                mango.focusOutputCommand("DP-1"), mango.keysComeBack, mango.automaticSupported]);
        }
    }
}
QML

# say STREAM LINE: the running "mmsg watch" of that stream says it.
say() {
    local starts
    read -r starts <"$fake/$1.starts"
    printf '%s\n' "$2" >>"$fake/$1.$starts"
}

# of NAME M|C: a recorded line.
of() {
    sed -n "s/^$1 $2 //p" "$recorded"
}

# step NAME: what both streams said then.
step() {
    say all-monitors "$(of "$1" M)"
    say all-clients "$(of "$1" C)"
}

probe() {
    XDG_RUNTIME_DIR="$tmp/qs-runtime" qs ipc --path "$tmp/probe" call probe "$@" 2>/dev/null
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

env -u WAYLAND_DISPLAY -u DISPLAY -u MANGO_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$tmp/qs-runtime" \
    QT_QPA_PLATFORM=offscreen NO_COLOR=1 FAKE="$fake" PATH="$tmp/bin:$PATH" \
    qs --path "$tmp/probe" >"$tmp/qs.log" 2>&1 </dev/null &
shell=$!
ended() {
    kill "$shell" 2>/dev/null || true
    local pid
    while read -r pid; do
        kill "$pid" 2>/dev/null || true
    done 2>/dev/null <"$fake/pids" || true
    rm -rf -- "${tmp:?}"
}
trap ended EXIT

both_started() {
    [[ -e $fake/all-monitors.starts && -e $fake/all-clients.starts ]]
}
until_ "both streams" both_started

state "nothing said yet" false "" null
step empty
state "an empty desktop" true HEADLESS-2 null HEADLESS-1 HEADLESS-2
(($(count "probe: opened") == 0)) || fail "a window opened on an empty desktop"

step window
state "a window" true HEADLESS-2 1 HEADLESS-1
until_ "opened" counts "probe: opened 1" 1
probe held true
state "while a surface has the keys" true HEADLESS-2 null HEADLESS-1
probe held false
state "the keys let go of" true HEADLESS-2 1 HEADLESS-1

step tag2
state "another tag" true HEADLESS-2 null HEADLESS-1 HEADLESS-2
until_ "the switch" counts "probe: workspace HEADLESS-2 true" 1
step tag1
state "and back" true HEADLESS-2 1 HEADLESS-1
until_ "the switch back" counts "probe: workspace HEADLESS-2 true" 2

step minimized
state "minimized" true HEADLESS-2 null HEADLESS-1 HEADLESS-2
step restored
state "restored" true HEADLESS-2 1 HEADLESS-1
step overview
state "the overview" true HEADLESS-2 1 HEADLESS-1
# Without a window on it, the overview alone keeps a desktop from being empty.
say all-clients '{"clients":[]}'
state "the overview is not an empty desktop" true HEADLESS-2 1 HEADLESS-1
until_ "closed" counts "probe: closed 1" 1
step back
state "out of the overview" true HEADLESS-2 1 HEADLESS-1
until_ "opened again" counts "probe: opened 1" 2

step mon1
state "the other monitor" true HEADLESS-1 null HEADLESS-1
until_ "its workspace" counts "probe: workspace HEADLESS-1 false" 1
step mon2
state "and back" true HEADLESS-2 1 HEADLESS-1
(($(count "probe: activated") == 0)) || fail "activated without another window"
say all-monitors "$(of restored M | jq -c '.monitors[1].active_client.id = 2')"
until_ "another window there" counts "probe: activated" 1
step restored
until_ "and the first again" counts "probe: activated" 2

# What is not the stream's changes nothing.
moved=$(count "probe: moved")
for line in garbage '{' '{}' '[]' '{"monitors":5}' '{"monitors":[{}]}' '{"clients":null}' '{"error":"x"}' ''; do
    say all-monitors "$line"
    say all-clients "$line"
done
step restored
until_ "the line after them" counts "probe: moved" $((moved + 1))
state "after broken lines" true HEADLESS-2 1 HEADLESS-1
(($(count "WARN") == 0)) || fail "warnings for broken lines: $(cat "$tmp/qs.log")"

step closed
state "closed" true HEADLESS-2 null HEADLESS-1 HEADLESS-2
until_ "that it closed" counts "probe: closed 1" 2

answers=$(probe answers \
    '{"layers":[{"monitor":"HEADLESS-1","layer":"bottom","name":"gamesnack"},{"monitor":"HEADLESS-1","layer":"top","name":"bar"},{"monitor":"HEADLESS-2","layer":"overlay","name":"launcher"},{"monitor":"HEADLESS-2","layer":"background","name":"paper"}]}' \
    "$(of empty M)")
eq "answers" '[["HEADLESS-1 top bar","HEADLESS-2 overlay launcher"],"HEADLESS-2",["mmsg","dispatch","focusmon,^DP\\-1$"],false,true]' "$answers"

# The stream ends: all is empty, said once, and it is asked again.
say all-monitors END
state "lost" false "" null
starts_are() {
    [[ $(cat "$fake/all-monitors.starts") == "$1" ]]
}
until_ "another try" starts_are 2
say all-monitors END
until_ "and another" starts_are 3
eq "the outage is said once" 1 "$(count "no event stream from Mango")"
say all-monitors "$(of window M)"
say all-clients "$(of window C)"
state "back" true HEADLESS-2 1 HEADLESS-1
eq "and that it is over" 1 "$(count "event stream is back")"
size=$(wc -l <"$tmp/qs.log")
sleep 1
eq "nothing said at rest" "$size" "$(wc -l <"$tmp/qs.log")"

# The children end with the shell, however it ends.
kill -KILL "$shell"
wait "$shell" 2>/dev/null || true
gone() {
    local pid
    while read -r pid; do
        ! kill -0 "$pid" 2>/dev/null || return 1
    done <"$fake/pids"
}
for ((i = 0; i < 300; i++)); do
    ! gone || break
    sleep 0.02
done
gone || fail "an mmsg outlived the shell"

finish

#!/usr/bin/env bash
# The desktop layer and its CLI, inside a nested niri. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
root=$(dirname -- "$(dirname -- "$(dirname -- "$self")")")

if [[ ${1-} != --inside && ${1-} != --other-session ]]; then
    skip() {
        printf 'skipped: %s\n' "$1"
        exit 77
    }
    [[ -n ${XDG_RUNTIME_DIR-} && -n ${WAYLAND_DISPLAY-} ]] || skip "no Wayland session"
    for tool in niri qs ccorral jq flock; do
        command -v "$tool" >/dev/null || skip "$tool not found"
    done
    exec "$root/tests/nested/nested.sh" -- bash "$self" --inside
fi

cli=$root/bin/gamesnack
work=$(mktemp -d)
log=$work/log
pids=()
export NO_COLOR=1
: >"$log"

cleanup() {
    local pid
    for pid in "${pids[@]}"; do
        kill "$pid" 2>/dev/null || true
    done
    wait 2>/dev/null || true
    rm -f -- "$XDG_RUNTIME_DIR/gamesnack.${WAYLAND_DISPLAY//\//_}.lock"
    rm -rf -- "$work"
}
trap cleanup EXIT

die() {
    printf 'FAILED: %s\n--- layers: %s\n--- log:\n' "$1" "$(niri msg --json layers 2>&1)"
    cat "$log"
    exit 1
}

# wait_for DESCRIPTION COMMAND [ARGS...]
wait_for() {
    local what=$1 deadline=$((SECONDS + 10))
    shift
    until "$@"; do
        ((SECONDS < deadline)) || die "timed out waiting for $what"
        sleep 0.05
    done
}

# expect STATUS PATTERN CLI-ARGS...: exit status and combined output of the CLI.
expect() {
    local want=$1 pattern=$2 got=0 output
    shift 2
    output=$("$cli" "$@" 2>&1) || got=$?
    # shellcheck disable=SC2053  # the right-hand side is a pattern
    [[ $got == "$want" && $output == $pattern ]] ||
        die "gamesnack $*: status $got, output: $output"
}

# status_is JQ-FILTER
status_is() {
    local reply
    reply=$("$cli" status 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

layers() {
    niri msg --json layers | jq -c '[.[] | select(.namespace == "gamesnack")]'
}

# surface_is None|OnDemand: exactly one surface, on the bottom layer of winit.
surface_is() {
    [[ $(layers) == '[{"namespace":"gamesnack","output":"winit","layer":"Bottom","keyboard_interactivity":"'"$1"'"}]' ]]
}

no_surface() {
    [[ $(layers) == '[]' ]]
}

# GameSnack draws layer surfaces only. A normal window would show up in bars
# and task switchers.
no_windows() {
    local windows
    windows=$(niri msg --json windows)
    [[ $windows == '[]' ]] || die "$1: GameSnack opened a window: $windows"
}

logged() {
    grep -qF -- "$1" "$log"
}

start() {
    "$cli" run >>"$log" 2>&1 </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
}

stop() {
    kill "$app"
    wait "$app" || true
}

if [[ $1 == --other-session ]]; then
    # A second session, started while GameSnack runs in the session $2.
    other=$2
    export XDG_CONFIG_HOME=$3
    [[ $WAYLAND_DISPLAY != "$other" ]] || die "not a second session"
    expect 1 "*not running in this session" status
    start
    wait_for "the surface" surface_is None
    expect 0 "" nav on
    status_is '.nav' || die "nav did not reach this session"
    WAYLAND_DISPLAY=$other status_is '.nav | not' || die "nav reached the other session"
    WAYLAND_DISPLAY=$other expect 0 "" nav on
    expect 0 "" nav off
    WAYLAND_DISPLAY=$other status_is '.nav' || die "nav off reached the other session"
    WAYLAND_DISPLAY=$other expect 0 "" nav off
    stop
    rm -f -- "$XDG_RUNTIME_DIR/gamesnack.${WAYLAND_DISPLAY//\//_}.lock"
    if grep -E '^ *(WARN|ERROR|CRITICAL|FATAL)' "$log"; then
        die "warnings or errors in the log"
    fi
    exit 0
fi

export XDG_CONFIG_HOME=$work/config
settings=$XDG_CONFIG_HOME/gamesnack/settings.json
mkdir -p "${settings%/*}"
printf '{"output":"winit"}\n' >"$settings"

expect 1 "*not running in this session" status
expect 1 "*not running in this session" nav

start
wait_for "the surface at rest" surface_is None
status_is '. == {nav: false, selected: 0, output: "winit", visible: true}' || die "status at rest"
printf 'at rest: %s\n' "$(layers)"
no_windows "at rest"
printf 'windows at rest: %s\n' "$(niri msg --json windows)"
expect 1 "*already running in this session*" run

expect 0 "" nav on
status_is '.nav' || die "nav on: status"
wait_for "OnDemand" surface_is OnDemand
printf 'nav on: %s\n' "$(layers)"
no_windows "nav on"
printf 'windows with nav on: %s\n' "$(niri msg --json windows)"
expect 0 "" nav off
status_is '.nav | not' || die "nav off: status"
wait_for "None" surface_is None
no_windows "nav off"
expect 0 "" nav
status_is '.nav' || die "toggle on"
expect 0 "" nav toggle
status_is '.nav | not' || die "toggle off"
expect 64 "*expected on, off or toggle*" nav sideways

# A newer Quickshell with the same IPC target, as any other shell could be.
mkdir "$work/decoy"
cat >"$work/decoy/shell.qml" <<'QML'
import Quickshell
import Quickshell.Io

ShellRoot {
    IpcHandler {
        target: "gamesnack"
        function status(): string { return "{\"decoy\":true}"; }
    }
}
QML
qs --path "$work/decoy" >"$work/decoy.log" 2>&1 </dev/null &
pids+=("$!")
decoy_up() { qs ipc --path "$work/decoy" call gamesnack status >/dev/null 2>&1; }
wait_for "the decoy" decoy_up
status_is '.decoy | not' || die "status reached another Quickshell"

"$root/tests/nested/nested.sh" -- bash "$self" --other-session "$WAYLAND_DISPLAY" "$XDG_CONFIG_HOME" ||
    die "second session"
status_is '.nav | not' || die "first session after the second one"

# Settings changes while running.
expect 0 "" nav on
printf '{"output":"no-such-output"}\n' >"$settings"
wait_for "the surface to go away" no_surface
status_is '. == {nav: false, selected: 0, output: "no-such-output", visible: false}' ||
    die "status with a missing output"
expect 1 "*nothing is shown*" nav on
expect 1 "*nothing is shown*" nav
expect 0 "" nav off
no_windows "missing output"

printf '{"output":"winit"}\n' >"$settings"
wait_for "the surface to come back" surface_is None

printf '{}\n' >"$settings"
wait_for "the default output" status_is '.output == "DP-2" and (.visible | not)'
printf '{"output":"winit"}\n' >"$settings"
wait_for "the surface to come back" surface_is None

printf '{not json\n' >"$settings"
cp "$settings" "$work/expected"
wait_for "the complaint" logged "$settings is not valid JSON, using defaults"
status_is '.output == "DP-2" and (.visible | not)' || die "malformed settings: status"
kill -0 "$app" || die "malformed settings ended the process"
cmp "$settings" "$work/expected" || die "malformed settings were changed"
[[ $(grep -c "is not valid JSON" "$log") == 1 ]] || die "expected one line about the malformed file"

rm "$settings"
wait_for "the complaint" logged "$settings does not exist, using defaults"
[[ ! -e $settings ]] || die "the settings file was created"
printf '{"output":"winit"}\n' >"$settings"
wait_for "the surface to come back" surface_is None
stop
wait_for "the surface to go away" no_surface

# The same states at startup.
printf '{"output":"no-such-output"}\n' >"$settings"
start
status_is '.visible | not' || die "started with a missing output: visible"
no_surface || die "started with a missing output: surface"
stop

printf '["winit"]\n' >"$settings"
cp "$settings" "$work/expected"
start
logged "$settings is not a JSON object, using defaults" || die "no complaint at startup"
status_is '.output == "DP-2" and (.visible | not)' || die "started with malformed settings"
cmp "$settings" "$work/expected" || die "malformed settings were changed"
stop

rm -r "$XDG_CONFIG_HOME"
start
status_is '.output == "DP-2" and (.visible | not)' || die "started without settings"
[[ ! -e $settings ]] || die "the settings file was created"
# run creates the directory, so that a settings file added later is noticed.
printf '{"output":"winit"}\n' >"$settings"
wait_for "the surface" surface_is None
stop

logged "Configuration Loaded" || die "no sign of a loaded configuration"
if grep -E '^ *(WARN|ERROR|CRITICAL|FATAL)' "$log" | grep -vF "gamesnack: settings: "; then
    die "warnings or errors in the log"
fi

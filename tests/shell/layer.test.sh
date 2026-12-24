#!/usr/bin/env bash
# The desktop layer, its settings and its CLI, inside a nested niri. Exit code
# 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
enter_nested "$@"

if [[ $1 == --other-session ]]; then
    # A second session, started while GameSnack runs in the session $2.
    other=$2
    export XDG_CONFIG_HOME=$3
    [[ $WAYLAND_DISPLAY != "$other" ]] || die "not a second session"
    expect 1 "*not running in this session" status
    start
    wait_for "the surface" surface_up
    nav_on
    status_is '.nav' || die "nav did not reach this session"
    WAYLAND_DISPLAY=$other status_is '.nav | not' || die "nav reached the other session"
    WAYLAND_DISPLAY=$other expect 0 "" nav on
    expect 0 "" nav off
    WAYLAND_DISPLAY=$other status_is '.nav' || die "nav off reached the other session"
    WAYLAND_DISPLAY=$other expect 0 "" nav off
    stop
    rm -f -- "$XDG_RUNTIME_DIR/gamesnack.${WAYLAND_DISPLAY//\//_}.lock"
    log_clean
    exit 0
fi

expect 1 "*not running in this session" status
expect 1 "*not running in this session" nav

start
wait_for "the surface at rest" surface_up
no_key_surface || die "a key surface at rest"
wait_for "status at rest" status_is '. == {nav: false, selected: 0, selectedId: "sample:0", games: 5,
    output: "winit", visible: true, hidden: false, category: "all", search: "", settings: false}'
printf 'at rest: %s\n' "$(niri msg --json layers)"
no_windows "at rest"
printf 'windows at rest: %s\n' "$(niri msg --json windows)"
expect 1 "*already running in this session*" run

nav_on
status_is '.nav' || die "nav on: status"
key_surface_up || die "no key surface"
surface_up || die "nav on: surface"
printf 'nav on: %s\n' "$(niri msg --json layers)"
no_windows "nav on"
printf 'windows with nav on: %s\n' "$(niri msg --json windows)"
expect 0 "" nav off
status_is '.nav | not' || die "nav off: status"
wait_for "the key surface to go away" no_key_surface
surface_up || die "nav off: surface"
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
nav_on
printf '{"output":"no-such-output"}\n' >"$settings"
wait_for "the surface to go away" no_surface
wait_for "the key surface to go away" no_key_surface
status_is '. == {nav: false, selected: 0, selectedId: "sample:0", games: 5, output: "no-such-output",
    visible: false, hidden: false, category: "all", search: "", settings: false}' ||
    die "status with a missing output"
expect 1 "*nothing is shown*" nav on
expect 1 "*nothing is shown*" nav
expect 0 "" nav off
no_key_surface || die "a key surface with a missing output"
no_windows "missing output"

printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface to come back" surface_up

printf '{}\n' >"$settings"
wait_for "the default output" status_is '.output == "DP-2" and (.visible | not)'
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface to come back" surface_up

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
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface to come back" surface_up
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
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface" surface_up
stop

logged "Configuration Loaded" || die "no sign of a loaded configuration"
log_clean "gamesnack: settings: "

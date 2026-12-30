# Shared by the tests of GameSnack inside a real Hyprland which nothing shows
# (hyprland.sh). What the tests of the shell have (../shell/lib.sh), with what
# asks niri there asking Hyprland. Sourced, with "self" set to the path of the
# test.
# shellcheck shell=bash disable=SC2154

source "$(dirname -- "$(dirname -- "$self")")/shell/lib.sh"

# The first monitor of the Hyprland.
first=WAYLAND-1

# enter_hyprland "$@": outside, restarts the test inside a Hyprland, or skips
# it if a tool is missing, those named in "needs" included. Inside, sets up a
# work directory as for the tests of the shell, with settings for the first
# monitor.
enter_hyprland() {
    local tool
    if [[ ${1-} != --* ]]; then
        [[ -n ${XDG_RUNTIME_DIR-} ]] || skip "XDG_RUNTIME_DIR is not set"
        for tool in qs ccorral jq flock setpriv wtype ${needs-}; do
            command -v "$tool" >/dev/null || skip "$tool not found"
        done
        exec "$root/tests/hyprland/hyprland.sh" -- bash "$self" --inside
    fi
    enter_nested --inside
    export GAMESNACK_DEBUG=1 QT_QPA_PLATFORM=wayland
    # A library of five games which only leave a mark.
    "$root/tests/ui/sample-library.sh" 5 || die "no sample library"
    local library=$XDG_CACHE_HOME/gamesnack/library.json
    jq --arg marker "$work/started" 'map(.launch = ["touch", $marker])' "$library" >"$work/library"
    cp "$work/library" "$library"
    configure '{"output":"WAYLAND-1","autoNavigation":false}'
}

# configure JSON: GameSnack's settings, before it is started.
configure() {
    printf '%s\n' "$1" >"$settings"
}

die() {
    printf 'FAILED: %s\n--- at lines: %s\n--- layers: %s\n--- monitors: %s\n--- clients: %s\n--- log:\n' "$1" \
        "${BASH_LINENO[*]}" "$(hyprctl -j layers 2>&1 | jq -c . 2>&1)" \
        "$(hyprctl -j monitors 2>&1 | jq -c '[.[] | {name, focused, activeWorkspace, specialWorkspace}]' 2>&1)" \
        "$(hyprctl -j clients 2>&1 | jq -c '[.[] | {address, title, monitor, workspace}]' 2>&1)"
    cat "$log"
    printf -- '--- probe:\n'
    cat "$probe_log"
    printf -- '--- hyprland:\n'
    grep -a -E 'ERR|CRIT' "$HYPRLAND_LOG" | tail -n 20
    exit 1
}

# layers NAMESPACE: "MONITOR LEVEL" for each of its surfaces; 1 is the bottom
# layer.
layers() {
    hyprctl -j layers | jq -r --arg ns "$1" 'to_entries[] | .key as $monitor | .value.levels | to_entries[]
        | .key as $level | .value[] | select(.namespace == $ns) | "\($monitor) \($level)"'
}

# Hyprland does not say what a layer surface asks of the keyboard.
surface_up() {
    [[ $(layers gamesnack) == "${1-$first} 1" ]]
}

no_surface() {
    [[ -z $(layers gamesnack) ]]
}

key_surface_up() {
    [[ $(layers gamesnack-keys) == "${1-$first} 1" ]]
}

no_key_surface() {
    [[ -z $(layers gamesnack-keys) ]]
}

no_windows() {
    hyprctl -j clients | jq -e 'all(.title == "gamesnack-test-probe")' >/dev/null ||
        die "$1: GameSnack opened a window"
}

probe_window() {
    hyprctl -j clients | jq -e '.[] | select(.title == "gamesnack-test-probe") | .address'
}

probe_focused() {
    hyprctl -j activewindow | jq -e '.title == "gamesnack-test-probe"' >/dev/null
}

# dispatch LUA
dispatch() {
    [[ $(hyprctl dispatch "$1") == ok ]] || die "hyprctl dispatch $1"
}

# workspace N: shows it on the focused monitor.
workspace() {
    dispatch "hl.dsp.focus({ workspace = $1 })"
}

focus_monitor() {
    dispatch "hl.dsp.focus({ monitor = \"$1\" })"
}

focused_monitor() {
    hyprctl -j monitors | jq -r '.[] | select(.focused) | .name'
}

monitor_is() {
    [[ $(focused_monitor) == "$1" ]]
}

keyboards() {
    lines "$log" "nav has the keyboard"
}

# came_on SEEN: automatic mode has got the keyboard once more than SEEN times.
came_on() {
    wait_for "automatic mode to get the keyboard" more_than "$1" "$log" "nav has the keyboard"
    status_is '.nav' || die "automatic mode is not on"
}

# stays_off WHAT: nothing turns navigation mode on within several debounce times.
stays_off() {
    local end=$((${EPOCHREALTIME/[.,]/} + 600000))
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

# popup FOCUS: a layer surface of another process which asks for the
# keyboard that way, as a launcher does, and gets it.
popup() {
    popup_log=$work/popup.log
    : >"$popup_log"
    POPUP_FOCUS=$1 qs --path "$root/tests/mango/popup" >>"$popup_log" 2>&1 </dev/null &
    popup_pid=$!
    pids+=("$popup_pid")
    wait_for "the popup to get the keyboard" grep -qF "popup: has the keyboard" "$popup_log"
}

popup_call() {
    qs ipc --path "$root/tests/mango/popup" call popup "$@"
}

popup_gets_the_keys() {
    local seen got
    seen=$("$cli" status | jq .selected)
    got=$(lines "$popup_log" "popup: key 16777236")
    press Right
    wait_for "the popup to get Right" more_than "$got" "$popup_log" "popup: key 16777236"
    status_is ".selected == $seen" || die "a key for the popup reached GameSnack"
}

popup_gone() {
    [[ -z $(layers test-popup) ]]
}

# And until Hyprland has seen it go.
kill_popup() {
    kill "$popup_pid"
    wait "$popup_pid" || true
    wait_for "the popup to be gone" popup_gone
}

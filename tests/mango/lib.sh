# Shared by the tests of GameSnack inside a real, headless Mango (mango.sh).
# What the tests of the shell have (../shell/lib.sh), with what asks niri there
# asking Mango. Sourced, with "self" set to the path of the test.
# shellcheck shell=bash disable=SC2154

source "$(dirname -- "$(dirname -- "$self")")/shell/lib.sh"

# The first monitor of the headless Mango.
first=HEADLESS-1

# enter_mango "$@": outside, restarts the test inside a headless Mango, or skips
# it if a tool is missing, those named in "needs" included. Inside, sets up a
# work directory as for the tests of the shell, with settings for the first
# monitor.
enter_mango() {
    local tool
    if [[ ${1-} != --* ]]; then
        [[ -n ${XDG_RUNTIME_DIR-} ]] || skip "XDG_RUNTIME_DIR is not set"
        for tool in qs ccorral jq flock setpriv wtype ${needs-}; do
            command -v "$tool" >/dev/null || skip "$tool not found"
        done
        exec "$root/tests/mango/mango.sh" -- bash "$self" --inside
    fi
    enter_nested --inside
    export GAMESNACK_DEBUG=1 QT_QPA_PLATFORM=wayland
    # A library of five games which only leave a mark.
    "$root/tests/ui/sample-library.sh" 5 || die "no sample library"
    local library=$XDG_CACHE_HOME/gamesnack/library.json
    jq --arg marker "$work/started" 'map(.launch = ["touch", $marker])' "$library" >"$work/library"
    cp "$work/library" "$library"
    configure '{"output":"HEADLESS-1","autoNavigation":false}'
}

# configure JSON: GameSnack's settings, before it is started.
configure() {
    printf '%s\n' "$1" >"$settings"
}

die() {
    printf 'FAILED: %s\n--- at lines: %s\n--- layers: %s\n--- monitor: %s\n--- clients: %s\n--- log:\n' "$1" \
        "${BASH_LINENO[*]}" "$(mmsg get all-layers 2>&1)" \
        "$(mmsg get all-monitors 2>&1 | jq -c '[.monitors[] | {name, active, active_tags, active_client}]' 2>&1)" \
        "$(mmsg get all-clients 2>&1 | jq -c '[.clients[] | {id, title, monitor, tags, is_focused}]' 2>&1)"
    cat "$log"
    printf -- '--- probe:\n'
    cat "$probe_log"
    printf -- '--- mango:\n'
    grep -a -E 'ERROR|WARN' "$MANGO_LOG" | tail -n 20
    exit 1
}

# layers NAMESPACE: "MONITOR LAYER" for each of its surfaces.
layers() {
    mmsg get all-layers | jq -r --arg ns "$1" '.layers[] | select(.name == $ns) | "\(.monitor) \(.layer)"'
}

# Mango does not say what a layer surface asks of the keyboard.
surface_up() {
    [[ $(layers gamesnack) == "${1-$first} bottom" ]]
}

no_surface() {
    [[ -z $(layers gamesnack) ]]
}

key_surface_up() {
    [[ $(layers gamesnack-keys) == "${1-$first} bottom" ]]
}

no_key_surface() {
    [[ -z $(layers gamesnack-keys) ]]
}

no_windows() {
    mmsg get all-clients | jq -e '.clients | all(.title == "gamesnack-test-probe")' >/dev/null ||
        die "$1: GameSnack opened a window"
}

probe_window() {
    mmsg get all-clients | jq -e '.clients[] | select(.title == "gamesnack-test-probe") | .id'
}

probe_focused() {
    mmsg get focusing-client | jq -e '.title == "gamesnack-test-probe"' >/dev/null
}

# watchers: the PIDs of the "mmsg watch" of this run alone, known by their
# runtime directory: never those of a Mango of the session.
watchers() {
    local pid
    for pid in $(pgrep -f '^mmsg watch all-'); do
        ! grep -qzxF -- "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR" "/proc/$pid/environ" 2>/dev/null || echo "$pid"
    done
}

# tag N: shows that tag of the focused monitor.
tag() {
    mmsg dispatch "view,$1" >/dev/null
}

focus_monitor() {
    mmsg dispatch "focusmon,^$1\$" >/dev/null
}

focused_monitor() {
    mmsg get all-monitors | jq -r '.monitors[] | select(.active) | .name'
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

# popup FOCUS [LAYER]: a layer surface of another process which asks for the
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

# And until Mango has seen it go: an exclusive one keeps the keys until then.
kill_popup() {
    kill "$popup_pid"
    wait "$popup_pid" || true
    wait_for "the popup to be gone" popup_gone
}

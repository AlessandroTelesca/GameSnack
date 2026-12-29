# Shared by the tests of the shell, which run inside a nested niri. Sourced,
# with "self" set to the path of the test.
# shellcheck shell=bash disable=SC2154

root=$(dirname -- "$(dirname -- "$(dirname -- "$self")")")
cli=$root/bin/gamesnack

skip() {
    printf 'skipped: %s\n' "$1"
    exit 77
}

# set_design NAME: for a test which checks what one design looks like or where
# it puts things. Before GameSnack is started.
set_design() {
    local json
    json=$(jq -c --arg design "$1" '.design = $design' "$settings")
    printf '%s\n' "$json" >"$settings"
}

# enter_nested "$@": outside, restarts the test inside a nested niri, or skips it
# if a tool is missing, those named in "needs" included. Inside, sets up a work
# directory with settings for the nested output and a sample library.
enter_nested() {
    local tool
    if [[ ${1-} != --* ]]; then
        [[ -n ${XDG_RUNTIME_DIR-} ]] || skip "XDG_RUNTIME_DIR is not set"
        # Only a nested niri which is to be seen needs a session.
        [[ ${GAMESNACK_TEST_VISIBLE-} != 1 || -n ${WAYLAND_DISPLAY-} ]] || skip "no Wayland session"
        for tool in niri qs ccorral jq flock setpriv ${needs-}; do
            command -v "$tool" >/dev/null || skip "$tool not found"
        done
        exec "$root/tests/nested/nested.sh" -- bash "$self" --inside
    fi

    export NO_COLOR=1
    work=$(mktemp -d)
    log=$work/log
    probe_log=$work/probe.log
    floor_log=$work/floor.log
    pids=()
    app=""
    probe_pid=""
    : >"$log"
    : >"$probe_log"
    : >"$floor_log"
    trap cleanup EXIT

    export XDG_CONFIG_HOME=$work/config
    settings=$XDG_CONFIG_HOME/gamesnack/settings.json
    mkdir -p "${settings%/*}"
    # Tests of automatic navigation mode switch it on themselves.
    # GAMESNACK_TEST_SETTINGS: more members, to run a test with other settings.
    printf '{"output":"winit","autoNavigation":false%s}\n' "${GAMESNACK_TEST_SETTINGS:+,$GAMESNACK_TEST_SETTINGS}" \
        >"$settings"

    # Never the library of the user running the tests, nor their favorites and
    # artwork.
    export XDG_CACHE_HOME=$work/cache
    export XDG_DATA_HOME=$work/data
    # Nor what DankMaterialShell keeps there, which the design "dms" reads.
    export XDG_STATE_HOME=$work/statehome
    state=$XDG_DATA_HOME/gamesnack/state.json
    mkdir -p "$XDG_CACHE_HOME" "$XDG_DATA_HOME"
    # Never a real fetch: no test may reach the network.
    export GAMESNACK_ARTWORK_SCRIPT=$work/artwork.sh
    : >"$GAMESNACK_ARTWORK_SCRIPT"
    # No scans, which would replace the sample with what is installed. Tests of
    # the scanner use adapters of their own; should a scan run anyway, it finds
    # none, and no Steam.
    # No gamepad helper, so that no pad that is plugged in reaches a test. The
    # controller tests stand their own in.
    export GAMESNACK_PAD=$work/no-pad
    export GAMESNACK_NO_SCAN=1
    export GAMESNACK_ADAPTERS_DIR=$work/adapters GAMESNACK_STEAM_ROOT=$work/no-steam
    mkdir -p "$GAMESNACK_ADAPTERS_DIR"
    if [[ -x $root/tests/ui/sample-library.sh ]]; then
        "$root/tests/ui/sample-library.sh" || die "no sample library"
    fi
}

cleanup() {
    local pid
    for pid in "${pids[@]}"; do
        kill "$pid" 2>/dev/null || true
    done
    wait 2>/dev/null || true
    rm -f -- "$XDG_RUNTIME_DIR/gamesnack.${WAYLAND_DISPLAY//\//_}.lock"
    rm -rf -- "$work"
}

die() {
    printf 'FAILED: %s\n--- at lines: %s\n--- layers: %s\n--- log:\n' "$1" "${BASH_LINENO[*]}" \
        "$(niri msg --json layers 2>&1)"
    cat "$log"
    printf -- '--- probe:\n'
    cat "$probe_log"
    printf -- '--- floor:\n'
    cat "$floor_log"
    exit 1
}

# wait_for DESCRIPTION COMMAND [ARGS...]
wait_for() {
    local what=$1 deadline=$((SECONDS + 10))
    shift
    until "$@"; do
        ((SECONDS < deadline)) || die "timed out waiting for $what"
        sleep 0.02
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

# layers NAMESPACE
layers() {
    niri msg --json layers | jq -c --arg ns "$1" '[.[] | select(.namespace == $ns)]'
}

# The visible surface: exactly one, on the bottom layer, never with the keyboard.
surface_up() {
    [[ $(layers gamesnack) == '[{"namespace":"gamesnack","output":"winit","layer":"Bottom","keyboard_interactivity":"None"}]' ]]
}

no_surface() {
    [[ $(layers gamesnack) == '[]' ]]
}

# The surface that takes the keys during navigation mode.
key_surface_up() {
    [[ $(layers gamesnack-keys) == '[{"namespace":"gamesnack-keys","output":"winit","layer":"Bottom","keyboard_interactivity":"OnDemand"}]' ]]
}

no_key_surface() {
    [[ $(layers gamesnack-keys) == '[]' ]]
}

# GameSnack draws layer surfaces only. A normal window would show up in bars
# and task switchers.
no_windows() {
    niri msg --json windows |
        jq -e --argjson app "${app:-0}" 'all(.title == "gamesnack-test-probe" and .pid != $app)' >/dev/null ||
        die "$1: GameSnack opened a window: $(niri msg --json windows)"
}

# log_clean [TEXT...]: no warnings or errors in the log, other than lines
# containing one of the texts.
log_clean() {
    local text allowed=()
    for text in "$@"; do
        allowed+=(-e "$text")
    done
    ((${#allowed[@]})) || allowed=(-e "gamesnack: nothing is allowed")
    # The first grep -v: two Quickshells started from one directory at the same
    # moment fight over a symlink, which is harmless.
    if grep -E '^ *(.\[[0-9;]*m)* *(WARN|ERROR|CRITICAL|FATAL)' "$log" |
        grep -vE 'ERROR quickshell\.paths: Could not create path symlink .* File exists' |
        grep -vF "${allowed[@]}"; then
        die "warnings or errors in the log"
    fi
}

# lines FILE TEXT: how many lines of FILE contain TEXT.
lines() {
    grep -cF -- "$2" "$1" || true
}

logged() {
    grep -qF -- "$1" "$log"
}

# more_than COUNT FILE TEXT
more_than() {
    (($(lines "$2" "$3") > $1))
}

# app_path, if set, is the PATH of GameSnack alone.
start() {
    PATH=${app_path:-$PATH} "$cli" run >>"$log" 2>&1 </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
}

stop() {
    kill "$app"
    wait "$app" || true
}

# Turns navigation mode on and waits until the keys arrive.
nav_on() {
    local seen
    seen=$(lines "$log" "nav has the keyboard")
    expect 0 "" nav on
    wait_for "the keyboard" more_than "$seen" "$log" "nav has the keyboard"
}

# nav_ended REASON: waits for navigation mode to be over, for that reason.
nav_ended() {
    wait_for "navigation mode to end" status_is '.nav | not'
    [[ $(grep -F 'gamesnack: nav o' "$log" | tail -n 1) == *"nav off: $1" ]] ||
        die "navigation mode did not end with: $1"
    wait_for "the key surface to go away" no_key_surface
}

# The compositor does not send a keymap equal to the last one again, so a surface
# that has just got the keyboard would read the key code of wtype with its own
# keymap, where it is Escape. A spare key, which nothing listens to, keeps each
# keymap unlike the one before. (Not F14, which a text field takes for Undo.)
presses=0
spare() {
    presses=$((presses + 1))
    spare_key=F$((13 + 2 * (presses % 2)))
}

press() {
    local key
    for key in "$@"; do
        spare
        wtype -k "$spare_key" -k "$key"
    done
}

# chord MODIFIER KEY
chord() {
    spare
    wtype -k "$spare_key" -M "$1" -k "$2" -m "$1"
}

# enter TEXT: typed into GameSnack, to which the keys go.
enter() {
    spare
    wtype -k "$spare_key" -- "$1"
}

# ui_is JQ-FILTER: of what is open. Needs GAMESNACK_DEBUG=1.
ui_is() {
    local reply
    reply=$(debug ui 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

# expect_ui DESCRIPTION JQ-FILTER
expect_ui() {
    local deadline=$((SECONDS + 10))
    until ui_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(debug ui) $(debug view)"
        sleep 0.02
    done
}

probe_window() {
    niri msg --json windows | jq -e '.[] | select(.title == "gamesnack-test-probe") | .id'
}

probe_focused() {
    niri msg --json focused-window | jq -e '.title == "gamesnack-test-probe"' >/dev/null
}

start_probe() {
    typed=""
    : >"$probe_log"
    qs --path "$root/tests/shell/probe" >>"$probe_log" 2>&1 </dev/null &
    probe_pid=$!
    pids+=("$probe_pid")
    wait_for "the probe window" probe_focused
    probe_id=$(probe_window)
}

stop_probe() {
    kill "$probe_pid"
    wait "$probe_pid" || true
    wait_for "the probe to close" probe_gone
}

probe_gone() {
    ! probe_window >/dev/null
}

probe_has() {
    grep -qF -- "probe: text $1 ." "$probe_log"
}

# types TEXT: types it and checks that the probe has now received exactly what
# was typed for it, and none of the keys meant for GameSnack.
types() {
    wtype -- "$1"
    typed+=$1
    wait_for "the probe to read '$typed'" probe_has "$typed"
}

# The debug interface, with GAMESNACK_DEBUG=1.
debug() {
    qs ipc --path "$root/shell" call gamesnack-debug "$@"
}

# view JQ-FILTER: of the category, the list, the selection and the marks.
view_is() {
    local reply
    reply=$(debug view 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

# expect_view DESCRIPTION JQ-FILTER
expect_view() {
    local deadline=$((SECONDS + 10))
    until view_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(debug view)"
        sleep 0.02
    done
}

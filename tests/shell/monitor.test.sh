#!/usr/bin/env bash
# The monitor goes and comes back, changes its mode, scale and rotation, and
# GameSnack starts without it. Inside a headless sway of its own, which can
# take real outputs away and give them back, which a nested niri cannot; a
# script stands for niri and says where its focus is. Sway gives layer surfaces
# on the bottom layer no keyboard: keys are for the other tests. Exit code 77:
# skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"

for tool in sway swaymsg grim qs jq gcc wayland-scanner pkg-config flock setpriv; do
    command -v "$tool" >/dev/null || skip "$tool not found"
done
pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
[[ -n ${XDG_RUNTIME_DIR-} ]] || skip "XDG_RUNTIME_DIR is not set"

work=$(mktemp -d "$XDG_RUNTIME_DIR/gs-sway.XXXXXX")
log=$work/log
probe_log=$work/probe.log
floor_log=$work/floor.log
: >"$log"
: >"$probe_log"
: >"$floor_log"
pids=()
sway=""

end_all() {
    local pid tries
    for pid in "${pids[@]}" $sway; do
        kill "$pid" 2>/dev/null || true
        for ((tries = 0; tries < 100; tries++)); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.05
        done
        kill -KILL "$pid" 2>/dev/null || true
    done
    wait 2>/dev/null || true
    rm -rf --one-file-system -- "${work:?}"
}
trap end_all EXIT

# Nothing below may reach the session this runs in.
export XDG_RUNTIME_DIR=$work/run
mkdir -m 700 "$XDG_RUNTIME_DIR"
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS
# The script below stands for niri, so GameSnack is to take it for niri.
export GAMESNACK_COMPOSITOR=niri
export SWAYSOCK=$work/sway.sock

cat >"$work/sway.conf" <<EOF
xwayland disable
output * bg #000000 solid_color
exec printf '%s\n' "\$WAYLAND_DISPLAY" >$work/display
EOF
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 sway -c "$work/sway.conf" >"$work/sway.log" 2>&1 </dev/null &
sway=$!
for ((i = 0; i < 200; i++)); do
    [[ -s $work/display && -S $SWAYSOCK ]] && break
    kill -0 "$sway" 2>/dev/null || break
    sleep 0.05
done
[[ -s $work/display && -S $SWAYSOCK ]] || skip "no headless sway here: $(tail -n 3 "$work/sway.log")"
WAYLAND_DISPLAY=$(<"$work/display")
export WAYLAND_DISPLAY QT_QPA_PLATFORM=wayland

sm() {
    swaymsg -q "$@" || die "swaymsg $*"
}
sm create_output

export XDG_CONFIG_HOME=$work/config XDG_CACHE_HOME=$work/cache XDG_DATA_HOME=$work/data
export XDG_STATE_HOME=$work/statehome
settings=$XDG_CONFIG_HOME/gamesnack/settings.json
mkdir -p "${settings%/*}" "$XDG_CACHE_HOME" "$XDG_DATA_HOME"
printf '{"output":"HEADLESS-2"}\n' >"$settings"
"$root/tests/ui/sample-library.sh" --art 6
export GAMESNACK_NO_SCAN=1 GAMESNACK_PAD=$work/no-pad GAMESNACK_DEBUG=1
export GAMESNACK_ARTWORK_SCRIPT=$work/artwork.sh GAMESNACK_ADAPTERS_DIR=$work/adapters
: >"$GAMESNACK_ARTWORK_SCRIPT"
export GAMESNACK_MONITOR_TRIAL_MS=3000 GAMESNACK_LAUNCH_WAIT_MS=4000

# The stand-in for niri: its event stream is what is written into a fifo.
export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
mkfifo "$FAKE_DIR/events"
exec 7<>"$FAKE_DIR/events"
: >"$FAKE_DIR/calls"
cat >"$FAKE_DIR/niri" <<'FAKE'
#!/usr/bin/env bash
[[ $* != "msg --json event-stream" ]] || exec cat "$FAKE_DIR/events"
printf '%s\n' "$*" >>"$FAKE_DIR/calls"
[[ $* != "msg --json focused-output" ]] || printf '{"name":"%s"}\n' "$(<"$FAKE_DIR/focused")"
FAKE
chmod +x "$FAKE_DIR/niri"

# outputs FOCUSED OUTPUT...: what niri says from now on: these, each with an
# empty workspace, and no window.
outputs() {
    local focused=$1
    shift
    printf '%s' "$focused" >"$FAKE_DIR/focused"
    jq -nc --arg focused "$focused" '{WorkspacesChanged: {workspaces: [$ARGS.positional | to_entries[]
        | {id: (.key + 1), output: .value, is_active: true, is_focused: (.value == $focused)}]}}' \
        --args "$@" >&7
    echo '{"WindowsChanged":{"windows":[]}}' >&7
}

gcc_vpointer() {
    local protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
    wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
    wayland-scanner private-code "$protocol" "$work/protocol.c"
    # shellcheck disable=SC2046  # several words
    gcc -Wall -Wextra -Werror -D_DEFAULT_SOURCE -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" \
        "$work/protocol.c" $(pkg-config --cflags --libs wayland-client)
}
gcc_vpointer

# click OUTPUT X Y: a point of that output. The pointer counts from the corner
# of the box around all of them.
click() {
    local width height x y
    read -r width height x y < <(swaymsg -t get_outputs -r | jq -r --arg name "$1" '
        [.[] | select(.active) | .rect] as $all | (.[] | select(.name == $name) | .rect) as $one
        | ($all | map(.x) | min) as $left | ($all | map(.y) | min) as $top
        | "\(($all | map(.x + .width) | max) - $left) \(($all | map(.y + .height) | max) - $top) \($one.x - $left) \($one.y - $top)"')
    "$work/vpointer" "$width" "$height" move $((x + $2)) $((y + $3)) click
}

report() {
    debug report 2>/dev/null | grep -m1 '^{'
}

page() {
    debug page 2>/dev/null | grep -m1 -E '^(\{|null)'
}

# click_in OUTPUT REPORTER JQ-PATH: the middle of that rectangle.
click_in() {
    local x y
    wait_for "$3" is "$2" "$3 != null"
    read -r x y < <("$2" | jq -r "$3 | \"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)\"")
    click "$1" "$x" "$y"
}

# is REPORTER JQ-FILTER
is() {
    local reply
    reply=$("$1") && jq -e "$2" <<<"$reply" >/dev/null
}

ui() {
    debug ui 2>/dev/null | grep -m1 '^{'
}

# Whether anything but the black of sway is on that output.
drawn() {
    [[ $(grim -o "$1" -t ppm - | tail -c +24 | tr -d '\0' | head -c 1 | wc -c) == 1 ]]
}

active() {
    swaymsg -t get_outputs -r | jq -r '.[] | select(.active) | .name'
}

# shows_on OUTPUT: GameSnack is there, as large as the output, and on no other.
shows_on() {
    local name size
    wait_for "GameSnack to be shown" status_is '.visible'
    size=$(swaymsg -t get_outputs -r | jq -c --arg name "$1" '.[] | select(.name == $name) | [.rect.width, .rect.height]')
    wait_for "the size $size" is report "[.window.w, .window.h] == $size"
    wait_for "a picture on $1" drawn "$1"
    for name in $(active); do
        [[ $name == "$1" ]] || ! drawn "$name" || die "something is drawn on $name"
    done
}

# Gone altogether: no surface, no keys, nothing open.
hidden() {
    local name
    wait_for "GameSnack to hide" status_is '(.visible or .nav or .settings) | not'
    wait_for "no surface" is report_or_null '. == null'
    [[ $(status_of .search) == "" ]] || die "the search is still on"
    for name in $(active); do
        ! drawn "$name" || die "something is drawn on $name"
    done
}
report_or_null() {
    report || echo null
}
status_of() {
    "$cli" status | jq -r "$1"
}

start_shell() {
    PATH=$FAKE_DIR:$PATH "$cli" run >>"$log" 2>&1 </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
}

# What would take the keyboard or the focus from another monitor.
focus_calls() {
    lines "$FAKE_DIR/calls" "focus-monitor"
}

# A pointer which stays plugged in, or the seat would lose and gain its pointer
# around every click.
"$work/vpointer" 10 10 wait 600000 </dev/null >/dev/null 2>&1 &
pids+=("$!")
# A surface below everything, on the first output, which counts the clicks.
qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
wait_for "the floor" drawn HEADLESS-1

# ------------------------------------------------ started without its monitor

sm output HEADLESS-2 disable
outputs HEADLESS-1 HEADLESS-1
# The floor out of the way, to see that nothing is drawn.
floor=${pids[-1]}
kill "$floor"
wait "$floor" || true
start_shell
status_is '(.visible or .nav) | not' || die "shown without its monitor: $("$cli" status)"
sleep 0.5
! drawn HEADLESS-1 || die "drawn on the other monitor"
# It comes: GameSnack is there, and the keys once the focus is.
sm output HEADLESS-2 enable
outputs HEADLESS-1 HEADLESS-1 HEADLESS-2
shows_on HEADLESS-2
status_is '.nav | not' || die "navigation mode although the focus is elsewhere"
outputs HEADLESS-2 HEADLESS-1 HEADLESS-2
wait_for "automatic mode" status_is '.nav'

# ------------------------------------------------ it goes with all open

"$cli" settings
wait_for "the page" status_is '.settings'
debug setSearch a >/dev/null
wait_for "the search" status_is '.search == "a"'
sm output HEADLESS-2 disable
outputs HEADLESS-1 HEADLESS-1
hidden
# No mask and no surface is left: a click on the other monitor reaches what is
# there.
qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
floor=$!
pids+=("$floor")
wait_for "the floor" drawn HEADLESS-1
click HEADLESS-1 300 300
wait_for "the click on the other monitor" grep -qF "floor: click 300 300" "$floor_log"
kill "$floor"
wait "$floor" || true

sm output HEADLESS-2 enable
outputs HEADLESS-1 HEADLESS-1 HEADLESS-2
shows_on HEADLESS-2
status_is '(.nav or .settings) | not' || die "open again: $("$cli" status)"
outputs HEADLESS-2 HEADLESS-1 HEADLESS-2
wait_for "automatic mode" status_is '.nav'
(($(focus_calls) == 0)) || die "the focus was moved: $(<"$FAKE_DIR/calls")"

# ------------------------------------------------ mode, scale, rotation, order

for change in "mode 1280x1024" "scale 2" "scale 1.5" "scale 1 mode 1920x1080" "transform 90" "transform 0" \
    "pos 3000 200"; do
    # shellcheck disable=SC2086  # several words
    sm output HEADLESS-2 $change
    shows_on HEADLESS-2
    # Everything that takes the pointer is within it.
    wait_for "everything on screen after '$change'" is report \
        '.window as $w | [.play, .settings, .cards[].hit] | all(.x >= 0 and .y >= 0 and .x + .w <= $w.w and .y + .h <= $w.h)'
done
# Powered off and on, as by an idle daemon: the output stays, and so does all.
sm output HEADLESS-2 power off
status_is '.visible and .nav' || die "gone while powered off"
sm output HEADLESS-2 power on
shows_on HEADLESS-2

# ------------------------------------------------ a launch is waiting

click_in HEADLESS-2 report .play
wait_for "the launch" logged "gamesnack: launch sample:0"
sm output HEADLESS-2 disable
outputs HEADLESS-1 HEADLESS-1
hidden
sm output HEADLESS-2 enable
outputs HEADLESS-1 HEADLESS-1 HEADLESS-2
shows_on HEADLESS-2
is ui '.launching == "sample:0"' || die "the launch is forgotten: $(ui)"
(($(lines "$log" "gamesnack: launch ") == 1)) || die "launched again"
wait_for "the end of the wait" is ui '.launching == ""'

# ------------------------------------------------ a new monitor is on trial

outputs HEADLESS-2 HEADLESS-1 HEADLESS-2
wait_for "automatic mode" status_is '.nav'
"$cli" settings
click_in HEADLESS-2 page '(.rows[] | select(.id == "monitor") | .rect)'
click_in HEADLESS-2 page '(.rows[] | select(.id == "output:HEADLESS-1") | .rect)'
wait_for "the trial" is page '.sub == "confirm"'
shows_on HEADLESS-1
sm output HEADLESS-1 disable
outputs HEADLESS-2 HEADLESS-2
hidden
# Unanswered: back to the one it came from.
wait_for "the way back" jq -e '.output == "HEADLESS-2"' "$settings"
shows_on HEADLESS-2
sm output HEADLESS-1 enable
outputs HEADLESS-2 HEADLESS-1 HEADLESS-2
shows_on HEADLESS-2

# ------------------------------------------------ all monitors go

sm output HEADLESS-1 disable
sm output HEADLESS-2 disable
outputs ""
wait_for "GameSnack to hide" status_is '(.visible or .nav) | not'
kill -0 "$app" 2>/dev/null || die "GameSnack ended without a monitor"
sm output HEADLESS-2 enable
outputs HEADLESS-2 HEADLESS-2
shows_on HEADLESS-2
wait_for "automatic mode" status_is '.nav'
# Another in its place, of another name: not the one configured.
sm output HEADLESS-2 unplug
sm create_output
outputs HEADLESS-3 HEADLESS-3
sm output HEADLESS-1 enable
hidden

# Sway gives the keys to no surface on the bottom layer, so what asks for them
# gives up; and the tests' second handler comes before the first has gone.
log_clean "gamesnack: nav: no keyboard focus" "gamesnack: nav: niri msg could not" \
    "Handler was registered but will not be used"
kill "$app"
wait "$app" || true

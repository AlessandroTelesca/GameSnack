#!/usr/bin/env bash
# "light" of the design "modern", inside a nested niri: "pulse" glows round the
# whole edge at once and ends, "breathe" goes up and down on one thing at a time
# for as long as it is selected and stops while GameSnack is put away, covered or
# without animations, "still" does nothing, "circle" runs its lap; and how many
# frames each draws at rest. The lap of "circle" is in modern.test.sh. Exit code
# 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="grim magick wtype gcc wayland-scanner pkg-config"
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

export GAMESNACK_DEBUG=1 GAMESNACK_LAUNCH_WAIT_MS=1500
# A pulse slow enough to be looked at, and a breath of 6 s.
export GAMESNACK_LIGHT_SLOW=2
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 5
# Without the wallpaper and art behind, what is beside a card changes only by
# its light.
printf '{"output":"winit","autoNavigation":false,"design":"modern","backdrop":0}\n' >"$settings"

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
pointer() {
    "$work/vpointer" "$out_width" "$out_height" "$@"
}

s() {
    qs ipc --path "$root/shell" call gamesnack-settings "$@"
}

# set_to PATCH: and waits until it is saved and in effect.
set_to() {
    s change "$1" >/dev/null
    local deadline=$((SECONDS + 10)) reply
    until reply=$(s get | grep -m1 '^{') && jq -e '(.busy | not) and .error == "" and .ignored == []' <<<"$reply" >/dev/null; do
        ((SECONDS < deadline)) || die "setting $1: $reply"
        sleep 0.03
    done
}

report() {
    debug report | grep -m1 '^{'
}

shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.03
    done
}

lights() {
    debug lights | grep -m1 '^{'
}

laps() {
    lights | jq .count
}

more_laps() {
    (($(laps) > $1))
}

# dark DESCRIPTION: no light is running.
dark() {
    local deadline=$((SECONDS + 10))
    until [[ $(lights | jq .running) == 0 ]]; do
        ((SECONDS < deadline)) || die "$1: a light does not end: $(lights)"
        sleep 0.05
    done
}

breath() {
    s breath | grep -m1 '^{'
}

breath_is() {
    local reply
    reply=$(breath 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_breath() {
    local deadline=$((SECONDS + 10))
    until breath_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(breath) $(report)"
        sleep 0.03
    done
}

# The selected cover as it is drawn: {x,y,w,h}.
chosen() {
    report | jq -c '.selectedId as $id | .cards[] | select(.id == $id) | .drawn'
}

# of_rect RECT: the filter which says that it breathes there.
of_rect() {
    jq -r '"(.rect != null and ((.rect.x - \(.x)) | fabs) <= 2 and ((.rect.y - \(.y)) | fabs) <= 2 and ((.rect.w - \(.w)) | fabs) <= 2 and ((.rect.h - \(.h)) | fabs) <= 2)"' <<<"$1"
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# rate WHAT: frames in 4 s, once it has settled; sets "drawn".
rate() {
    sleep 2
    local before
    before=$(frames)
    sleep 4
    drawn=$(($(frames) - before))
    printf '%s: %d frames in 4 s (%s a second)\n' "$1" "$drawn" "$(jq -n "$drawn / 4")"
}

rest() {
    rate "$1"
    ((drawn == 0)) || die "$1: frames were drawn at rest"
}

mkdir "$work/wall"
cat >"$work/wall/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-floor"
        color: "#101010"
    }
}
QML
qs --path "$work/wall" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the wallpaper" floor_up

WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
expect_shown "the games" '.count == 5'
pointer move 3 3
nav_on
debug select 1 >/dev/null
expect_shown "the second" '.selected == 1'

# brightness X Y: of the pixel there, 0 to 255, all colours together.
brightness() {
    grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | awk '{ print $1 + $2 + $3 }'
}

# beside: of one pixel outside the middle of each side of the selected cover.
beside() {
    local x y w h
    read -r x y w h < <(chosen | jq -r '"\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
    grim -t ppm "$work/shot.ppm"
    local point
    for point in "$((x + w / 2)),$((y - 8))" "$((x + w / 2)),$((y + h + 7))" "$((x - 8)),$((y + h / 2))" \
        "$((x + w + 7)),$((y + h / 2))"; do
        magick "$work/shot.ppm" -format "%[fx:int(255*(p{$point}.r+p{$point}.g+p{$point}.b))] " info:
    done
    echo
}

# ------------------------------------------------------------------ circle

dark "at the start"
breath_is '.rect == null and .wanting == 0' || die "something breathes as circle: $(breath)"
rest "circle, at rest"

# ------------------------------------------------------------------ pulse

set_to '{"light": "pulse"}'
dark "pulse chosen"
sleep 0.5
read -ra still < <(beside)
before=$(laps)
press Right
expect_shown "the third" '.selected == 2 and (.cards | all((.drawn.x - .hit.x | fabs) < 1))'
(($(laps) > before)) || die "no pulse as a cover is selected: $(lights)"
# Over the whole edge at once: all four sides, in one picture.
all=""
for _ in {1..40}; do
    read -ra now < <(beside)
    if ((now[0] > still[0] + 30 && now[1] > still[1] + 30 && now[2] > still[2] + 30 && now[3] > still[3] + 30)); then
        all=yes
        break
    fi
    [[ $(lights | jq .running) != 0 ]] || break
done
[[ -n $all ]] || die "pulse: not round the whole edge: ${now[*]}, at rest ${still[*]}"
dark "the pulse"
rest "pulse, after it has run"
sleep 0.3
read -ra now < <(beside)
for i in 0 1 2 3; do
    ((now[i] < still[i] + 20 && now[i] > still[i] - 20)) || die "pulse does not end: ${now[*]}, at rest ${still[*]}"
done
breath_is '.rect == null' || die "something breathes as pulse"

# ------------------------------------------------------------------ still

set_to '{"light": "still"}'
before=$(laps)
press Right Left
press Return
expect_ui "the end of the launch" '.launching == ""'
(($(laps) == before)) || die "still: a light ran: $(lights)"
breath_is '.rect == null' || die "something breathes as still"
nav_on
rest "still, at rest"

# ------------------------------------------------------------------ breathe

before=$(laps)
set_to '{"light": "breathe"}'
debug select 1 >/dev/null
expect_shown "the second" '.selected == 1 and (.cards | all((.drawn.x - .hit.x | fabs) < 1))'
expect_breath "the selected cover breathes" ".cover and .wanting == 1 and $(of_rect "$(chosen)")"
rate "breathe, on a cover"
# A thirtieth of a second a step: no more than that, and not much less.
((drawn >= 60 && drawn <= 130)) || die "breathe: $drawn frames in 4 s"
(($(laps) == before)) || die "breathe: a light ran on arrival: $(lights)"

# Up and down, from its brightest to its dimmest.
low=1 high=0
for _ in {1..40}; do
    level=$(breath | jq .level)
    low=$(jq -n "[$low, $level] | min") high=$(jq -n "[$high, $level] | max")
    sleep 0.15
done
printf 'breathe: between %s and %s\n' "$low" "$high"
jq -en "$low < 0.3 and $high > 0.9" >/dev/null || die "breathe: only between $low and $high"
# And seen: beside the cover, brighter at one time than at another.
least=1000 most=0
for _ in {1..16}; do
    read -ra now < <(beside)
    ((now[0] >= least)) || least=${now[0]}
    ((now[0] <= most)) || most=${now[0]}
    sleep 0.35
done
printf 'breathe: above the cover between %d and %d\n' "$least" "$most"
((most - least > 60)) || die "breathe: hardly to be seen: $least to $most"

# It follows the selection, one at a time.
press Right
expect_shown "the third" '.selected == 2 and (.cards | all((.drawn.x - .hit.x | fabs) < 1))'
expect_breath "the next cover" ".cover and .wanting == 1 and $(of_rect "$(chosen)")"

# A button under the pointer takes it from the cover, and gives it back.
gear=$(report | jq -c .settings)
read -r x y < <(jq -r '"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"' <<<"$gear")
pointer move "$x" "$y"
expect_breath "the button under the pointer" "(.cover | not) and .wanting == 2 and $(of_rect "$gear")"
pointer move 3 3
expect_breath "the cover again" ".cover and .wanting == 1"

# A press has its flash.
before=$(laps)
press Return
expect_ui "the end of the launch" '.launching == ""'
(($(laps) > before)) || die "no flash for a press: $(lights)"
nav_on

# Behind the settings page it goes on, so that the choice is seen; the tabs have
# it while the keys are on them.
press s
expect_ui "the page" '.settings'
expect_breath "behind the page" ".cover and .wanting == 1"
press Home Up
expect_breath "on the tabs" "(.cover | not) and .wanting == 2"
press Escape
expect_ui "no page" '.settings | not'
expect_breath "the cover after the page" ".cover and .wanting == 1"

# Out of navigation mode only what is under the pointer.
expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
expect_breath "out of navigation mode" '.rect == null'
dark "out of navigation mode"
rest "breathe, out of navigation mode"
read -r x y < <(chosen | jq -r '"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
expect_breath "under the pointer" ".cover and $(of_rect "$(chosen)")"
pointer move 3 3
expect_breath "the pointer away" '.rect == null'

# Put away.
nav_on
expect_breath "back in navigation mode" '.cover'
expect 0 "" hide
wait_for "GameSnack to be put away" status_is '.hidden'
expect_breath "put away" '.rect == null and .wanting == 0'
rest "breathe, put away"
expect 0 "" show
wait_for "GameSnack to be back" status_is '.hidden | not'
nav_on
expect_breath "back" '.cover'

# Under a window, also with the keys asked for.
start_probe
nav_ended "focus lost"
expect_breath "under a window" '.rect == null'
nav_on
expect_breath "under a window with the keys" '.rect == null and .wanting == 0'
rest "breathe, under a window"
expect 0 "" nav off
stop_probe
nav_on
expect_breath "the window gone" '.cover'

# Without animations, and in another design.
set_to '{"animations": false}'
expect_breath "no animations" '.rect == null and .wanting == 0'
before=$(laps)
press Right
(($(laps) == before)) || die "a light without animations: $(lights)"
rest "breathe without animations"
set_to '{"animations": null}'
expect_breath "animations again" '.cover'
set_to '{"design": "dms"}'
expect_breath "another design" '.rect == null and .wanting == 0'
rest "breathe in dms"
set_to '{"design": "modern", "light": null}'
dark "circle again"
breath_is '.rect == null' || die "still breathing as circle"
before=$(laps)
press Right
wait_for "the lap of circle" more_laps "$before"
dark "the lap"
rest "circle again"

press Escape
nav_ended escape
stop
log_clean "gamesnack: library: " "gamesnack: activate "

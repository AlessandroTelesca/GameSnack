#!/usr/bin/env bash
# Putting GameSnack away and bringing it back, inside a nested niri: by the
# arrow beside the gear and by the handle at the right edge, with a virtual
# pointer, and by the command. What is left while it is away takes no click but
# the handle's, draws nothing, holds no keyboard and runs no pad helper; it
# stays away over a restart and a crash. A script stands in for gamesnack-pad.
# Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep gcc wayland-scanner pkg-config grim magick"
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
export GAMESNACK_NOTICE_MS=2000 GAMESNACK_LAUNCH_WAIT_MS=3000

# A helper which says that there is a pad and passes on what is written into a
# fifo.
export FAKE_PAD=$work/fake-pad
mkdir "$FAKE_PAD"
mkfifo "$FAKE_PAD/fifo"
exec 8<>"$FAKE_PAD/fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'PAD'
#!/usr/bin/env bash
exec 3<>"$FAKE_PAD/fifo"
trap 'exit 0' TERM
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do
    printf '%s\n' "$line"
done
PAD
chmod +x "$GAMESNACK_PAD"

# Six games with art. The first cannot be started, the second says that it was.
"$root/tests/ui/sample-library.sh" --art 6
library=$XDG_CACHE_HOME/gamesnack/library.json
jq --arg marker "$work/started" '.[0].launch = ["/no/such/program"]
    | .[1].launch = ["sh", "-c", "sleep 1; : >\"$1\"", "sh", $marker]' "$library" >"$work/library.json"
cp -- "$work/library.json" "$library"

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

pointer() {
    "$work/vpointer" "$width" "$height" "$@"
}

report() {
    debug report 2>/dev/null | grep -m1 '^{'
}

# shows JQ-FILTER
shows() {
    local reply
    reply=$(report) && jq -e "$1" <<<"$reply" >/dev/null
}

# middle JQ-PATH: "X Y" of something in the report.
middle() {
    report | jq -r "$1 | \"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)\""
}

# The handle: where its middle is, and the top and bottom of what takes a
# click, on a screen of this height.
handle_place() {
    read -r handle_y handle_top handle_bottom < <(awk -v h="$height" 'BEGIN {
        bar = int(h * 0.09 + 0.5); top = int(h * 0.15 - bar / 2 + 0.5) - 12
        print int(h * 0.15 + 0.5), top, top + bar + 24 }')
}
handle_place

handle_up() {
    [[ $(layers gamesnack-handle) == '[{"namespace":"gamesnack-handle","output":"winit","layer":"Bottom","keyboard_interactivity":"None"}]' ]]
}

no_handle() {
    [[ $(layers gamesnack-handle) == '[]' ]]
}

kept() {
    jq -e '.putAway == true' "$state" >/dev/null 2>&1
}

# GameSnack is away: nothing but the handle, and nothing which goes with it.
away() {
    wait_for "$1: hidden" status_is '.hidden and (.visible or .nav or .settings or (.search != "") | not)'
    wait_for "$1: the surface to go" no_surface
    wait_for "$1: the handle" handle_up
    wait_for "$1: the key surface to go" no_key_surface
    wait_for "$1: the pad helper to end" no_helper
    # A change which follows another is written within 200 ms.
    wait_for "$1: kept" kept
    no_windows "$1"
}

# GameSnack is there, all of it.
back() {
    wait_for "$1: shown" status_is '(.hidden | not) and .visible'
    wait_for "$1: the handle to go" no_handle
    wait_for "$1: the surface" surface_up
    wait_for "$1: the picture" shows '.art == "hero" and .logo and .count == 6 and (.cards | length) > 1
        and (.stow.x + .stow.w) <= .window.w'
    no_windows "$1"
}

no_helper() {
    ! pgrep -f "$work/pad" >/dev/null
}

pad_is() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

activations() {
    lines "$log" "gamesnack: activate "
}

# passes X Y: a click and the wheel there reach the surface below.
passes() {
    local clicks wheels all
    all=$(activations)
    clicks=$(lines "$floor_log" "floor: click $1 $2")
    wheels=$(lines "$floor_log" "floor: wheel $1 $2")
    pointer move "$1" "$2" click
    wait_for "a click at $1,$2 to go through" more_than "$clicks" "$floor_log" "floor: click $1 $2"
    pointer move "$1" "$2" scroll 1
    wait_for "the wheel at $1,$2 to go through" more_than "$wheels" "$floor_log" "floor: wheel $1 $2"
    (($(activations) == all)) || die "a click at $1,$2 activated a game"
}

# The way in is over, and clicks count.
in_place() {
    wait_for "the way in" shows '.stow != null'
    sleep 0.6
}

click_stow() {
    local x y
    in_place
    read -r x y < <(middle .stow)
    pointer move "$x" "$y" click
}

click_handle() {
    pointer move $((width - 1)) "$handle_y" click
}

# The screen with the pointer out of the way, once it holds still.
snapshot() {
    local try
    pointer move $((width / 2)) $((height / 4))
    grim -t ppm "$work/shot-new"
    for try in {1..40}; do
        sleep 0.2
        mv "$work/shot-new" "$work/shot-old"
        grim -t ppm "$work/shot-new"
        if cmp -s "$work/shot-old" "$work/shot-new"; then
            mv "$work/shot-new" "$1"
            return
        fi
    done
    die "the screen does not hold still (try $try)"
}

# same_picture WAS DESCRIPTION: nothing is missing: at most 1 in 1000 pixels
# differ.
same_picture() {
    local differ
    snapshot "$work/now.ppm"
    differ=$(magick compare -metric AE -fuzz 3% "$1" "$work/now.ppm" null: 2>&1 || true)
    differ=${differ%% *}
    awk -v d="$differ" -v most=$((width * height / 1000)) 'BEGIN { exit !(d + 0 <= most) }' ||
        die "$2: $differ pixels differ"
}

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up

for command in hide show toggle; do
    expect 1 "*not running in this session" "$command"
done
expect 0 "*hide *show *toggle *" help

# ------------------------------------------------ the arrow and the handle

start
wait_for "the surface" surface_up
no_handle || die "a handle beside GameSnack"
back "at the start"
status_is '.nav | not' || die "navigation mode although it is off"

# The arrow is the outermost in the row, where the gear was, and as large.
margin=$(awk -v w="$width" 'BEGIN { print int(w * 0.055 + 0.5) }')
shows ".stow.x + .stow.w == $width - $margin and .settings.x + .settings.w < .stow.x
    and .stow.y == .settings.y and .stow.w == .settings.w and .stow.h == .settings.h
    and ([.bar.chips[].rect, .bar.search | select(. != null) | .x + .w] | max) < .settings.x" ||
    die "the arrow: $(report)"

in_place
snapshot "$work/shown.ppm"
read -r -a former < <(report | jq -r '[.play, .cards[0].hit, .cards[1].hit, .bar.search, .bar.chips[0].rect,
    .settings, .stow | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"] | join(" ")')
click_stow
away "by the arrow"
for ((i = 0; i < ${#former[@]}; i += 2)); do
    passes "${former[i]}" "${former[i + 1]}"
done

# The handle takes clicks up to the very edge, and no further around than it
# says. Beside it they go through.
passes $((width - 21)) "$handle_y"
passes $((width - 1)) $((handle_top - 2))
passes $((width - 1)) $((handle_bottom + 1))
away "clicks beside the handle"
# Keys reach a window.
start_probe
press Right
typed+="<Right>"
wait_for "the key to reach the window" probe_has "$typed"
types a
stop_probe
for point in "$((width - 1)) $handle_y" "$((width - 20)) $handle_y" "$((width - 1)) $((handle_top + 1))" \
    "$((width - 1)) $((handle_bottom - 2))"; do
    read -r x y <<<"$point"
    "$cli" hide
    away "before a click at $point"
    pointer move "$x" "$y" click
    back "by the handle at $point"
done
same_picture "$work/shown.ppm" "after coming back"

# Quick double clicks end where one would.
in_place
read -r x y < <(middle .stow)
pointer move "$x" "$y" click click
away "a double click on the arrow"
pointer move $((width - 1)) "$handle_y" click click
back "a double click on the handle"

# ------------------------------------------------ the command

expect 0 "" hide
away "hide"
expect 0 "" hide
away "hide again"
expect 0 "" show
back "show"
expect 0 "" show
expect 0 "" toggle
away "toggle"
expect 0 "" toggle
back "toggle again"
expect 64 "*takes no arguments*" hide now

# Turned round on the way, and many times over: nothing gets lost.
for i in 1 2 3 4 5; do
    "$cli" hide
    "$cli" show
    "$cli" hide
    sleep 0.0$i
    "$cli" show
done
back "after rounds"
in_place
same_picture "$work/shown.ppm" "after rounds"
for i in 1 2 3; do
    "$cli" hide
    away "round $i"
    "$cli" show
    back "round $i"
    in_place
done
same_picture "$work/shown.ppm" "after whole rounds"

# What was open is closed: the settings page, the search and the facts.
expect 0 "" settings
wait_for "the page" status_is '.settings'
expect 0 "" hide
away "with the page open"
expect 0 "" show
back "after the page"
status_is '(.nav or .settings) | not' || die "open again: $("$cli" status)"
debug setSearch a >/dev/null
read -r x y < <(middle .more)
in_place
pointer move "$x" "$y" click
expect_ui "the facts and a search" '.details and .search == "a"'
expect 0 "" hide
away "with the facts open"
expect 0 "" show
back "after the facts"
expect_ui "closed" '(.details or .searching | not) and .search == ""'

# "nav" and "settings" bring it back first.
"$cli" hide
away "before nav"
expect 0 "" nav off
status_is '.hidden' || die "nav off brought it back"
expect 0 "" nav on
back "nav on"
wait_for "the keys" key_surface_up
status_is '.nav' || die "nav on: $("$cli" status)"
"$cli" hide
away "before nav toggle"
expect 0 "" nav
back "nav toggle"
status_is '.nav' || die "nav toggle: $("$cli" status)"
"$cli" hide
away "before settings"
expect 0 "" settings
back "settings"
wait_for "the page" status_is '.nav and .settings'
wait_for "the page to be there" bash -c "qs ipc --path '$root/shell' call gamesnack-debug page | grep -q '^{'"
expect 0 "" nav off
nav_ended command

# ------------------------------------------------ what was started goes on

debug select 1 >/dev/null
wait_for "the second game" shows '.selected == 1'
in_place
read -r x y < <(middle .play)
pointer move "$x" "$y" click
wait_for "the launch" logged "gamesnack: launch sample:1"
"$cli" hide
away "while a game starts"
wait_for "the game" test -e "$work/started"

# A start which failed is said when GameSnack is back, however long after.
"$cli" show
back "for the failed start"
in_place
debug setCategory all >/dev/null
debug select "$(debug view | grep -m1 '^{' | jq '.ids | index("sample:0")')" >/dev/null
wait_for "the first game" shows '.selectedId == "sample:0"'
read -r x y < <(middle .play)
pointer move "$x" "$y" click
wait_for "the message" shows '.toast.reason == "program is not installed"'
"$cli" hide
away "with the message"
sleep 2.5
"$cli" show
back "after a failed start"
shows '.toast.reason == "program is not installed"' || die "the message is gone: $(report)"
wait_for "the message to go" shows '.toast == null'

# ------------------------------------------------ navigation mode and the pad

stop
printf '{"output":"winit"}\n' >"$settings"
start
wait_for "automatic mode" status_is '.nav'
wait_for "a pad that acts" pad_is '.mayAct'
debug select 0 >/dev/null
keyboards=$(lines "$log" "nav has the keyboard")
click_stow
away "in automatic mode"
nav_ended "put away"
sleep 0.5
status_is '.nav | not' || die "automatic mode while hidden"

click_handle
back "from automatic mode"
wait_for "automatic mode again" more_than "$keyboards" "$log" "nav has the keyboard"
status_is '.nav' || die "no automatic mode: $("$cli" status)"
press Right
wait_for "the keys to work" status_is '.selected == 1'
wait_for "the pad again" pad_is '.mayAct'
printf '%s\n' "press right" "release right" >&8
wait_for "the pad to work" status_is '.selected == 2'

# Left with Escape or "nav off", it comes by itself again after coming back.
expect 0 "" nav off
"$cli" hide
away "after nav off"
"$cli" show
back "after nav off"
wait_for "automatic mode after nav off" status_is '.nav'
"$cli" hide
away "in automatic mode, by the command"
"$cli" show
back "by the command"
wait_for "automatic mode after hide" status_is '.nav'

# A window over it: the click is the window's, and no key or button is ours.
"$cli" hide
away "before a window"
start_probe
niri msg action set-column-width 100%
covered() {
    niri msg --json windows | jq -e --argjson width "$width" '.[0].layout.window_size[0] > $width * 0.9' >/dev/null
}
wait_for "the window to cover the handle" covered
seen=$(lines "$probe_log" "probe: click")
pointer move $((width - 30)) "$handle_y" click
wait_for "the window to get the click" more_than "$seen" "$probe_log" "probe: click"
"$cli" show
back "under a window"
status_is '.nav | not' || die "navigation mode under a window"
probe_focused || die "showing took the focus from the window"
"$cli" hide
probe_focused || die "hiding took the focus from the window"
stop_probe
away "after the window"

# ------------------------------------------------ kept

stop
: >"$log"
# Not a flash of the library: its surface is never made.
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
away "after a restart"
grep -q 'get_layer_surface(.*"gamesnack-handle")' "$work/wire" || die "no handle on the wire"
! grep -q 'get_layer_surface(.*"gamesnack")' "$work/wire" || die "the library was shown at the start"

# Left alone: no frame, hardly any CPU time.
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
cpu() {
    awk '{ sub(/.*\) /, ""); print ($12 + $13 + $14 + $15) * 1000 / '"$(getconf CLK_TCK)"' }' "/proc/$app/stat"
}
sleep 3
drawn=$(frames)
used=$(cpu)
sleep 10
drawn=$(($(frames) - drawn))
used=$(($(cpu) - used))
printf 'hidden, 10 s: %d ms of CPU and %d frames\n' "$used" "$drawn"
((drawn == 0)) || die "$drawn frames while hidden"
((used <= 100)) || die "more than 1% of a core while hidden"

# Back again, it comes to rest as well. Qt draws once more some 4 s after the
# keys were first taken.
click_handle
back "from the handle after a restart"
grep -q 'get_layer_surface(.*"gamesnack")' "$work/wire" || die "no surface on the wire"
sleep 6
drawn=$(frames)
sleep 3
drawn=$(($(frames) - drawn))
((drawn == 0)) || die "$drawn frames at rest after coming back"
"$cli" hide
away "again"

kill -SEGV "$app"
status=0
wait "$app" || status=$?
((status == 139)) || die "a crash ended with status $status"
start
away "after a crash"

# The file says it, also when changed from outside; anything but true is shown.
for value in false '"yes"' 1 null; do
    jq -n "{version: 1, putAway: $value}" >"$state"
    back "putAway $value"
    jq -n '{version: 1, putAway: true}' >"$state"
    wait_for "hidden again by the file" handle_up
    wait_for "the surface to go" no_surface
done
stop
rm -- "$state"
start
wait_for "the surface" surface_up
no_handle || die "hidden without a state file"

# ------------------------------------------------ monitors

"$cli" hide
away "before the monitor changes"
printf '{"output":"no-such-output"}\n' >"$settings"
wait_for "no handle without the output" no_handle
status_is '.hidden and (.visible | not)' || die "without the output: $("$cli" status)"
expect 1 "*nothing is shown*" show
status_is '(.hidden or .visible) | not' || die "show without the output: $("$cli" status)"
no_surface || die "a surface without its output"
expect 0 "" hide
status_is '.hidden' || die "hide without the output"
printf '{"output":"winit"}\n' >"$settings"
away "the output is back"

# Another scale: the handle moves with it.
full=$width
niri msg output winit scale 1.25
rescaled() {
    read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
    ((width < full))
}
wait_for "the new scale" rescaled
handle_place
sleep 0.5
click_handle
back "after another scale"
"$cli" hide
away "at another scale"
niri msg output winit scale 1
unscaled() {
    read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
    ((width == full))
}
wait_for "the old scale" unscaled
handle_place

# A bar at the right edge: the handle stands beside it.
mkdir "$work/bar"
cat >"$work/bar/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        anchors { top: true; bottom: true; right: true }
        implicitWidth: 40
        exclusiveZone: 40
        color: "#202020"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
    }
}
QML
qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
bar=$!
pids+=("$bar")
bar_up() { [[ $(layers test-bar) != '[]' ]]; }
wait_for "the bar" bar_up
sleep 0.5
passes $((width - 40 - 21)) "$handle_y"
pointer move $((width - 41)) "$handle_y" click
back "beside a bar"
shows ".window.w == $width - 40 and .stow.x + .stow.w <= .window.w" || die "beside a bar: $(report)"
"$cli" hide
away "beside a bar"
kill "$bar"
wait "$bar" || true

# ------------------------------------------------ every shape of window

# Bars leave GameSnack a window of that size.
mkdir "$work/bars"
cat >"$work/bars/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    component Bar: PanelWindow {
        required property int size
        visible: size > 0
        color: "#202020"
        exclusiveZone: size
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
    }

    Bar {
        size: Number(Quickshell.env("BAR_RIGHT"))
        anchors { top: true; bottom: true; right: true }
        implicitWidth: size
    }

    Bar {
        size: Number(Quickshell.env("BAR_BOTTOM"))
        anchors { left: true; right: true; bottom: true }
        implicitHeight: size
    }
}
QML

# The arrow outermost and the gear beside it, everything else of the row and the
# message left of them, and all of it within the window.
fits() {
    wait_for "$1: the row fits" shows '. as $r | .stow.x + .stow.w <= .window.w and .settings.x + .settings.w < .stow.x
        and ([.bar.chips[].rect, .bar.later, .bar.search, .bar.field.rect | select(. != null)
            | .x >= 0 and .x + .w <= $r.settings.x] | all)
        and (.toast == null or .toast.rect.y + .toast.rect.h <= $r.settings.y
            or .toast.rect.x + .toast.rect.w <= $r.settings.x)'
}

"$cli" show
back "before the shapes"
for shape in "360 $height" "$((height * 9 / 16)) $height" "800 450"; do
    read -r w h <<<"$shape"
    BAR_RIGHT=$((width - w)) BAR_BOTTOM=$((height - h)) qs --path "$work/bars" >>"$work/bars.log" 2>&1 </dev/null &
    bars=$!
    pids+=("$bars")
    wait_for "a window of $w x $h" shows ".window == {w: $w, h: $h}"
    in_place
    fits "$shape"
    # With the message of a failed start as well.
    debug select "$(debug view | grep -m1 '^{' | jq '.ids | index("sample:0")')" >/dev/null
    wait_for "the first game" shows '.selectedId == "sample:0"'
    read -r x y < <(middle .play)
    pointer move "$x" "$y" click
    wait_for "the message" shows '.toast != null'
    fits "$shape, with the message"
    wait_for "the message to go" shows '.toast == null'
    kill "$bars"
    wait "$bars" || true
    wait_for "the whole window" shows ".window.w == $width"
done

# ------------------------------------------------ animations

"$cli" show
back "before the animations"
stop
# A slide long enough to be looked at, and turned round.
export GAMESNACK_FADE_MS=3000
start
wait_for "the surface" surface_up
"$cli" hide
sleep 0.5
surface_up || die "gone at once, although animations are on"
handle_up || die "no handle on the way out"
"$cli" show
wait_for "the handle to go" no_handle
sleep 3.5
back "turned round on the way out"
"$cli" hide
away "slowly"
"$cli" show
sleep 1
"$cli" hide
away "turned round on the way in"
printf '{"output":"winit","animations":false}\n' >"$settings"
# Without animations it is there, or gone, at once.
sleep 0.5
"$cli" show
sleep 0.4
surface_up || die "not there without animations"
shows '.stow != null' || die "no arrow"
read -r x y < <(middle .stow)
pointer move "$x" "$y" click
sleep 0.4
no_surface || die "still there without animations: $(layers gamesnack)"
away "by the arrow without animations"
click_handle
back "without animations"

no_windows "at the end"
log_clean "gamesnack: cannot launch sample:0" "gamesnack: library: "
stop

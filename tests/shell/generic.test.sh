#!/usr/bin/env bash
# Under a compositor GameSnack has no adapter for: the desktop is drawn, the
# mouse and "gamesnack nav" work and games start; navigation mode never turns
# itself on, niri is never asked, the log stays quiet and nothing is drawn at
# rest. The compositor is a nested niri of which GameSnack alone is not told:
# it has no socket to it and another desktop's name, and a "niri" in its PATH
# records whoever calls it. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype gcc wayland-scanner pkg-config"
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
read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
# Automatic navigation mode is wanted, and there is to be none.
printf '{"output":"winit","autoNavigation":true}\n' >"$settings"
"$root/tests/ui/sample-library.sh" 5
library=$XDG_CACHE_HOME/gamesnack/library.json
jq --arg marker "$work/started" 'map(.launch = ["touch", $marker])' "$library" >"$work/library"
cp "$work/library" "$library"

mkdir "$work/fake"
: >"$work/niri-calls"
cat >"$work/fake/niri" <<FAKE
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'$work/niri-calls'
exit 1
FAKE
chmod +x "$work/fake/niri"

# generic [VARIABLE=VALUE...]: GameSnack, told nothing of niri.
generic() {
    env -u NIRI_SOCKET -u MANGO_INSTANCE_SIGNATURE -u GAMESNACK_COMPOSITOR XDG_CURRENT_DESKTOP=river "$@" \
        PATH="$work/fake:$PATH" "$cli" run >>"$log" 2>"$work/wire" </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
    wait_for "the surface" surface_up
}

# stays_off WHAT: nothing turns navigation mode on within several debounce times.
stays_off() {
    local end=$((${EPOCHREALTIME/[.,]/} + 500000))
    while ((${EPOCHREALTIME/[.,]/} < end)); do
        status_is '.nav | not' || die "$1: navigation mode came on"
        sleep 0.02
    done
    no_key_surface || die "$1: a key surface"
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# at_rest WHAT: no frame is drawn and no line logged for 4 s.
at_rest() {
    local drew said
    sleep 2
    drew=$(frames)
    said=$(wc -l <"$log")
    sleep 4
    printf '%s: %d frames in 4 s\n' "$1" $(($(frames) - drew))
    (($(frames) == drew)) || die "$1: frames were drawn at rest"
    (($(wc -l <"$log") == said)) || die "$1: the log grows at rest"
}

# The log goes to stdout, the protocol to stderr.
WAYLAND_DEBUG=client generic
(($(frames) > 0)) || die "no frames were counted at all"
stays_off "an empty desktop"
(($(lines "$log" "gamesnack: no support for this compositor") == 1)) || die "the adapter is not the generic one"
at_rest "generic at rest"

# Asked for: the keys, and on-demand.
nav_on
key_surface_up || die "not an on-demand key surface"
press Right
wait_for "Right" status_is '.selected == 1'
press Escape
nav_ended escape
stays_off "after Escape"
"$cli" nav toggle
wait_for "toggled on" status_is '.nav'
"$cli" nav toggle
nav_ended command

# A window which opens takes the keys, which ends the mode.
nav_on
start_probe
nav_ended "focus lost"
stop_probe
stays_off "after the window"

# The settings page, with no hotkeys to set.
"$cli" settings
wait_for "the page" status_is '.settings and .nav'
press Escape
wait_for "the page to close" status_is '.settings | not'
"$cli" nav off
nav_ended command

# The mouse: the play button starts the game.
read -r x y < <(debug report | grep -m1 '^{' | jq -r '.play | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
"$work/vpointer" "$width" "$height" move "$x" "$y" click
wait_for "the game to start" test -e "$work/started"
wait_for "the activation" logged "gamesnack: activate "
stays_off "after a start"

"$cli" hide
wait_for "put away" status_is '.hidden'
"$cli" show
wait_for "back" surface_up
saved_as() {
    jq -e ".putAway == $1" "$state" >/dev/null 2>&1
}
wait_for "that to be saved" saved_as false
[[ ! -s $work/niri-calls ]] || die "niri was called: $(cat "$work/niri-calls")"
no_windows "at the end"
stop
wait_for "the surface to go away" no_surface
log_clean

# Hyprland, for which there is no adapter yet, gets the same one.
: >"$log"
generic XDG_CURRENT_DESKTOP=Hyprland
(($(lines "$log" "gamesnack: no support for this compositor") == 1)) || die "Hyprland: not the generic adapter"
stays_off "Hyprland"
nav_on
press Escape
nav_ended escape
[[ ! -s $work/niri-calls ]] || die "Hyprland: niri was called: $(cat "$work/niri-calls")"
stop
log_clean

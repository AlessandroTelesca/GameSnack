#!/usr/bin/env bash
# "light" of the design "modern", inside a nested niri: "circle" and "glow" play
# once on the card which becomes the selected one, and for nothing else; "still"
# never; no button has a light, only a plain outline; nothing is drawn at rest;
# and what older versions have written is read as "glow". Exit code 77: skipped.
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
# A light slow enough to be looked at: the glow takes 6 s.
export GAMESNACK_LIGHT_SLOW=2
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 5
# Without the wallpaper and art behind, what is beside a card or a button changes
# only by what is drawn for it.
printf '{"output":"winit","autoNavigation":false,"design":"modern","backdrop":0}\n' >"$settings"

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
pointer() {
    "$work/vpointer" "$out_width" "$out_height" "$@"
}

s() {
    qs ipc --path "$root/shell" call gamesnack-settings "$@"
}

# get_is FILTER: of what the settings are.
get_is() {
    local reply
    reply=$(s get 2>/dev/null | grep -m1 '^{') && jq -e "(.busy | not) and .error == \"\" and .ignored == [] and ($1)" <<<"$reply" >/dev/null
}

expect_get() {
    local deadline=$((SECONDS + 10))
    until get_is "$2"; do
        ((SECONDS < deadline)) || die "$1: $(s get)"
        sleep 0.03
    done
}

# set_to PATCH JQ-FILTER: and waits until it is saved and in effect.
set_to() {
    s change "$1" >/dev/null
    expect_get "setting $1" "$2"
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

# The cards have come to where they go.
still_cards() {
    expect_shown "$1" '.cards | all((.drawn.x - .hit.x | fabs) < 1 and (.drawn.h - .hit.h | fabs) < 1)'
}

lights() {
    debug lights | grep -m1 '^{'
}

plays() {
    lights | jq .count
}

selected_id() {
    debug view | grep -m1 '^{' | jq -r .selectedId
}

# dark DESCRIPTION: no light is running.
dark() {
    local deadline=$((SECONDS + 20))
    until [[ $(lights | jq .running) == 0 ]]; do
        ((SECONDS < deadline)) || die "$1: a light does not end: $(lights)"
        sleep 0.05
    done
}

# none BEFORE DESCRIPTION: nothing has played since there were BEFORE.
none() {
    sleep 0.4
    (($(plays) == $1)) || die "$2: the light played again: $(lights)"
}

# once BEFORE QUICK DESCRIPTION: since there were BEFORE, one has played, for the
# selected game, quick or not.
once() {
    local deadline=$((SECONDS + 10))
    until (($(plays) > $1)); do
        ((SECONDS < deadline)) || die "$3: nothing has played: $(lights)"
        sleep 0.03
    done
    sleep 0.4
    lights | jq -e --argjson at "$1" --argjson quick "$2" --arg id "$(selected_id)" \
        '.count == $at + 1 and (.started[-1] | .name == $id and .quick == $quick)' >/dev/null ||
        die "$3: not once, for $(selected_id): $(lights)"
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# rest WHAT: no frames in 4 s, once it has settled.
rest() {
    dark "$1"
    sleep 2
    local before drawn
    before=$(frames)
    sleep 4
    drawn=$(($(frames) - before))
    printf '%s: %d frames in 4 s\n' "$1" "$drawn"
    ((drawn == 0)) || die "$1: frames were drawn at rest"
}

page_is() {
    local reply
    reply=$(debug page 2>/dev/null | grep -m1 '^{') && jq -e "$1" <<<"$reply" >/dev/null
}

# Navigation mode, whether it is on already or not.
keys() {
    status_is .nav || nav_on
}

# choose INDEX: selects it, and waits for the cards to stand.
choose() {
    debug select "$1" >/dev/null
    expect_shown "game $1" ".selected == $1"
    still_cards "game $1"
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
(($(frames) > 0)) || die "no frames were counted at all"
pointer move 3 3

# brightness X Y: of the pixel there, all colours together, 0 to 765.
brightness() {
    grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | awk '{ print $1 + $2 + $3 }'
}

# The selected cover as it is drawn: "x y w h".
chosen() {
    report | jq -r '.selectedId as $id | .cards[] | select(.id == $id) | .drawn
        | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"'
}

middle() {
    jq -r '"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"' <<<"$1"
}

# ------------------------------------------------------------------ one play for one selection

# A category which lacks most of them, so that switching to it selects another.
debug toggleFavorite sample:1 >/dev/null
expect_view "a favorite" '.favorites == ["sample:1"]'

[[ $(plays) == 0 ]] || die "a light as GameSnack starts: $(lights)"
rest "circle, as it starts"

for way in circle glow; do
    set_to "{\"light\": \"$way\"}" ".theme.light == \"$way\""
    before=$(plays)
    keys
    none "$before" "$way: navigation mode on"
    press Right
    once "$before" false "$way: the next game"
    still_cards "$way"
    rest "$way, after it has played"

    # Nothing but another game plays it again.
    before=$(plays)
    expect 0 "" nav off
    wait_for "navigation mode to end" status_is '.nav | not'
    keys
    press i
    expect_ui "the facts" '.details'
    press Escape
    expect_ui "no facts" '.details | not'
    press s
    expect_ui "the page" '.settings'
    press Escape
    expect_ui "no page" '.settings | not'
    none "$before" "$way: navigation mode, the facts and the settings page"
    expect 0 "" hide
    wait_for "GameSnack to be put away" status_is '.hidden'
    expect 0 "" show
    wait_for "GameSnack to be back" status_is '.hidden | not'
    none "$before" "$way: put away and shown again"
    keys
    for patch in '{"cardSize": 0.8}' '{"selectedSize": 1.2}' '{"outline": 0.5}' '{"cardPosition": "top"}' \
        '{"animations": false}' '{"design": "dms"}'; do
        key=$(jq -r 'keys[0]' <<<"$patch")
        set_to "$patch" ".$key == $(jq -c ".$key" <<<"$patch")"
        set_to "{\"$key\": null}" 'true'
        [[ $key != design ]] || set_to '{"design": "modern"}' '.design == "modern"'
        still_cards "$way: after $key"
        none "$before" "$way: $key changed"
    done
    set_to "{\"light\": \"still\"}" '.theme.light == "still"'
    set_to "{\"light\": \"$way\"}" ".theme.light == \"$way\""
    none "$before" "$way: the light itself changed"
    # On the card which is selected already.
    read -r x y w h < <(chosen)
    pointer move $((x + w / 2)) $((y + h / 2)) wait 200 move $((x + w / 2 + 3)) $((y + h / 2))
    none "$before" "$way: the pointer on the selected card"
    pointer move 3 3

    # Browsing quickly: one at a time, the last one for where it stops.
    choose 0
    dark "$way: the first"
    before=$(plays)
    press Right Right Right
    wait_for "$way: the fourth game" status_is '.selected == 3'
    sleep 0.3
    [[ $(lights | jq .running) == 1 ]] || die "$way: not one light while browsing: $(lights)"
    lights | jq -e --arg id "$(selected_id)" '.started[-1].name == $id' >/dev/null || die "$way: browsing: $(lights)"
    (($(plays) - before <= 3)) || die "$way: more than one for a game: $(lights)"

    # The pointer selects another one.
    still_cards "$way"
    choose 1
    dark "$way: the second"
    before=$(plays)
    read -r x y < <(report | jq -r '.cards[] | select(.index == 2) | .hit | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
    pointer move "$x" "$y" wait 100 move $((x + 2)) "$y"
    wait_for "$way: the card under the pointer" status_is '.selected == 2'
    once "$before" false "$way: the pointer on another card"
    pointer move 3 3
    dark "$way: the pointer"

    # Another category and a search play where they select another game.
    choose 3
    dark "$way: the fourth"
    changed=0
    for key in Down Down Up Up; do
        before=$(plays)
        was=$(selected_id)
        press "$key"
        sleep 0.5
        if [[ $(selected_id) == "$was" || -z $(selected_id) ]]; then
            none "$before" "$way: a category with the same game"
        else
            once "$before" false "$way: a category with another game"
            changed=$((changed + 1))
        fi
        dark "$way: a category"
    done
    ((changed > 0)) || die "$way: no category selects another game: $(debug view)"
    choose 0
    dark "$way: the first"
    before=$(plays)
    press slash
    expect_ui "the search field" '.searching'
    none "$before" "$way: the search field opens"
    wtype -k "$spare_key" moss
    expect_view "what is found" '.search == "moss" and (.ids | length) == 1'
    sleep 0.4
    lights | jq -e --argjson at "$before" --arg id "$(selected_id)" '.count > $at and .started[-1].name == $id' >/dev/null ||
        die "$way: a search for another game: $(lights)"
    press Escape
    expect_ui "no search" '(.searching | not) and .search == ""'
    dark "$way: the search"

    # A press has its quick one.
    keys
    choose 2
    dark "$way: the third"
    before=$(plays)
    press Return
    once "$before" true "$way: Enter"
    expect_ui "the end of the launch" '.launching == ""'
    dark "$way: Enter"
    before=$(plays)
    keys
    none "$before" "$way: navigation mode again after a launch"
    rest "$way, at rest"
    expect 0 "" nav off
    wait_for "navigation mode to end" status_is '.nav | not'
done

# ------------------------------------------------------------------ the swell

# Up once and down again to where it was, a little beyond the card and nothing
# farther out. Without the ring, so that nothing else is there.
set_to '{"light": "glow", "outline": 0}' '.theme.light == "glow" and .theme.outline == 0'
keys
choose 0
dark "before the swell"
# Of the second card as it will be: looked at once it has played.
choose 1
dark "the second"
read -r x y w h < <(chosen)
reach=$(jq -n "[4, ([24, $h * 0.042] | min | round)] | max")
near=$((y - 3)) far=$((y - reach - 6)) cx=$((x + w / 2))
resting=$(brightness "$cx" "$near") outside=$(brightness "$cx" "$far")
choose 0
dark "the first"
press Right
expect_shown "the second" '.selected == 1'
still_cards "the second"
series=() beyond=()
while [[ $(lights | jq .running) != 0 ]]; do
    series+=("$(brightness "$cx" "$near")")
    beyond+=("$(brightness "$cx" "$far")")
done
printf 'glow: at rest %d, during the swell: %s\n' "$resting" "${series[*]}"
((${#series[@]} >= 8)) || die "glow: too few looks: ${series[*]}"
peak=0 at=0
for i in "${!series[@]}"; do
    ((series[i] <= peak)) || peak=${series[i]} at=$i
    ((beyond[i] <= outside + 4)) || die "glow: reaches farther than $reach: ${beyond[*]}, at rest $outside"
done
((peak > resting + 40)) || die "glow: hardly to be seen: $peak over $resting"
for ((i = 1; i < ${#series[@]}; i++)); do
    if ((i <= at)); then ((series[i] >= series[i - 1] - 6)) || die "glow: not one swell: ${series[*]}"
    else ((series[i] <= series[i - 1] + 6)) || die "glow: not one swell: ${series[*]}"; fi
done
now=$(brightness "$cx" "$near")
((now <= resting + 4 && now >= resting - 4)) || die "glow: does not end where it rests: $now, $resting"
set_to '{"outline": null}' '.theme.outline == 1'

# ------------------------------------------------------------------ still

set_to '{"light": "still"}' '.theme.light == "still"'
before=$(plays)
press Right Left
choose 3
read -r x y < <(report | jq -r '.cards[] | select(.index == 1) | .hit | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y" wait 100 move $((x + 2)) "$y"
wait_for "the card under the pointer" status_is '.selected == 1'
press Return
expect_ui "the end of the launch" '.launching == ""'
none "$before" "still"
pointer move 3 3
keys
rest "still, at rest"

# Without animations, and in another design.
set_to '{"light": "glow", "animations": false}' '.theme.animations == false'
before=$(plays)
press Right
press Return
expect_ui "the end of the launch" '.launching == ""'
none "$before" "without animations"
keys
rest "without animations"
# Each design has its own count.
set_to '{"animations": null, "design": "dms"}' '.theme.design == "dms"'
press Right Left
none 0 "in dms"
rest "in dms"
set_to '{"design": "modern"}' '.theme.design == "modern"'
still_cards "modern again"
none "$before" "back in modern"

# ------------------------------------------------------------------ no light on any button

# Under the pointer and with the focus a plain outline, nothing farther out, and
# nothing plays or moves.
for way in circle glow still; do
    set_to "{\"light\": \"$way\"}" ".theme.light == \"$way\""
    keys
    choose 0
    dark "$way: buttons"
    before=$(plays)
    for path in .settings .stow .more '.bar.chips[1].rect' .bar.search; do
        read -r x y w h < <(report | jq -r "$path"' | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
        pointer move 3 3
        sleep 0.3
        edge=$(brightness $((x + w / 2)) $((y + 1))) out=$(brightness $((x + w / 2)) $((y - 6)))
        pointer move $((x + w / 2)) $((y + h / 2))
        sleep 0.4
        lit=$(brightness $((x + w / 2)) $((y + 1))) after=$(brightness $((x + w / 2)) $((y - 6)))
        ((lit > edge + 80)) || die "$way: no outline on $path under the pointer: $edge, $lit"
        ((after <= out + 4 && after >= out - 4)) || die "$way: a light around $path: $out, $after"
    done
    # Play is filled with the accent: its outline stands off it. With the focus
    # in navigation mode, and under the pointer.
    pointer move 3 3
    read -r x y w h < <(report | jq -r '.play | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
    expect 0 "" nav off
    wait_for "navigation mode to end" status_is '.nav | not'
    sleep 0.4
    off=$(brightness $((x + w / 2)) $((y - 3))) out=$(brightness $((x + w / 2)) $((y - 9)))
    keys
    sleep 0.4
    focused=$(brightness $((x + w / 2)) $((y - 3))) gap=$(brightness $((x + w / 2)) $((y - 1)))
    ((focused > off + 80)) || die "$way: no outline on Play with the focus: $off, $focused"
    ((gap < focused - 80)) || die "$way: no gap between Play and its outline: $gap, $focused"
    ((after = $(brightness $((x + w / 2)) $((y - 9))), after <= out + 4 && after >= out - 4)) ||
        die "$way: a light around Play: $out, $after"
    expect 0 "" nav off
    wait_for "navigation mode to end" status_is '.nav | not'
    pointer move $((x + w / 2)) $((y + h / 2))
    sleep 0.4
    (($(brightness $((x + w / 2)) $((y - 3))) > off + 80)) || die "$way: no outline on Play under the pointer"
    rest "$way, the pointer on Play"
    pointer move 3 3
    keys
    # A press on a button, the pointer and the keys on the rows and tabs.
    read -r x y < <(middle "$(report | jq -c .settings)")
    pointer move "$x" "$y" click
    expect_ui "the page" '.settings'
    press Down Down Home Up Right Left
    press Escape
    expect_ui "no page" '.settings | not'
    pointer move 3 3
    none "$before" "$way: the buttons"
done

# ------------------------------------------------------------------ what older versions wrote

press s
wait_for "the page" page_is '.section == "display"'
row='.rows[] | select(.id == "light")'
for old in pulse breathe; do
    set_to '{"light": "still"}' '.light == "still"'
    jq -c --arg old "$old" '.light = $old' "$settings" >"$work/old.json"
    cp "$work/old.json" "$settings"
    expect_get "$old in the file" '.light == "glow" and .theme.light == "glow"'
    wait_for "$old: the page" page_is "$row"' | .value == "glow"
        and [.choices[].label] == ["Circle", "Glow", "Still"] and [.choices[] | .marked] == [false, true, false]'
    # The next change writes what it is now.
    set_to '{"cardSize": 0.9}' '.cardSize == 0.9 and .light == "glow"'
    [[ $(jq -r .light "$settings") == glow ]] || die "$old stays in the file: $(cat "$settings")"
    set_to '{"cardSize": null}' '.cardSize == 1'
done
! grep -q 'invalid "light"' "$log" || die "an old value is told as a mistake"
press Escape
expect_ui "no page" '.settings | not'

press Escape
nav_ended escape
stop
log_clean "gamesnack: library: " "gamesnack: activate "

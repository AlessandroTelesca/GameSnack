#!/usr/bin/env bash
# What the settings do to what is drawn: every size of the covers in wide,
# portrait, narrow and low windows, the backdrop at both ends and the text on a
# white wallpaper without it, no animations, and nothing drawn at rest in each
# of these. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype"
enter_nested "$@"
# It is the classic design whose looks and places are checked here.
set_design classic

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 9
# One without art and with a long title, in place of a logo.
jq -c 'map(if .id == "sample:2" then .logo = "" | .hero = "" | .cover = ""
    | .title = "The Extraordinarily Long and Winding Chronicle of the Lighthouse Keeper" else . end)' \
    "$library" >"$library.tmp"
mv "$library.tmp" "$library"

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
width=$out_width height=$out_height

report() {
    debug report | grep -m1 '^{'
}

# shows JQ-FILTER: $r in it is the report itself.
shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e ". as \$r | $1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.03
    done
}

# set_to PATCH JQ-FILTER: changes the settings as the page does, and waits until
# they are in effect.
set_to() {
    qs ipc --path "$root/shell" call gamesnack-settings change "$1" >/dev/null
    local deadline=$((SECONDS + 10)) reply
    until reply=$(qs ipc --path "$root/shell" call gamesnack-settings get | grep -m1 '^{') &&
        jq -e "(.busy | not) and .error == \"\" and ($2)" <<<"$reply" >/dev/null; do
        ((SECONDS < deadline)) || die "setting $1: $reply"
        sleep 0.03
    done
}

# Everything in sight, nothing over anything else, the row as it should be.
sound() {
    expect_shown "$1" "
        .window == {w: $width, h: $height}
        and (.cards | length) == ([.count, .places] | min)
        and .places >= 1 and .places <= 5
        and .items <= .places + 2
        and ([.cards[] | select(.index == \$r.selected)] | length) == 1
        and ([.cards[].hit | .x >= 0 and .y >= 0 and .x + .w <= $width and .y + .h <= $height] | all)
        and ([.cards[].hit] as \$c | [range(1; \$c | length) | \$c[.].x >= \$c[. - 1].x + \$c[. - 1].w + \$r.gap] | all)
        and (.cards | all((.drawn.x - .hit.x | fabs) < 1 and (.drawn.y - .hit.y | fabs) < 1
            and (.drawn.w - .hit.w | fabs) < 1))
        and (.infoShown | not) or (.info.y >= 0 and .info.y + .info.h <= .play.y)"
    expect_shown "$1: the bar" "
        (.bar.chips[0].rect // .bar.field.rect // .bar.search) as \$bar
        | .play.y >= 0 and .play.y + .play.h < \$bar.y and \$bar.y + \$bar.h < ([.cards[].hit.y] | min)
        and ([.bar.search, .bar.earlier, .bar.chips[].rect, .bar.later, .play, .more, .hints.rect]
            | map(select(. != null)) | all(.x >= 0 and .y >= 0 and .x + .w <= $width and .y + .h <= $height))
        and (.scroll == null or .hints == null or .hints.rect.y >= .scroll.y + .scroll.h)"
    # The focus ring keeps below the categories.
    expect_shown "$1: the ring" "
        (.bar.chips[0].rect // .bar.field.rect // .bar.search) as \$bar
        | [.cards[] | select(.ring != null) | .drawn.y - .ring.reach - \$bar.y - \$bar.h >= 1] | all"
}

# The facts, with both of their buttons within the panel.
panel_whole() {
    expect_shown "$1: the panel" "
        .details != null and .details.rect.x >= 0 and .details.rect.y >= 0
        and .details.rect.x + .details.rect.w <= $width and .details.rect.y + .details.rect.h <= $height
        and ([.details.favorite, .details.hide, .details.close]
            | all(.y >= \$r.details.rect.y and .y + .h <= \$r.details.rect.y + \$r.details.rect.h))"
}

# A bar of the test reserves what GameSnack shall not have, which makes its
# window smaller; and a white wallpaper, the worst one for text.
mkdir "$work/bar"
cat >"$work/bar/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    component Bar: PanelWindow {
        required property int size
        visible: size > 0
        color: "#202020"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
        exclusiveZone: size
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

    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-wall"
        color: "white"
    }
}
QML

bar_pid=""
# window WIDTH HEIGHT: what is left for GameSnack.
window() {
    [[ -z $bar_pid ]] || { kill "$bar_pid" && wait "$bar_pid" || true; }
    width=$(($1 < out_width ? $1 : out_width))
    height=$(($2 < out_height ? $2 : out_height))
    BAR_RIGHT=$((out_width - width)) BAR_BOTTOM=$((out_height - height)) \
        qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    expect_shown "a window of $width x $height" ".window == {w: $width, h: $height}"
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

ticks() {
    awk '{ sub(/.*\) /, ""); print $12 + $13 }' "/proc/$app/stat"
}

# idle DESCRIPTION: nothing is drawn once what has changed is there.
idle() {
    local frames_before ticks_before used
    sleep 1.5
    frames_before=$(frames)
    ticks_before=$(ticks)
    sleep 4
    used=$((($(ticks) - ticks_before) * 1000 / $(getconf CLK_TCK)))
    printf '%s: %d frames, %d ms of CPU in 4 s\n' "$1" $(($(frames) - frames_before)) "$used"
    (($(frames) == frames_before)) || die "$1: frames were drawn"
    ((used <= 50)) || die "$1: CPU time was used"
}

WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "the art" shows '.count == 9 and .art == "hero" and .logo'
(($(frames) > 0)) || die "no frames were counted at all"

# ------------------------------------------------------------------ the size of the covers

nav_on
for shape in "wide $out_width $out_height" "portrait $((out_height * 9 / 16)) $out_height" \
    "narrow 360 $out_height" "low 800 450"; do
    read -r name w h <<<"$shape"
    window "$w" "$h"
    declare -A card=()
    for size in 1 0.8 1.3; do
        set_to "{\"cardSize\": $size}" ".cardSize == $size"
        sleep 0.3
        for game in 0 2 8; do
            debug select "$game" >/dev/null
            expect_shown "$name, $size: selected" ".selected == $game and .shown == .selectedId"
            sound "$name, size $size, game $game"
        done
        debug select 2 >/dev/null
        press i
        panel_whole "$name, size $size"
        press Escape
        expect_shown "$name, $size: closed" '.details == null'
        # Of an unselected cover.
        debug select 0 >/dev/null
        expect_shown "$name, $size: the first" '.selected == 0'
        sleep 0.3
        card[$size]=$(report | jq '.cards[1].hit.w // .cards[0].hit.w')
        printf '%s %s: cover %s wide, %s places\n' "$name" "$size" "${card[$size]}" "$(report | jq .places)"
    done
    ((card[0.8] < card[1])) || die "$name: not smaller at 0.8"
    ((card[1.3] >= card[1])) || die "$name: smaller at 1.3"
    # Only a low window has no room for larger ones.
    [[ $name == low ]] || ((card[1.3] * 100 >= card[1] * 125)) || die "$name: not larger at 1.3"
done
window "$out_width" "$out_height"
press Escape
nav_ended escape

for size in 0.8 1.3; do
    set_to "{\"cardSize\": $size}" ".cardSize == $size"
    idle "covers at $size"
done
set_to '{"cardSize": null}' '.cardSize == 1'

# ------------------------------------------------------------------ the backdrop

# pixel X Y: as grim sees it.
pixel() {
    grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | tr -s " "
}

art_point() {
    # The right edge: the shade has faded out there at the latest.
    pixel $((width - 4)) $((height * 22 / 100))
}

# contrast_of X Y W H GY: of light text in that box, its brightest pixels,
# against the ground below it, as WCAG has it.
contrast_of() {
    local text ground
    text=$(grim -g "$1,$2 $3x$4" - | luminance | awk '{ a[NR] = $1 } END { print a[int(NR * 0.97)] }')
    ground=$(grim -g "$1,$5 $3x4" - | luminance | awk '{ a[NR] = $1 } END { print a[int(NR * 0.5)] }')
    awk -v f="$text" -v b="$ground" 'BEGIN { printf "%.2f", (f + 0.05) / (b + 0.05) }'
}

# Of each pixel of a picture, sorted.
luminance() {
    magick png:- -depth 8 txt:- | LC_ALL=C awk '
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        NR > 1 { split($2, v, /[(),]/); print 0.2126 * lin(v[2]) + 0.7152 * lin(v[3]) + 0.0722 * lin(v[4]) }' |
        LC_ALL=C sort -g
}

# readable DESCRIPTION: the line of facts against the ground just below it, and
# the ground there as far as a line of facts can reach, which has to carry text
# of the colour of the theme.
readable() {
    command -v grim >/dev/null && command -v magick >/dev/null || return 0
    local x y w h facts line ratio ground end
    read -r x y w h < <(report | jq -r '.info | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
    facts=$(report | jq -r '.facts | length')
    ((facts > 8)) || die "$1: no facts to measure"
    line=$((height > width ? width : height))
    line=$((line * 2 / 100 > 13 ? line * 2 / 100 : 13))
    # As far as the letters go for certain.
    local wide=$((facts * line * 2 / 5))
    ((wide < w)) || wide=$w
    ratio=$(contrast_of "$x" $((y + h - line * 13 / 10)) "$wide" $((line * 13 / 10)) $((y + h + 3)))
    # The brightest of the ground over the whole width, against #f8f6f3.
    ground=$(grim -g "$x,$((y + h + 3)) ${w}x4" - | luminance | awk '{ a[NR] = $1 } END { print a[int(NR * 0.99)] }')
    end=$(awk -v b="$ground" 'BEGIN { printf "%.2f", (0.9228 + 0.05) / (b + 0.05) }')
    printf '%s: text %s:1, ground to the end %s:1\n' "$1" "$ratio" "$end"
    awk -v r="$ratio" -v e="$end" 'BEGIN { exit !(r >= 4.5 && e >= 4.5) }' || die "$1: contrast $ratio, $end"
}

debug select 3 >/dev/null
expect_shown "a game with art" '.shown == "sample:3" and .art == "hero"'
sleep 1
with_art=""
! command -v grim >/dev/null || with_art=$(art_point)
set_to '{"backdrop": 0}' '.backdrop == 0'
expect_shown "no art" '.art == ""'
sleep 1
if command -v grim >/dev/null; then
    [[ $(art_point) == " 255 255 255" ]] || die "not the bare wallpaper: $(art_point) (with art: $with_art)"
    [[ $with_art != " 255 255 255" ]] || die "the art was not drawn before"
fi
debug select 4 >/dev/null
expect_shown "another game" '.shown == "sample:4" and .art == ""'
sleep 1
for shape in "wide $out_width $out_height" "portrait $((out_height * 9 / 16)) $out_height" \
    "narrow 360 $out_height" "low 800 450"; do
    read -r name w h <<<"$shape"
    window "$w" "$h"
    sleep 1
    readable "backdrop 0, $name"
done
window "$out_width" "$out_height"
idle "backdrop 0"
nav_on
idle "backdrop 0 in navigation mode"
# Any backdrop, on any wallpaper, leaves the text as readable.
for backdrop in 0.25 0.75 1; do
    set_to "{\"backdrop\": $backdrop}" ".backdrop == $backdrop"
    expect_shown "art again" '.art == "hero"'
    sleep 1
    readable "backdrop $backdrop"
    idle "backdrop $backdrop"
done
set_to '{"backdrop": null}' '.backdrop == 0.5'
expect_shown "the default" '.art == "hero"'
sleep 1
# There the shade is as it has always been: it fades out to the right, and only
# the letters are sure of their contrast (tests/ui/ground.test.sh).
[[ -z $with_art ]] || { debug select 3 >/dev/null && sleep 1 && [[ $(art_point) == "$with_art" ]]; } ||
    die "not as before: $(art_point) instead of $with_art"
idle "the default backdrop"

# ------------------------------------------------------------------ no animations

set_to '{"animations": false}' '.animations | not'
debug select 0 >/dev/null
expect_shown "the first" '.shown == "sample:0"'
sleep 0.5
# A step is over at once: a few frames, and no more.
before=$(frames)
press Right
expect_shown "the next" '.shown == "sample:1" and .art == "hero"'
sleep 1
steps=$(($(frames) - before))
printf 'a step without animations: %d frames\n' "$steps"
((steps <= 20)) || die "without animations a step drew $steps frames"
idle "without animations"
set_to '{"animations": true}' '.animations'
before=$(frames)
press Right
expect_shown "the next" '.shown == "sample:2"'
sleep 1
printf 'a step with animations: %d frames\n' $(($(frames) - before))
(($(frames) - before > steps + 10)) || die "hardly more frames with animations"
idle "with animations"

press Escape
nav_ended escape
kill "$bar_pid"
wait "$bar_pid" || true
stop
log_clean

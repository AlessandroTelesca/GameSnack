#!/usr/bin/env bash
# How much of the wallpaper is left, on screenshots: with "backdrop" at 1 no
# pixel of the surface depends on it, in every state and also in the middle of a
# crossfade; at the default the art fades into the bare wallpaper; half way the
# ground takes half of it; at 0 it is bare. Nothing is drawn at rest, the text
# stays readable over bright art, dark art does not leave the ground black, the
# facts keep their buttons in a low window, and the sharp picture stays through
# steps, slow and fast, and changes of the output. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="grim magick wtype"
enter_nested "$@"
# It is the classic design whose looks and places are checked here.
set_design classic

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
art=$XDG_CACHE_HOME/gamesnack/art
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 5
# No red in the art of the first three games: red in a picture of the surface is
# then the magenta wallpaper's. The third has a cover only, the fourth nothing,
# the last art as bright as it gets.
magick -size 1920x620 gradient:'#002810'-'#007040' -fill '#003060' -draw 'circle 1500,200 1500,380' \
    -quality 100 "$art/0-hero.jpg"
magick -size 1920x620 gradient:'#00ffc0'-'#0060ff' -fill '#00ffff' -draw 'circle 1300,150 1300,330' \
    -quality 100 "$art/1-hero.jpg"
magick -size 600x900 gradient:'#00c060'-'#002060' -fill '#00e0ff' -draw 'circle 300,300 300,450' \
    -quality 100 "$art/2-cover.jpg"
magick -size 1920x620 xc:white -quality 100 "$art/4-hero.jpg"
jq -c 'map(.logo = "" | if .id == "sample:2" then .hero = ""
    elif .id == "sample:3" then .hero = "" | .cover = "" else . end)' "$library" >"$library.tmp"
mv "$library.tmp" "$library"
cp "$library" "$work/library.json"

# A wallpaper whose colour the test sets. A bar of no colour reserves a strip at
# the top, in which it is always seen, and others can narrow GameSnack's window
# and make it lower.
top=20
mkdir "$work/wall"
cat >"$work/wall/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    property color shade: "#ff00ff"
    property int side: 0
    property int under: 0

    PanelWindow {
        anchors { top: true; left: true; right: true }
        implicitHeight: $top
        exclusiveZone: $top
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
    }

    PanelWindow {
        visible: root.side > 0
        anchors { top: true; bottom: true; right: true }
        implicitWidth: Math.max(1, root.side)
        exclusiveZone: root.side
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-side"
    }

    PanelWindow {
        visible: root.under > 0
        anchors { bottom: true; left: true; right: true }
        implicitHeight: Math.max(1, root.under)
        exclusiveZone: root.under
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-under"
    }

    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-wall"
        color: root.shade
    }

    IpcHandler {
        target: "wall"

        function color(value: string): void {
            root.shade = value;
        }

        function reserve(width: int): void {
            root.side = width;
        }

        function lower(height: int): void {
            root.under = height;
        }
    }
}
QML
qs --path "$work/wall" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
width=$out_width height=$((out_height - top))

report() {
    debug report | grep -m1 '^{'
}

shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 15))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.03
    done
}

set_to() {
    qs ipc --path "$root/shell" call gamesnack-settings change "$1" >/dev/null
    local deadline=$((SECONDS + 10)) reply
    until reply=$(qs ipc --path "$root/shell" call gamesnack-settings get | grep -m1 '^{') &&
        jq -e "(.busy | not) and .error == \"\" and ($2)" <<<"$reply" >/dev/null; do
        ((SECONDS < deadline)) || die "setting $1: $reply"
        sleep 0.03
    done
}

# pixel X Y: of the output, "R G B".
pixel() {
    grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | awk '{ print $1, $2, $3 }'
}

pixel_is() {
    [[ $(pixel "$1" "$2") == "$3" ]]
}

# wallpaper #RRGGBB "R G B": and waits until it is on screen.
wallpaper() {
    qs ipc --path "$work/wall" call wall color "$1" >/dev/null 2>&1
    wait_for "the wallpaper $1" pixel_is 2 5 "$2"
}

magenta() {
    wallpaper '#ff00ff' "255 0 255"
}

# shot FILE: of GameSnack's surface alone.
shot() {
    grim -g "0,$top ${width}x$height" "$1"
}

# Waits until the surface no longer changes.
settled() {
    local deadline=$((SECONDS + 20))
    shot "$work/before.png"
    while :; do
        sleep 0.4
        shot "$work/after.png"
        ! cmp -s "$work/before.png" "$work/after.png" || return 0
        ((SECONDS < deadline)) || die "the surface keeps changing"
        mv "$work/after.png" "$work/before.png"
    done
}

# The most one channel of one pixel differs between two pictures, of 255.
apart() {
    local worst
    worst=$(magick compare -metric PAE "$1" "$2" null: 2>&1) || true
    awk '{ printf "%d", $1 / 257 + 0.5 }' <<<"$worst"
}

# How the surface at rest depends on the wallpaper, of 255.
dependence() {
    local far
    settled
    cp "$work/after.png" "$work/on-magenta.png"
    wallpaper '#00ff00' "0 255 0"
    settled
    far=$(apart "$work/on-magenta.png" "$work/after.png")
    magenta
    printf '%d' "$far"
}

# opaque DESCRIPTION: nothing of the wallpaper is left. Text and blur are not
# the same to the last bit each time.
opaque() {
    local far
    far=$(dependence)
    printf '%s: the wallpaper changes no pixel by more than %d of 255\n' "$1" "$far"
    ((far <= 4)) || die "$1: the wallpaper shows through"
}

# The most red in the parts of a picture of the surface which hold no text, no
# control and no cover: the edge on the left and on the right, the top, and the
# corner at the bottom right.
red() {
    local margin=$((width * 55 / 1000)) worst=0 crop value
    for crop in "$((margin / 2))x$height+0+0" "$((margin / 2))x$height+$((width - margin / 2))+0" \
        "${width}x$((height * 12 / 100))+0+0" "$((width / 5))x$((height * 30 / 100))+$((width * 4 / 5))+$((height * 70 / 100))"; do
        value=$(magick "$1" -crop "$crop" +repage -channel R -separate -format '%[fx:round(maxima*255)]' info:)
        ((value <= worst)) || worst=$value
    done
    printf '%d' "$worst"
}

# A point in the sharp art, and the corner where only the ground can be.
art_point() {
    pixel $((width * 88 / 100)) $((top + height * 15 / 100))
}

corner() {
    pixel $((width - 4)) $((top + height - 4))
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# idle DESCRIPTION
idle() {
    local before
    settled
    sleep 1
    before=$(frames)
    sleep 4
    printf '%s: %d frames in 4 s\n' "$1" $(($(frames) - before))
    (($(frames) == before)) || die "$1: frames were drawn"
}

# run [NAME=VALUE...]: GameSnack, its wire protocol in a file of its own.
run() {
    env "$@" WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
    wait_for "the surface" surface_up
    expect_shown "the window" ".window == {w: $width, h: $height} and .ready"
}

# choose GAME ART
choose() {
    debug select "$1" >/dev/null
    expect_shown "game $1" ".shown == \"sample:$1\" and .art == \"$2\""
}

search() {
    debug setSearch "$1" >/dev/null
    expect_shown "the search $1" "$2"
}

# ------------------------------------------------------------------ the default

run
magenta
expect_shown "the art" '.count == 5 and .art == "hero"'
choose 0 hero
settled
[[ $(corner) == "255 0 255" ]] || die "at the default the corner is not bare: $(corner)"
[[ $(art_point) != "255 0 255" ]] || die "no art at the default"
# The shade fades out towards the top, over a wallpaper.
[[ $(pixel 4 $((top + 1))) == "255 0 255" ]] || die "at the default the upper left is shaded: $(pixel 4 $((top + 1)))"
(($(dependence) > 200)) || die "the wallpaper should show at the default"
idle "default"

# ------------------------------------------------------------------ nothing of the wallpaper

set_to '{"backdrop": 1}' '.backdrop == 1'
# Where the ground has no picture.
plain="16 16 20"
for game in "0 hero" "1 hero" "2 cover" "3 gradient" "4 hero"; do
    read -r index kind <<<"$game"
    choose "$index" "$kind"
    opaque "$kind, game $index"
    [[ $(corner) != "$plain" ]] || die "$kind, game $index: the ground has no picture"
done
idle "nothing of the wallpaper"
search zzzz '.count == 0 and .shown == "" and .empty'
opaque "a search without a match"
[[ $(corner) == "$plain" ]] || die "without a game the ground is not plain: $(corner)"
search "" '.count == 5'
# The ground comes back with its picture, also with another game than before.
for game in "0 hero" "2 cover"; do
    read -r index kind <<<"$game"
    set_to '{"backdrop": null}' '.backdrop == 0.5'
    choose "$index" "$kind"
    set_to '{"backdrop": 1}' '.backdrop == 1'
    opaque "$kind, the ground off and on"
    [[ $(corner) != "$plain" ]] || die "$kind: the ground came back without a picture"
done
# Upright, as in a window narrower than high.
side=$((out_width - height * 9 / 16))
qs ipc --path "$work/wall" call wall reserve "$side" >/dev/null 2>&1
width=$((out_width - side))
expect_shown "upright" ".window == {w: $width, h: $height}"
for game in "0 hero" "2 cover" "3 gradient"; do
    read -r index kind <<<"$game"
    choose "$index" "$kind"
    opaque "upright, $kind"
done
qs ipc --path "$work/wall" call wall reserve 0 >/dev/null 2>&1
width=$out_width
expect_shown "wide again" ".window == {w: $width, h: $height}"
# The library empties under it, and is empty at the start.
printf '[]\n' >"$library"
expect_shown "an empty library" '.count == 0 and .shown == "" and .empty'
opaque "an empty library"
stop
run
expect_shown "empty from the start" '.count == 0 and .shown == ""'
opaque "an empty library at the start"
stop
cp "$work/library.json" "$library"

# ------------------------------------------------------------------ in the middle of a crossfade

# A fade long enough to take pictures in.
run GAMESNACK_FADE_MS=4000
expect_shown "the art" '.count == 5 and .art == "hero"'
choose 0 hero

# fade DESCRIPTION MOST_RED COMMAND...: runs the command, which changes what is
# shown, and takes pictures until the fade is over. None of them may have more
# red than that, and one at least has to be of the middle.
fade() {
    local what=$1 most=$2 from to now worst=0 value i middle=0 seen=()
    shift 2
    settled
    from=$(art_point)
    "$@"
    for i in {1..14}; do
        shot "$work/fade$i.png"
        seen+=("$(art_point)")
        sleep 0.2
    done
    settled
    to=$(art_point)
    for i in {1..14}; do
        value=$(red "$work/fade$i.png")
        ((value <= worst)) || worst=$value
    done
    for now in "${seen[@]}"; do
        awk -v a="$from" -v b="$to" -v n="$now" 'function far(x, y,  p, q, i, d, worst) {
                split(x, p, " "); split(y, q, " ")
                for (i = 1; i <= 3; i++) { d = p[i] - q[i]; if (d < 0) d = -d; if (d > worst) worst = d }
                return worst
            }
            BEGIN { exit !(far(n, a) > 6 && far(n, b) > 6) }' && middle=$((middle + 1))
    done
    printf '%s: red at most %d, %d of 14 pictures in the middle (%s to %s)\n' "$what" "$worst" "$middle" "$from" "$to"
    ((middle > 0)) || die "$what: no picture of the middle of the fade"
    ((worst <= most)) || die "$what: the wallpaper shows through, red $worst"
}

# The plain ground has a red of 16.
fade "one hero to another" 24 debug select 1
fade "a hero to a cover" 24 debug select 2
fade "a cover to nothing" 24 debug setSearch zzzz
fade "nothing to a hero" 24 debug setSearch ""
# The ground switched off and on by the slider, in the middle of a fade.
debug select 1 >/dev/null
sleep 1
set_to '{"backdrop": null}' '.backdrop == 0.5'
debug select 2 >/dev/null
set_to '{"backdrop": 1}' '.backdrop == 1'
expect_shown "after the fade" '.shown == "sample:2" and .art == "cover"'
opaque "the slider in the middle of a fade"
[[ $(corner) != "$plain" ]] || die "no picture after the slider moved in the middle of a fade"
choose 0 hero

# Half way between the default and 1: half of the wallpaper, all through a fade.
set_to '{"backdrop": 0.75}' '.backdrop == 0.75'
settled
read -r r g b <<<"$(corner)"
((r >= 115 && r <= 140 && b >= 115 && b <= 150 && g <= 40)) || die "half way: the corner is $r $g $b"
fade "half way, one hero to another" 140 debug select 1
fade "half way, a hero to nothing" 140 debug setSearch zzzz
fade "half way, nothing to a hero" 140 debug setSearch ""
stop

# ------------------------------------------------------------------ at rest, steps, both ends

run
set_to '{"backdrop": 0.75}' '.backdrop == 0.75'
choose 0 hero
(($(frames) > 0)) || die "no frames were counted at all"
idle "half way"
set_to '{"backdrop": 1}' '.backdrop == 1'
set_to '{"animations": false}' '.animations | not'
# At most 9 frames a step, as at the default. Where a picture is slow to load, one
# change may be drawn apart from the rest: one step of the four may have two more.
steps=()
for game in "1 hero" "2 cover" "3 gradient" "0 hero"; do
    read -r index kind <<<"$game"
    sleep 1
    before=$(frames)
    choose "$index" "$kind"
    sleep 1
    steps+=($(($(frames) - before)))
    printf 'a step without animations to a %s: %d frames\n' "$kind" "${steps[-1]}"
done
mapfile -t steps < <(printf '%s\n' "${steps[@]}" | sort -n)
((steps[2] <= 9 && steps[3] <= 11)) || die "without animations steps drew ${steps[*]} frames"
opaque "without animations"
idle "without animations"
set_to '{"animations": true}' '.animations'

# At 0 there is nothing but the wallpaper beside the text and its shade.
set_to '{"backdrop": 0}' '.backdrop == 0'
expect_shown "no art" '.art == ""'
settled
[[ $(corner) == "255 0 255" && $(art_point) == "255 0 255" &&
    $(pixel $((width - 4)) $((top + height / 2))) == "255 0 255" ]] ||
    die "not the bare wallpaper: $(corner), $(art_point)"
idle "no art"

# ------------------------------------------------------------------ text over bright art

# Of each pixel of a picture, sorted.
luminance() {
    magick png:- -depth 8 txt:- | LC_ALL=C awk '
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        NR > 1 { split($2, v, /[(),]/); print 0.2126 * lin(v[2]) + 0.7152 * lin(v[3]) + 0.0722 * lin(v[4]) }' |
        LC_ALL=C sort -g
}

# ratio X Y W: of text of the theme's colour (#f8f6f3) against the ground in a
# line of that width, its brightest but for one in a hundred, as WCAG has it.
ratio() {
    local ground
    ground=$(grim -g "$1,$2 $3x4" - | luminance | awk '{ a[NR] = $1 } END { print a[int(NR * 0.99)] }')
    awk -v b="$ground" 'BEGIN { printf "%.2f", (0.9228 + 0.05) / (b + 0.05) }'
}

# readable DESCRIPTION: the ground just below the facts, as far as their letters
# go for certain. The line to the right of them is printed, not judged: at the
# default the shade is as it was, and fades out there.
readable() {
    local x y w h facts line wide near far
    read -r x y w h < <(report | jq -r '.info | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
    facts=$(report | jq -r '.facts | length')
    ((facts > 8)) || die "$1: no facts to measure"
    line=$((height > width ? width : height))
    line=$((line * 2 / 100 > 13 ? line * 2 / 100 : 13))
    wide=$((facts * line * 2 / 5))
    ((wide < w)) || wide=$w
    near=$(ratio "$x" $((top + y + h + 3)) "$wide")
    far=$(ratio "$x" $((top + y + h + 3)) "$w")
    printf '%s: contrast %s:1, to the end of the line %s:1\n' "$1" "$near" "$far"
    awk -v r="$near" 'BEGIN { exit !(r >= 4.5) }' || die "$1: contrast $near"
}

wallpaper '#ffffff' "255 255 255"
for backdrop in 0.25 0.5 0.75 1; do
    set_to "{\"backdrop\": $backdrop}" ".backdrop == $backdrop"
    choose 4 hero
    settled
    readable "bright art on white, backdrop $backdrop"
done

# ------------------------------------------------------------------ dark art, and the upper left

stop
# Black art, with a title of two lines and facts of four, and white art.
magick -size 1920x620 xc:black -quality 100 "$art/black.jpg"
jq -c --arg art "$art" 'map(if .id == "sample:0"
    then .hero = "\($art)/black.jpg" | .title = "A Title Long Enough That It Takes Two Lines"
    elif .id == "sample:1" then .hero = "\($art)/4-hero.jpg" else . end)' "$work/library.json" >"$library"
mkdir -p "${state%/*}"
jq -nc '{version: 1, history: {"sample:0": {last: 1700000000, count: 3}}}' >"$state"
run
set_to '{"backdrop": 1}' '.backdrop == 1'
magenta
choose 0 hero
opaque "black art"
# Six tenths of the plain ground, 16 16 20, at the least.
read -r r g b <<<"$(corner)"
printf 'the ground of black art is %s %s %s\n' "$r" "$g" "$b"
((r >= 9 && g >= 9 && b >= 11)) || die "black art leaves the ground black: $r $g $b"
# Over the ground the shade reaches up to the top, or the upper left would stay
# pale beside it with bright art.
choose 1 hero
settled
read -r r g b <<<"$(pixel 4 $((top + 1)))"
read -r r2 g2 b2 <<<"$(pixel 4 $((top + height * 3 / 5)))"
printf 'bright art at the left edge: %s at the top, %s further down\n' "$r $g $b" "$r2 $g2 $b2"
((r - r2 <= 4 && g - g2 <= 4 && b - b2 <= 4)) || die "a pale patch at the upper left: $r $g $b, below $r2 $g2 $b2"

# ------------------------------------------------------------------ the facts in a low window

qs ipc --path "$work/wall" call wall reserve $((out_width - 640)) >/dev/null 2>&1
qs ipc --path "$work/wall" call wall lower $((out_height - top - 360)) >/dev/null 2>&1
expect_shown "a low window" '.window == {w: 640, h: 360}'
choose 0 hero
nav_on
press i
expect_shown "the facts" '.details != null and (.details.lines | length) == 4'
settled
printf '640 x 360: %s\n' "$(report | jq -c '.details | {rect, favorite, hide}')"
shows '.details | .rect as $panel | [.favorite, .hide]
    | all(.y >= $panel.y and .y + .h <= $panel.y + $panel.h and .x + .w <= $panel.x + $panel.w)' ||
    die "the buttons of the facts are cut off: $(report)"
# Higher again while they are open: all has its room, without a loop.
qs ipc --path "$work/wall" call wall reserve 0 >/dev/null 2>&1
qs ipc --path "$work/wall" call wall lower 0 >/dev/null 2>&1
expect_shown "the whole window again" ".window == {w: $width, h: $height} and .details != null"
press Escape
expect_shown "closed" '.details == null'
expect 0 "" nav off

# ------------------------------------------------------------------ the sharp picture stays

stop
rm -f -- "$state"
# Eight games with art of wide stripes, which neither the blurred ground nor the
# wallpaper can show.
n=0
for colour in "#ffffff" "#ffff00" "#00ffff" "#00ff00" "#ff80ff" "#ffa040" "#80c0ff" "#c0ff80"; do
    magick -size 80x620 xc:black -fill "$colour" -draw "rectangle 0,0 39,619" -write mpr:stripes +delete \
        -size 1920x620 tile:mpr:stripes -quality 95 "$art/stripes-$n.jpg"
    n=$((n + 1))
done
jq -c --arg art "$art" '.[0] as $game | [range(8) | . as $n | $game + {id: "sample:\($n)", title: "Stripes \($n)",
    lastPlayed: (1700000000 - $n * 90000), cover: "", hero: "\($art)/stripes-\($n).jpg", logo: ""}]' \
    "$work/library.json" >"$library"

# sharp DESCRIPTION: at rest, the stripes are there where the art is opaque.
sharp() {
    local wide high spread
    settled
    read -r wide high < <(magick "$work/after.png" -format '%w %h\n' info:)
    spread=$(magick "$work/after.png" -crop "$((wide / 5))x$((high / 8))+$((wide * 3 / 4))+$((high / 12))" +repage \
        -colorspace gray -format '%[fx:round(1000*standard_deviation)]' info:)
    ((spread >= 100)) || die "$1: the sharp picture is missing (spread $spread)"
}

# to GAME...: selects them one after another at once, and waits for the last.
to() {
    local game
    for game; do debug select "$game" >/dev/null; done
    expect_shown "game ${!#}" ".shown == \"sample:${!#}\" and .art == \"hero\""
}

run
magenta
for backdrop in 1 0.5; do
    for animations in true false; do
        set_to "{\"backdrop\": $backdrop, \"animations\": $animations}" \
            ".backdrop == $backdrop and .animations == $animations"
        # One at a time, forwards and back, then several within one fade.
        for games in 0 1 2 3 4 5 6 7 5 3 1 "2 3 4" "5 6" "4 3 2 1 0"; do
            # shellcheck disable=SC2086  # several games
            to $games
            sharp "backdrop $backdrop, animations $animations, after $games"
        done
        printf 'sharp through the steps: backdrop %s, animations %s\n' "$backdrop" "$animations"
    done
done
# Without the art, as at 0, and with it again.
for backdrop in 1 0.5; do
    set_to "{\"backdrop\": $backdrop, \"animations\": true}" ".backdrop == $backdrop and .animations"
    for game in 1 2 3; do
        set_to '{"backdrop": 0}' '.backdrop == 0'
        expect_shown "no art" '.art == ""'
        set_to "{\"backdrop\": $backdrop}" ".backdrop == $backdrop"
        to "$game"
        sharp "backdrop $backdrop again after 0, game $game"
    done
done
# Another scale, and a narrower window. The pictures cover the output, which
# is smaller in logical pixels when scaled.
set_to '{"backdrop": 1}' '.backdrop == 1'
for scale in 1.5 1; do
    niri msg output winit scale "$scale" >/dev/null
    # From the mode: what niri reports as the logical size is cut off, while a
    # surface is as large as the rounded one.
    read -r width height < <(niri msg --json outputs | jq -r '.winit | .logical.scale as $scale
        | .modes[.current_mode] | "\(.width / $scale | round) \(.height / $scale | round)"')
    height=$((height - top))
    expect_shown "scale $scale" ".window == {w: $width, h: $height}"
    for game in 1 2 3; do
        to "$game"
        sharp "scale $scale, game $game"
    done
done
width=$((out_width - out_width / 6))
qs ipc --path "$work/wall" call wall reserve $((out_width / 6)) >/dev/null 2>&1
expect_shown "narrower" ".window == {w: $width, h: $height}"
for game in 4 5 6; do
    to "$game"
    sharp "a narrower window, game $game"
done
qs ipc --path "$work/wall" call wall reserve 0 >/dev/null 2>&1

stop
log_clean

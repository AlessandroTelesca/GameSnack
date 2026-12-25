#!/usr/bin/env bash
# Logos on the dark background, on screenshots: black, grey and navy parts which
# would be swallowed by it are made light and reach 3:1, also under a scaled
# output, and everything else is drawn pixel for pixel as by a copy of GameSnack
# which changes no logo. Nothing is drawn at rest. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="grim magick"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
art=$XDG_CACHE_HOME/gamesnack/art
rm -rf -- "$XDG_CACHE_HOME"
mkdir -p "$art"
# Nothing of the wallpaper, and no fades to wait for.
jq -c '.backdrop = 1 | .animations = false | .design = "classic"' "$settings" >"$settings.tmp"
mv "$settings.tmp" "$settings"

# ------------------------------------------------------------------ the logos

# logo NAME DRAWING...: on a transparent ground. What is drawn reaches from
# 40,80 to 600,280 in all of them, so that a point of the file is found on screen.
logo() {
    local name=$1
    shift
    magick -size 640x360 xc:none "$@" "PNG32:$art/$name.png"
}

# blocks NAME COLOUR COLOUR COLOUR
blocks() {
    logo "$1" -fill "$2" -draw 'rectangle 40,80 179,279' -fill "$3" -draw 'rectangle 250,80 389,279' \
        -fill "$4" -draw 'rectangle 460,80 599,279'
}

blocks black black black black
# A black emblem and a black word over a coloured one.
logo finding -fill black -draw 'rectangle 40,80 219,279' -draw 'rectangle 260,80 599,149' \
    -fill '#e0307a' -draw 'rectangle 260,170 599,279' -fill white -draw 'rectangle 280,210 579,239'
blocks navy '#1c1e30' '#1c1e30' '#303030'
blocks white white white '#c8c8c8'
blocks colour '#d81818' '#ffd000' '#2850e0'
# White with a thick black outline, and a black shadow of one of them.
logo outline -fill black -draw 'rectangle 40,80 259,279' -draw 'rectangle 300,80 599,279' \
    -fill white -draw 'rectangle 60,100 239,259' -draw 'rectangle 320,100 579,230'
# Dark on light, which the light keeps readable.
logo badge -fill white -draw 'rectangle 40,80 599,279' -fill black -draw 'rectangle 90,120 250,240' \
    -draw 'rectangle 330,120 550,240'
# A speck of black is not worth a change.
blocks speck white white white
magick "$art/speck.png" -fill black -draw 'rectangle 205,90 214,99' "PNG32:$art/speck.png"
magick -size 640x360 xc:none "PNG32:$art/empty.png"
magick -size 24x10 xc:black "PNG32:$art/tiny.png"
printf 'no picture\n' >"$art/broken.png"

# In this order in the library: a changed one before the first unchanged one.
names=(black finding navy white colour outline badge speck empty tiny broken)
{
    printf '['
    separator=""
    for i in "${!names[@]}"; do
        printf '%s{"id":"sample:%d","source":"sample","title":"Lantern %s","lastPlayed":%d,"playtimeMin":100,"cover":"","hero":"","logo":"%s","launch":["true"]}' \
            "$separator" "$i" "${names[i]}" $((1700000000 - i * 90000)) "$art/${names[i]}.png"
        separator=,
    done
    printf ']\n'
} >"$library"

# ------------------------------------------------------------------ helpers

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

# choose NAME: selects its game and waits until it is drawn. Leaves where the
# logo is in left, top, wide and high.
choose() {
    local i
    for i in "${!names[@]}"; do
        [[ ${names[i]} != "$1" ]] || break
    done
    debug select "$i" >/dev/null
    if [[ $1 == broken ]]; then
        expect_shown "$1" ".shown == \"sample:$i\" and (.logo | not) and .title == \"Lantern broken\""
    else
        expect_shown "$1" ".shown == \"sample:$i\" and .logo and .logoBox.w > 0"
    fi
    sleep 0.5
    read -r left top wide high < <(report | jq -r \
        '"\(.info.x | floor) \(.info.y | floor) \(.logoBox.w // 0) \(.logoBox.h // 0)"')
}

# picture FILE: the logo with a margin around it.
picture() {
    grim -s 1 -g "$((left - 8)),$((top - 8)) $((wide + 16))x$((high + 16))" "$1"
}

# The most one channel of one pixel differs between two pictures, of 255.
apart() {
    local worst
    worst=$(magick compare -metric PAE "$1" "$2" null: 2>&1) || true
    awk '{ printf "%d", $1 / 257 + 0.5 }' <<<"$worst"
}

# pixel X Y: of the output, "R G B".
pixel() {
    grim -s 1 -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | awk '{ print $1, $2, $3 }'
}

# at X Y: the pixel where that point of a logo's file is.
at() {
    pixel $((left + ($1 - 40) * wide / 560)) $((top + ($2 - 80) * high / 200))
}

# contrast "R G B" "R G B", as WCAG has it.
contrast() {
    awk -v a="$1" -v b="$2" 'function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        function light(x,  p) { split(x, p, " "); return 0.2126 * lin(p[1]) + 0.7152 * lin(p[2]) + 0.0722 * lin(p[3]) }
        BEGIN {
            x = light(a); y = light(b)
            printf "%.2f", (x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05))
        }'
}

# The background beside the logo, at its height.
ground() {
    pixel $((left + wide + 30)) $((top + high / 2))
}

# readable NAME X,Y...: those points of the logo shown stand out.
readable() {
    local name=$1 point behind ratio
    shift
    behind=$(ground)
    for point in "$@"; do
        ratio=$(contrast "$(at "${point%,*}" "${point#*,}")" "$behind")
        printf '%s at %s: contrast %s:1\n' "$name" "$point" "$ratio"
        awk -v r="$ratio" 'BEGIN { exit !(r >= 3) }' || die "$name at $point: contrast $ratio"
    done
}

dark_parts() {
    choose black
    readable black 110,180 320,180 530,180
    choose finding
    readable finding 130,180 430,115 270,190 430,225
    # The light keeps to the shape.
    ratio=$(contrast "$(at 240 180)" "$(ground)")
    awk -v r="$ratio" 'BEGIN { exit !(r < 1.5) }' || die "light in a gap of the finding: $ratio"
    choose navy
    readable navy 110,180 320,180 530,180
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# run: the GameSnack under $root, its wire protocol in a file of its own.
run() {
    WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
    wait_for "the surface" surface_up
    expect_shown "the library" ".ready and .count == ${#names[@]}"
    sleep 1
}

# ------------------------------------------------------------------ as they were

# A copy which draws every logo as its file has it.
mkdir "$work/plain"
cp -r "$root/bin" "$root/shell" "$root/backend" "$work/plain/"
grep -q 'visible: root.trimmed && root.lift' "$work/plain/shell/ui/Logo.qml" || die "nothing to switch off"
sed -i 's/visible: root.trimmed && root.lift/visible: false/' "$work/plain/shell/ui/Logo.qml"

checked_root=$root
root=$work/plain cli=$work/plain/bin/gamesnack
run
for name in "${names[@]}"; do
    [[ $name != broken ]] || continue
    choose "$name"
    picture "$work/plain-$name.png"
    if [[ $name == black ]]; then
        # Or the measure below would prove nothing.
        before=$(contrast "$(at 110 180)" "$(ground)")
        printf 'black left as it is: contrast %s:1\n' "$before"
        awk -v r="$before" 'BEGIN { exit !(r < 2) }' || die "black is seen without help: $before"
    fi
    [[ $name != finding ]] || pink=$(at 270 190)
done
stop
root=$checked_root cli=$checked_root/bin/gamesnack

# ------------------------------------------------------------------ as they are now

run
dark_parts
choose finding
[[ $(at 270 190) == "$pink" ]] || die "the colour changed: $(at 270 190), was $pink"

for name in black finding navy tiny; do
    choose "$name"
    picture "$work/now-$name.png"
    far=$(apart "$work/plain-$name.png" "$work/now-$name.png")
    printf '%s: made light, up to %d of 255 from the file\n' "$name" "$far"
    ((far > 150)) || die "$name is as dark as it was"
done
choose tiny
ratio=$(contrast "$(pixel $((left + wide / 2)) $((top + high / 2)))" "$(ground)")
printf 'tiny: contrast %s:1\n' "$ratio"
awk -v r="$ratio" 'BEGIN { exit !(r >= 3) }' || die "tiny: contrast $ratio"

# Each straight after one which was changed.
for name in white colour outline badge speck empty; do
    choose finding
    choose "$name"
    picture "$work/now-$name.png"
    far=$(apart "$work/plain-$name.png" "$work/now-$name.png")
    printf '%s: left alone, up to %d of 255 from before\n' "$name" "$far"
    ((far <= 2)) || die "$name was changed"
done
choose broken

# Back and forth, and nothing drawn at rest with a changed logo.
choose finding
readable "finding again" 130,180 430,115
sleep 1
drawn=$(frames)
((drawn > 0)) || die "no frames were counted at all"
sleep 4
printf 'a changed logo at rest: %d frames in 4 s\n' $(($(frames) - drawn))
(($(frames) == drawn)) || die "frames were drawn at rest"

# Two device pixels to one, read and drawn.
niri msg output winit scale 2 >/dev/null
sleep 2
printf 'scale 2\n'
dark_parts

stop
log_clean "broken.png"

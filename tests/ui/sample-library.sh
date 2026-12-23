#!/usr/bin/env bash
# Writes a library of invented games, with art made here, for tests.
#
#   XDG_CACHE_HOME=DIR sample-library.sh [--art] [--large] [COUNT]
#
# COUNT games (5 by default) go to $XDG_CACHE_HOME/gamesnack/library.json, the
# art beside it. Without --art they have none. --large makes the art as big as
# Steam's largest. Refuses to touch anything but its own samples.
set -euo pipefail

die() {
    printf 'sample-library.sh: %s\n' "$1" >&2
    exit 1
}

art=0
large=0
count=5
for arg in "$@"; do
    case $arg in
        --art) art=1 ;;
        --large) art=1 large=1 ;;
        *[!0-9]* | "") die "unknown argument: $arg" ;;
        *) count=$arg ;;
    esac
done

[[ ${XDG_CACHE_HOME-} == /* ]] || die "XDG_CACHE_HOME is not set to an absolute path"
[[ ! $XDG_CACHE_HOME -ef ${HOME-}/.cache ]] || die "XDG_CACHE_HOME is your real cache"
dir=$XDG_CACHE_HOME/gamesnack
file=$dir/library.json
if [[ -s $file ]] && grep -q '"id"' "$file" && ! grep -q '"sample:' "$file"; then
    die "$file is not a sample, leaving it alone"
fi
mkdir -p -- "$dir"

titles=(
    "Lantern Hollow" "Copper Tides" "Vesper Orbit" "Moss and Iron" "The Quiet Cartographer"
    "Glasswing Protocol" "Saltmarsh" "Ninefold Harbor" "Emberline" "Paper Kingdoms"
    "Tundra Signal" "Orchard of Clocks" "Hollow Meridian" "Fernweh" "Brass Lantern Society"
    "Skylark Depot" "Undertow" "Cinder and Kite" "The Ninth Lighthouse" "Marrow Fields"
)

if command -v magick >/dev/null; then
    tool=magick
elif command -v ffmpeg >/dev/null; then
    tool=ffmpeg
else
    tool=none
fi

# The art is written beside its place and renamed into it: GameSnack may be
# showing the same file, and must never read half a picture. The temporary name
# keeps the extension, which tells the tools the format.
beside() {
    printf '%s.tmp.%s' "${1%.*}" "${1##*.}"
}

# picture FILE WIDTH HEIGHT NUMBER: a gradient with a few shapes, in a colour
# that depends on the number.
picture() {
    local out w=$2 h=$3 n=$4 hue top bottom
    out=$(beside "$1")
    hue=$(((n * 67 + 20) % 360))
    case $tool in
        magick)
            magick -size "${w}x$h" "gradient:hsl($hue,60%,62%)-hsl($(((hue + 40) % 360)),65%,16%)" \
                -fill "hsla($(((hue + 180) % 360)),70%,75%,0.55)" \
                -draw "circle $((w * 7 / 10)),$((h * 3 / 10)) $((w * 7 / 10)),$((h * 3 / 10 + h / 6))" \
                -fill "hsla($hue,40%,12%,0.8)" \
                -draw "polygon 0,$h 0,$((h * 7 / 10)) $((w * 3 / 10)),$((h / 2)) $((w * 6 / 10)),$((h * 4 / 5)) $w,$((h * 3 / 5)) $w,$h" \
                -quality 85 "$out"
            ;;
        ffmpeg)
            printf -v top '0x%02x%02x%02x' $((80 + n * 53 % 160)) $((80 + n * 97 % 160)) $((80 + n * 31 % 160))
            printf -v bottom '0x%02x%02x%02x' $((n * 29 % 60)) $((n * 17 % 60)) $((n * 41 % 60))
            ffmpeg -nostdin -v error -y -f lavfi \
                -i "gradients=s=${w}x$h:c0=$top:c1=$bottom:x0=0:y0=0:x1=$w:y1=$h" -frames:v 1 "$out"
            ;;
        none)
            # Bands of colour, as a PPM (Qt reads it whatever the name says).
            {
                printf 'P6\n%d %d\n255\n' "$w" "$h"
                local band row pixel i
                for band in 0 1 2 3 4 5; do
                    printf -v pixel '\\x%02x\\x%02x\\x%02x' $(((n * 53 + 200 - band * 30) % 256)) \
                        $(((n * 97 + 160 - band * 24) % 256)) $(((n * 31 + 220 - band * 28) % 256))
                    printf -v row "$pixel"
                    while ((${#row} < w)); do row+=$row; done
                    for ((i = 0; i < h / 6; i++)); do printf '%s%s%s' "${row:0:w}" "${row:0:w}" "${row:0:w}"; done
                done
            } >"$out"
            ;;
    esac
    mv -f -- "$out" "$1"
}

# logo FILE TITLE: the title on a transparent ground. Needs ImageMagick.
logo() {
    local out
    out=$(beside "$1")
    magick -background none -fill white -font Noto-Sans-Bold -gravity west -size 700x300 "caption:${2^^}" \
        -trim +repage "$out" 2>/dev/null ||
        magick -size 800x240 xc:none -fill white -draw "roundrectangle 0,40 800,200 30,30" "$out"
    mv -f -- "$out" "$1"
}

size_cover=600x900
size_hero=1920x620
((!large)) || size_hero=3840x1240
now=$(date +%s)
((!art)) || mkdir -p -- "$dir/art"

# One game in one line, so that the tests can edit them.
{
    printf '['
    separator=$'\n'
    for ((i = 0; i < count; i++)); do
        title=${titles[i % ${#titles[@]}]}
        ((i < ${#titles[@]})) || title+=" $((i / ${#titles[@]} + 1))"
        cover="" hero="" logo_file=""
        if ((art)); then
            cover=$dir/art/$i-cover.jpg
            hero=$dir/art/$i-hero.jpg
            picture "$cover" "${size_cover%x*}" "${size_cover#*x}" "$i" &
            picture "$hero" "${size_hero%x*}" "${size_hero#*x}" $((i + 3)) &
            if [[ $tool == magick ]]; then
                logo_file=$dir/art/$i-logo.png
                logo "$logo_file" "$title" &
            fi
            ((i % 4 != 3)) || wait
        fi
        printf '%s{"id":"sample:%d","source":"sample","title":"%s","lastPlayed":%d,"playtimeMin":%d,"cover":"%s","hero":"%s","logo":"%s","launch":["true"]}' \
            "$separator" "$i" "$title" $((now - i * 90000 - 3600)) $((3000 - i * 130 > 0 ? 3000 - i * 130 : 25)) \
            "$cover" "$hero" "$logo_file"
        separator=$',\n'
    done
    printf '\n]\n'
} >"$file.tmp"
wait
mv -- "$file.tmp" "$file"

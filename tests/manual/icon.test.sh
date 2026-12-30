#!/usr/bin/env bash
# desktop, which adds nothing, and --icon: a cover made of an icon.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

export XDG_DATA_DIRS="$tmp/share one:$tmp/share two"
apps=$XDG_DATA_HOME/applications
one="$tmp/share one"
two="$tmp/share two"
export XDG_CONFIG_HOME=$tmp/config
mkdir -p "$apps" "$one/icons/hicolor/48x48/apps" "$two/icons/hicolor/256x256/apps" \
    "$one/icons/Invented/scalable/apps" "$two/pixmaps" "$XDG_CONFIG_HOME/gtk-3.0"
printf '[Settings]\ngtk-icon-theme-name=Invented\n' >"$XDG_CONFIG_HOME/gtk-3.0/settings.ini"

png "$one/icons/hicolor/48x48/apps/kettle.png" 48 48
png "$two/icons/hicolor/256x256/apps/kettle.png" 256 256
png "$two/pixmaps/kettle.png" 128 128
png "$two/pixmaps/only.png" 64 64
svg='<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><rect width="32" height="32" fill="red"/></svg>'
printf '%s' "$svg" >"$one/icons/Invented/scalable/apps/vector.svg"
png "$two/icons/hicolor/256x256/apps/vector.png" 256 256

# A shortcut outside the places of applications, such as on the desktop.
shortcut="$tmp/Desk top/Copper.desktop"
mkdir -p "${shortcut%/*}"
printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=Copper Kettle" "Exec=true" "Icon=kettle" >"$shortcut"

manual --json desktop "$shortcut"
eq "desktop: status ($err)" 0 "$status"
eq "desktop" "Copper Kettle|gio launch $shortcut|$two/icons/hicolor/256x256/apps/kettle.png|kettle" \
    "$(jq -r '"\(.title)|\(.command | join(" "))|\(.icon)|\(.iconName)"' <<<"$out")"
eq "nothing added" "" "$(content)"
cp "$shortcut" "$apps/copper.desktop"
manual --json desktop copper
eq "desktop by id" "gio launch $apps/copper.desktop" "$(jq -r '.command | join(" ")' <<<"$out")"
for case in "only|$two/pixmaps/only.png" "vector|$one/icons/Invented/scalable/apps/vector.svg" \
    "absent|" "kett*|" "../kettle|" "$two/pixmaps/only.png|$two/pixmaps/only.png" "/absent.png|"; do
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=I" "Exec=true" "Icon=${case%|*}" >"$apps/i.desktop"
    command -v magick >/dev/null || command -v rsvg-convert >/dev/null || [[ ${case%|*} != vector ]] || continue
    manual --json desktop i
    eq "icon of ${case%|*}" "0 ${case#*|}" "$status $(jq -r .icon <<<"$out")"
done
manual --json desktop absent-entry
eq "no such entry" 66 "$status"
manual --json desktop
eq "desktop without argument" 64 "$status"

# Refusals.
manual --json add --title T --icon absent -- true
eq "no such icon" "66 no icon of that name: absent" "$status $(jq -r .error.message <<<"$out")"
manual --json add --title T --icon /absent.png -- true
eq "no such icon file" 66 "$status"
printf 'text' >"$tmp/text.png"
manual --json add --title T --icon "$tmp/text.txt" -- true
eq "absent path" 66 "$status"
printf 'text' >"$tmp/text.txt"
manual --json add --title T --icon "$tmp/text.txt" -- true
eq "not an image" 65 "$status"
manual --json add --title T --icon kettle --cover "" -- true
eq "icon and cover" 64 "$status"
manual --json art steam:1 hero --icon kettle
eq "icon as hero" 64 "$status"
manual --json art steam:1 cover --icon kettle --clear
eq "icon and clear" 64 "$status"
eq "nothing changed" "" "$(content)"

size() {
    od -An -tu1 -j16 -N8 -- "$1" | awk '{ print ($3 * 256 + $4) "x" ($7 * 256 + $8) }'
}

if command -v magick >/dev/null; then
    magick -size 64x64 xc:none -fill red -draw 'circle 32,32 32,4' "$tmp/real.png"
    added --title Real --icon "$tmp/real.png" -- true
    cover=$(stored "$id" .cover)
    eq "composed" "600x900 png" "$(size "$cover") ${cover##*.}"
    # The same icon gives the same file.
    manual --json art steam:1 cover --icon "$tmp/real.png"
    eq "art --icon" "0 $cover" "$status $(jq -r .art.cover <<<"$out")"
    printf '%s' "$svg" >"$tmp/a.svg"
    manual --json edit "$id" --icon "$tmp/a.svg"
    eq "svg ($err)" 0 "$status"
    eq "svg composed" 600x900 "$(size "$(stored "$id" .cover)")"
    added --desktop copper --icon vector
    eq "desktop and a theme icon" "600x900" "$(size "$(stored "$id" .cover)")"
    manual --json add --title T --icon "$two/pixmaps/only.png" -- true
    eq "a broken image" 65 "$status"
fi

# Without ImageMagick the icon is used as it is, and an SVG needs rsvg-convert.
mkdir "$tmp/bare"
ln -s /usr/bin/* "$tmp/bare/" 2>/dev/null || true
rm -f -- "$tmp/bare/magick" "$tmp/bare/convert" "$tmp/bare/rsvg-convert"
full=$PATH
export PATH=$tmp/bare
added --title Bare --icon kettle -- true
cmp -s -- "$(stored "$id" .cover)" "$two/icons/hicolor/256x256/apps/kettle.png" || fail "not the icon as it is"
has "warned" "$err" "ImageMagick is not installed"
printf '%s' "$svg" >"$tmp/a.svg"
manual --json add --title T --icon "$tmp/a.svg" -- true
eq "svg without converters" 1 "$status"
has "svg message" "$(jq -r .error.message <<<"$out")" "needs rsvg-convert or ImageMagick"
if PATH=$full command -v rsvg-convert >/dev/null; then
    ln -s "$(PATH=$full command -v rsvg-convert)" "$tmp/bare/rsvg-convert"
    added --title Svg --icon "$tmp/a.svg" -- true
    eq "rsvg-convert alone" 512x512 "$(size "$(stored "$id" .cover)")"
fi
export PATH=$full

no_leftovers
finish

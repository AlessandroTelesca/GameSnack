#!/usr/bin/env bash
# Artwork: only local files, custom art first.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

cache=$steam/appcache/librarycache
for appid in 1 2 3 4 5 6; do
    manifest "$steam" "$appid" "Sample $appid"
done
localconfig 1001 1:1
localconfig 1002 1:1
loginusers 1001:1:1000 1002:0:2000
grid=$steam/userdata/1001/config/grid

# Everything at the top.
file "$cache/1/library_600x900.jpg"
file "$cache/1/library_capsule.jpg"
file "$cache/1/library_hero.jpg"
file "$cache/1/library_hero_blur.jpg"
file "$cache/1/logo.png"
file "$cache/1/header.jpg"
# In subdirectories named after a hash; of two versions the newer one.
file "$cache/2/aaaa/library_capsule.jpg"
file "$cache/2/bbbb/library_capsule.jpg"
touch -d '2001-01-01' "$cache/2/bbbb/library_capsule.jpg"
file "$cache/2/cccc/library_hero.jpg"
file "$cache/2/dddd/logo.png"
# Nothing usable: a landscape header, a blurred hero, an empty file.
file "$cache/3/header.jpg"
file "$cache/3/library_header.jpg"
file "$cache/3/library_hero_blur.jpg"
file "$cache/3/logo.png" ""
# 4: no directory at all.
# Custom art replaces the cached one.
for appid in 5 6; do
    file "$cache/$appid/library_600x900.jpg"
    file "$cache/$appid/library_hero.jpg"
    file "$cache/$appid/logo.png"
done
file "$grid/5p.png"
file "$grid/5_hero.jpg"
file "$grid/5_logo.png"
# Not portrait covers, or not an image, or of the other account.
file "$grid/6.jpg"
file "$grid/6_icon.jpg"
file "$grid/6_logo.json"
file "$steam/userdata/1002/config/grid/6p.png"
# Custom art for a game without cached art.
file "$grid/4p.jpg"

scan_json
# art APPID: the three paths, without the common prefixes.
art() {
    jq -r --arg id "steam:$1" '.[] | select(.id == $id) | [.cover, .hero, .logo] | join("|")' <<<"$json" |
        sed "s|$cache/|C/|g; s|$grid/|G/|g"
}
eq "top level" "C/1/library_600x900.jpg|C/1/library_hero.jpg|C/1/logo.png" "$(art 1)"
eq "hashed directories" "C/2/aaaa/library_capsule.jpg|C/2/cccc/library_hero.jpg|C/2/dddd/logo.png" "$(art 2)"
eq "nothing usable" "||" "$(art 3)"
eq "custom cover alone" "G/4p.jpg||" "$(art 4)"
eq "custom art" "G/5p.png|G/5_hero.jpg|G/5_logo.png" "$(art 5)"
eq "not custom art" "C/6/library_600x900.jpg|C/6/library_hero.jpg|C/6/logo.png" "$(art 6)"
while IFS= read -r path; do
    [[ $path == /* && -f $path ]] || fail "not an existing absolute path: $path"
done < <(jq -r '.[] | .cover, .hero, .logo | select(. != "")' <<<"$json")

finish

#!/usr/bin/env bash
# The library file and what is shown of it: live changes, bad input, missing,
# broken and padded art, short and long lists. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
sample=$root/tests/ui/sample-library.sh
# The shared setup may have put a library there; this test starts without one.
rm -rf -- "$XDG_CACHE_HOME"

ipc() {
    qs ipc --path "$root/shell" call gamesnack-debug "$@"
}

report() {
    ipc report | grep -m1 '^{'
}

# expect_shown DESCRIPTION JQ-FILTER
expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.05
    done
}

# replace JQ-FILTER: changes the library the way the scanner does, by rename.
replace() {
    jq -c "$1" "$library" >"$library.tmp"
    mv -- "$library.tmp" "$library"
}

# What holds for every state: the selection is in sight, only the row and a card
# on either side exist, and nothing overlaps.
sound() {
    expect_shown "$1" '
        (.count == 0 and (.cards | length) == 0 and .play == null and .empty)
        or (.count > 0 and (.empty | not)
            and (if .first + .places < .count then .peek.index == .first + .places
                and .peek.drawn.x >= (.cards[-1].hit | .x + .w) else .peek == null end)
            and (.cards | length) == ([.count, .places] | min)
            and .items <= .places + 2
            and ([.cards[] | select(.index == $r.selected)] | length) == 1
            and .first >= 0 and .first <= ([.count - .places, 0] | max)
            and .shown == .selectedId
            and (.cards | all(.generated != null and (.drawn.x - .hit.x | fabs) < 1
                and (.drawn.y - .hit.y | fabs) < 1 and (.drawn.w - .hit.w | fabs) < 1))
            and ([.cards[].hit] as $c | [range(1; $c | length) | $c[.].x >= $c[. - 1].x + $c[. - 1].w + $r.gap] | all)
            and .info.y >= 0 and .info.y + .info.h <= .play.y
            and .play.y + .play.h <= ([.cards[].hit.y] | min))'
}

# shows JQ-FILTER: $r in it is the report itself.
shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e ". as \$r | $1" <<<"$reply" >/dev/null
}

# pixel [Y]: the colour where the art is, as grim sees it, in the middle of it or
# at that height.
pixel() {
    grim -t ppm -g "$((width * 65 / 100)),${1:-$((height * 25 / 100))} 1x1" - | tail -c 3 | od -An -tu1 | tr -s " "
}

# The art reaches the top edge of the screen without a line of another colour.
no_top_line() {
    command -v grim >/dev/null || return 0
    local top below i
    read -ra top <<<"$(pixel 0)"
    read -ra below <<<"$(pixel 8)"
    for i in 0 1 2; do
        ((top[i] - below[i] <= 6 && below[i] - top[i] <= 6)) || die "a line along the top: ${top[*]} above ${below[*]}"
    done
}

# drawn DESCRIPTION: once the crossfade is over, something is over the background.
drawn() {
    command -v grim >/dev/null || return 0
    sleep 0.8
    [[ $(pixel) != "$background" ]] || die "$1 is not drawn"
}

games_are() {
    expect_shown "expected $1 games" ".count == $1 and .ready"
}

selection_is() {
    expect_shown "expected $1 to be selected" ".selectedId == \"$1\" and .shown == \"$1\""
}

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

# Before there is a directory, let alone a file.
start
wait_for "the surface" surface_up
expect_shown "no library" '.ready and .empty and .count == 0'
sleep 0.5
! command -v grim >/dev/null || background=$(pixel)
sound "no library"
[[ -d ${library%/*} ]] || die "the cache directory is not there"
ipc select 3
expect_shown "selecting nothing" '.selected == 0'
nav_on
press Right Return
sleep 0.3
(($(lines "$log" "gamesnack: activate ") == 0)) || die "activated a game of an empty library"
expect 0 "" nav off

# It appears.
"$sample" --art 5
games_are 5
sound "a library that appeared"
selection_is sample:0
expect_shown "art, logo and facts" '.art == "hero" and (.cards | all(.generated | not))
    and (.facts | test("Played") and test("in total"))'
command -v magick >/dev/null && expect_shown "the logo" '.logo'
drawn "the hero image"
no_top_line

# The selection stays on its game, wherever it moves to.
ipc select 3
selection_is sample:3
replace 'map(if .id == "sample:3" then .lastPlayed += 1000000 else . end)'
expect_shown "moved to the front" '.selected == 0 and .selectedId == "sample:3"'
sound "after reordering"
replace 'map(if .id == "sample:3" then .title = "Renamed" else . end)'
expect_shown "a new title" '.title == "Renamed" and .selectedId == "sample:3"'

# Its game gone: the closest one that is left, the following one first.
ipc select 2
selection_is sample:1
replace 'map(select(.id != "sample:1"))'
selection_is sample:2
ipc select 3
selection_is sample:4
replace 'map(select(.id != "sample:4"))'
selection_is sample:2

# Never played comes last, then by title.
replace 'map(if .id == "sample:3" then .lastPlayed = 0 | .playtimeMin = 0 | .title = "Zzz" else . end)'
expect_shown "never played comes last" '.cards[-1].id == "sample:3"'
ipc select 99
expect_shown "never played" '.selectedId == "sample:3" and .shown == "sample:3" and .facts == ""'

# Bad input leaves the last good list, with one line in the log.
cp "$library" "$work/good.json"
printf '[{"id": ' >"$library.tmp"
mv "$library.tmp" "$library"
wait_for "the complaint" logged "is not valid JSON, keeping the last list"
sleep 0.4
games_are 3
(($(lines "$log" "is not valid JSON") == 1)) || die "expected one line about the malformed file"
printf '{"id": "x"}\n' >"$library"
wait_for "the complaint" logged "is not a JSON array, keeping the last list"
games_are 3

# Entries without an id or a title, and repeated ones, are skipped.
jq -c '. + [null, 3, "x", {}, {id: "no:title"}, {id: 7, title: "n"}, {id: "blank", title: "  "},
            .[0], {id: "sample:new", title: "Only a Title"}]' "$work/good.json" >"$library.tmp"
mv "$library.tmp" "$library"
games_are 4
wait_for "the count of skipped entries" logged "skipped: 8"

# Short lists and a long one; no wrapping around at either end.
for n in 0 1 2 5 100; do
    "$sample" "$n"
    games_are "$n"
    ipc select 0
    sound "$n games, the first"
    ipc select -5
    expect_shown "$n games, before the first" '.selected == 0'
    ipc select $((n / 2))
    sound "$n games, the middle"
    ipc select 100000
    expect_shown "$n games, past the last" ".selected == $((n > 0 ? n - 1 : 0))"
    sound "$n games, the last"
done

# Missing art: a cover made from the title, the cover blurred for a missing hero.
"$sample" --art 5
replace 'map(.logo = "" | if .id == "sample:0" then .cover = "" | .hero = "" elif .id == "sample:1" then .hero = ""
    else . end)'
ipc select 0
expect_shown "no art" '.shown == "sample:0" and .art == "gradient" and (.logo | not) and .title != ""
    and (.cards | map(select(.id == "sample:0"))[0].generated)'
drawn "the gradient in place of art"
ipc select 1
expect_shown "no hero" '.shown == "sample:1" and .art == "cover"
    and (.cards | map(select(.id == "sample:1"))[0].generated | not)'
drawn "the blurred cover"
sound "missing art"

# Broken and vanished files are as good as missing ones.
broken=$XDG_CACHE_HOME/gamesnack/art/broken
printf 'not a picture\n' >"$broken.jpg"
printf 'not a picture\n' >"$broken.png"
replace "map(if .id == \"sample:2\" then .cover = \"$broken.jpg\" | .hero = \"$broken.jpg\" | .logo = \"$broken.png\"
    elif .id == \"sample:3\" then .cover = \"$broken-gone #1.jpg\" | .hero = \"$broken-gone?.jpg\" else . end)"
ipc select 2
expect_shown "broken art" '.shown == "sample:2" and .art == "gradient" and (.logo | not)
    and (.cards | map(select(.id == "sample:2"))[0].generated)'
ipc select 3
expect_shown "vanished art" '.shown == "sample:3" and .art == "gradient"
    and (.cards | map(select(.id == "sample:3"))[0].generated)'
sound "broken art"

# A logo is cut down to what can be seen of it, whatever the output's scale: a
# bar of 600 x 100 in a square of 1000 has to be drawn about six to one.
if command -v magick >/dev/null; then
    "$sample" --art 3
    for name in padded scaled clear; do
        magick -size 1000x1000 xc:none -fill white -draw "rectangle 150,500 749,599" "PNG32:$work/$name.png"
    done
    magick -size 800x200 xc:none "PNG32:$work/clear.png"
    six='.logo and (.logoBox.h > 0) and (.logoBox.w / .logoBox.h | . > 5.5 and . < 6.5)'
    replace "map(if .id == \"sample:0\" then .logo = \"$work/padded.png\" else . end)"
    ipc select 0
    expect_shown "a padded logo" "$six"
    sound "a padded logo"
    niri msg output winit scale 1.5 >/dev/null
    sleep 0.3
    # A pointer over the nested window meets other cards now.
    ipc select 0
    replace "map(if .id == \"sample:0\" then .logo = \"$work/scaled.png\" else . end)"
    expect_shown "a padded logo on a scaled output" "$six"
    niri msg output winit scale 1 >/dev/null
    sleep 0.3
    ipc select 0
    # Nothing to cut down to: it is left as it is.
    replace "map(if .id == \"sample:0\" then .logo = \"$work/clear.png\" else . end)"
    expect_shown "a logo with nothing in it" '.logo and (.logoBox.w / .logoBox.h | . > 3.8 and . < 4.2)'
    # A broken one gives way to the title.
    printf 'not a picture\n' >"$XDG_CACHE_HOME/gamesnack/art/broken.png"
    replace "map(if .id == \"sample:0\" then .logo = \"$XDG_CACHE_HOME/gamesnack/art/broken.png\" else . end)"
    expect_shown "a broken logo" '(.logo | not) and .logoBox == null and .title == "Lantern Hollow" and .info.h > 60'
fi

# Titles far too long stay within their place.
replace '("The Extraordinarily Long and Winding Chronicle of the Lighthouse Keeper " * 6) as $long
    | map(.logo = "" | .cover = "" | .title = $long)
    | .[1].title = ("Unbroken" * 40)'
for i in 0 1; do
    ipc select "$i"
    selection_is "sample:$i"
    sound "a long title"
done

# Quick steps end on the last one.
"$sample" --art 12
games_are 12
for i in {1..11}; do
    ipc select "$i"
done
selection_is sample:11
sound "after quick steps"

# The file goes away, and then the whole directory.
rm "$library"
games_are 0
sound "a removed library"
"$sample" 2
games_are 2
rm -r "${library%/*}"
games_are 0
wait_for "the directory to come back" test -d "${library%/*}"
"$sample" 3
games_are 3
sound "a directory that came back"

kill -0 "$app" || die "GameSnack ended"
stop
logged "Configuration Loaded" || die "no sign of a loaded configuration"
# Qt says which file it could not read, and at times names the Loader around the
# image instead. Only the ones broken on purpose may show.
image='QML (Image|Loader \(parent or ancestor of Image\))'
if grep -E '^ *(.\[[0-9;]*m)* *(WARN|ERROR|CRITICAL|FATAL)' "$log" |
    grep -vE "gamesnack: library: |$image at [^ ]*: (Error decoding|Cannot open): file://[^ ]*/art/broken"; then
    die "warnings or errors in the log"
fi

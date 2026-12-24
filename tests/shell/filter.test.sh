#!/usr/bin/env bash
# Categories, search, favorites, hidden games, the own order and where the
# selection goes, inside a nested niri. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs=""
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json

# game ID TITLE LASTPLAYED
game() {
    jq -nc --arg id "$1" --arg title "$2" --argjson last "$3" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $last, launch: ["true"]}'
}

{
    game steam:cafe "Éclair Café" 900
    game steam:creed "Assassin's Creed" 800
    game steam:life "Half-Life 2" 0
    game lutris:gta "Grand Theft Auto V" 700
    game heroic:street "Straße der Øre" 600
    game shortcuts:doom "DOOM (2016) .*+?[" 0
    game manual:mon "Pokémon ÆON" 0
    game other:night "İstanbul Nights" 500
} | jq -cs . >"$library"

everything='["steam:cafe","steam:creed","lutris:gta","heroic:street","other:night",
    "shortcuts:doom","steam:life","manual:mon"]'

# ids DESCRIPTION JSON-ARRAY
ids() {
    expect_view "$1" ".ids == $2"
}

selected() {
    expect_view "$1: selected" ".selectedId == \"$2\" and .ids[.selected] == \"$2\""
}

category() {
    expect_view "$1: category" ".category == \"$2\""
}

# pick ID: selects that game in the list shown.
pick() {
    local index
    index=$(debug view | grep -m1 '^{' | jq --arg id "$1" '.ids | index($id)')
    [[ $index != null ]] || die "$1 is not listed: $(debug view)"
    debug select "$index"
    selected "picked" "$1"
}

start
wait_for "the surface" surface_up
ids "the default order" "$everything"
expect_view "the categories" '[.categories[] | [.key, .name, .count]] == [["all", "All", 8],
    ["recent", "Recent", 5], ["source:steam", "Steam", 3], ["source:heroic", "Heroic", 1],
    ["source:lutris", "Lutris", 1], ["source:shortcuts", "Non-Steam", 1], ["source:manual", "Your games", 1],
    ["source:other", "Other", 1]] and .category == "all" and .search == ""'
status_is '.category == "all" and .search == "" and .games == 8' || die "status: $("$cli" status)"

# Sources, Recent, and stepping through them.
debug setCategory source:steam
ids "steam" '["steam:cafe","steam:creed","steam:life"]'
status_is '.category == "source:steam" and .games == 3' || die "status: $("$cli" status)"
debug setCategory recent
ids "recent" '["steam:cafe","steam:creed","lutris:gta","heroic:street","other:night"]'
debug setCategory source:gog
debug setCategory favorites
debug setCategory hidden
debug setCategory ""
category "none of these exists" recent
debug setCategory all
debug nextCategory 1
category "the next" recent
debug nextCategory -1
category "back" all
debug nextCategory -1
category "round to the last" source:other
debug nextCategory 1
category "round to the first" all
debug nextCategory 10
category "a long way" source:steam
debug setCategory all

# Search: without case and accents, every word, all categories.
# search TEXT JSON-ARRAY
search() {
    debug setSearch "$1"
    ids "search '$1'" "$2"
}
search "eclair cafe" '["steam:cafe"]'
search "CAFÉ éclair" '["steam:cafe"]'
search "assassins" '["steam:creed"]'
search "ASSASSIN’S  cr" '["steam:creed"]'
search "strasse ore" '["heroic:street"]'
search "aeon pokemon" '["manual:mon"]'
search "istanbul" '["other:night"]'
search "2 life half" '["steam:life"]'
search "(2016) .*+?[" '["shortcuts:doom"]'
search ".*" '["shortcuts:doom"]'
search "a" '["steam:cafe","steam:creed","lutris:gta","heroic:street","other:night","steam:life","manual:mon"]'
status_is '.search == "a" and .category == "all"' || die "status: $("$cli" status)"
search '\d' '[]'
debug report | grep -m1 '^{' | jq -e '.empty and .count == 0 and .play == null and .ready' >/dev/null ||
    die "nothing found: $(debug report)"
search "   " "$everything"
debug setCategory source:heroic
search "creed" '["steam:creed"]'
category "searching keeps the category" source:heroic
search "" '["heroic:street"]'
debug setSearch creed
debug setCategory source:lutris
ids "a category ends the search" '["lutris:gta"]'
expect_view "no search" '.search == ""'
debug setCategory all

# The selection stays on its game where it can.
pick steam:creed
debug setCategory source:steam
selected "in the other list too" steam:creed
debug setCategory all
selected "and back" steam:creed
debug setCategory source:heroic
selected "not there: the first" heroic:street
debug setCategory all
selected "still that one" heroic:street
pick lutris:gta
debug setSearch a
selected "a result" lutris:gta
debug setSearch ""
selected "kept" lutris:gta
debug setSearch cafe
selected "not a result" steam:cafe

# Favorites and the own order.
debug setSearch ""
debug toggleFavorite steam:creed
debug toggleFavorite lutris:gta
debug toggleFavorite steam:cafe
expect_view "the category" '.categories[1] == {key: "favorites", name: "Favorites", count: 3}'
debug setCategory favorites
ids "by default as elsewhere" '["steam:cafe","steam:creed","lutris:gta"]'
debug move lutris:gta -1
ids "moved up" '["steam:cafe","lutris:gta","steam:creed"]'
debug move lutris:gta -5
ids "to the front" '["lutris:gta","steam:cafe","steam:creed"]'
debug move steam:cafe 1
ids "moved down" '["lutris:gta","steam:creed","steam:cafe"]'
debug move lutris:gta -1
debug move steam:cafe 1
debug move steam:life 1
ids "no further" '["lutris:gta","steam:creed","steam:cafe"]'
debug toggleFavorite heroic:street
ids "a new one at the end" '["lutris:gta","steam:creed","steam:cafe","heroic:street"]'
pick steam:cafe
debug move steam:cafe -1
selected "the selection moves with it" steam:cafe
ids "moved" '["lutris:gta","steam:cafe","steam:creed","heroic:street"]'
debug setHidden steam:creed true
ids "a hidden one is left out" '["lutris:gta","steam:cafe","heroic:street"]'
debug move heroic:street -1
ids "moved past it" '["lutris:gta","heroic:street","steam:cafe"]'
debug setHidden steam:creed false
ids "and keeps its place" '["lutris:gta","heroic:street","steam:cafe","steam:creed"]'
debug setCategory all
ids "the order is for favorites only" "$everything"
debug setCategory favorites

# Taking favorites away: the next one is selected; after the last, All.
pick heroic:street
debug toggleFavorite heroic:street
selected "the following one" steam:cafe
debug toggleFavorite lutris:gta
debug toggleFavorite steam:creed
selected "still" steam:cafe
debug toggleFavorite steam:cafe
category "nothing left" all
ids "all of them" "$everything"
selected "the same game" steam:cafe
expect_view "no category" '[.categories[].key] | index("favorites") == null'

# Hidden games appear nowhere else.
pick lutris:gta
debug setHidden lutris:gta true
selected "the following one" heroic:street
ids "gone" "$(jq -c '. - ["lutris:gta"]' <<<"$everything")"
expect_view "listed apart" '.hidden == ["lutris:gta"] and ([.categories[].key] | index("source:lutris") == null)
    and ([.categories[].key] | index("hidden") == null) and .categories[0].count == 7'
search "theft" '[]'
debug setSearch ""
debug setCategory hidden
ids "the hidden ones" '["lutris:gta"]'
debug nextCategory 1
category "not among those stepped through" all
debug setCategory hidden
debug setHidden lutris:gta false
category "none hidden any more" all
ids "back" "$everything"
debug setCategory source:heroic
debug setHidden heroic:street true
category "a source without games" all
debug setHidden heroic:street false

# The last category is not kept over a restart.
debug setCategory source:steam
# Changes in quick succession are written together, a little later.
sleep 0.5
stop
start
wait_for "the surface" surface_up
ids "All at the start" "$everything"
category "after a restart" all

# Our own launches count like the launcher's, also for Recent.
stop
printf '{"history": {"steam:life": {"last": 950, "count": 2}, "steam:creed": {"last": 5, "count": 1}}}' >"$state"
start
wait_for "the surface" surface_up
ids "launched by us" '["steam:life","steam:cafe","steam:creed","lutris:gta","heroic:street","other:night",
    "shortcuts:doom","manual:mon"]'
selected "the first" steam:life
entry=$(debug game)
jq -e '.lastPlayed == 950 and .launches == 2 and .favorite == false and .hidden == false' <<<"$entry" >/dev/null ||
    die "the entry: $entry"
debug toggleFavorite steam:life
entry=$(debug game)
jq -e '.favorite' <<<"$entry" >/dev/null || die "the entry: $entry"

# Recent holds 20 at most.
jq -nc '[range(30) | {id: "test:\(.)", source: "test", title: "Game \(.)", lastPlayed: (1000 - .),
    launch: ["true"]}]' >"$library.tmp"
mv "$library.tmp" "$library"
expect_view "thirty" '.ids | length == 30'
debug setCategory recent
expect_view "the latest twenty" '(.ids | length) == 20 and .ids[0] == "test:0" and .ids[-1] == "test:19"'
expect_view "their count" '.categories[] | select(.key == "recent") | .count == 20'
log_clean
stop

# 2000 games.
rm -f -- "$state" "$library"
"$root/tests/ui/sample-library.sh" 2000
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
since=${EPOCHREALTIME/[.,]/}
wait_for "GameSnack to answer" status_is '.games == 2000'
wait_for "the surface" surface_up
printf '2000 games: listed %d ms after the start\n' $(((${EPOCHREALTIME/[.,]/} - since) / 1000))

# timed DESCRIPTION FILTER COMMAND...: the command and what it leads to within
# 1.5 s, the calls of qs included.
timed() {
    local what=$1 filter=$2 from=${EPOCHREALTIME/[.,]/} took
    shift 2
    debug "$@"
    expect_view "$what" "$filter"
    took=$(((${EPOCHREALTIME/[.,]/} - from) / 1000))
    printf '2000 games: %s in %d ms\n' "$what" "$took"
    ((took < 1500)) || die "$what took $took ms"
}
timed "a search" '(.ids | length) == 100 and .ids[0] == "sample:1"' setSearch "copper tides"
timed "a narrower search" '.ids == ["sample:1981"]' setSearch "copper tides 100"
timed "no search" '.ids | length == 2000' setSearch ""
timed "a favorite" '.favorites == ["sample:1500"]' toggleFavorite sample:1500
timed "a hidden game" '.ids | length == 1999' setHidden sample:7 true
timed "a category" '.ids == ["sample:1500"]' setCategory favorites
timed "All" '.ids | length == 1999' setCategory all
debug select 1998
timed "the last one, searching" '.ids | length == 100' setSearch "marrow"

# At rest, after all that, nothing is drawn.
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
(($(frames) > 0)) || die "no frames were counted at all"
sleep 2
before=$(frames)
sleep 5
(($(frames) == before)) || die "frames at rest"
log_clean
stop

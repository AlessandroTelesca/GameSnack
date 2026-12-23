#!/usr/bin/env bash
# Matching, what is asked for, what is remembered, and odd ids and titles.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_key
api=https://www.steamgriddb.com/api/v2
filters="types=static&nsfw=false&humor=false&epilepsy=false"
mimes="mimes=image/png,image/jpeg,image/webp"

# Forgets the calls and the store.
again() {
    reset_calls
    unroute
    rm -f -- "${FAKE:?}/search.json"
    rm -rf -- "${store:?}"
}

# The URLs asked of the API, without the filters.
asked() {
    requests | awk -v api="$api/" 'index($2, api) == 1 { sub(/\?.*/, "", $2); print substr($2, length(api) + 1) }' |
        paste -sd' '
}

# Steam, by appid.
library "$(game steam:730 "Sample Shooter")"
fetch
eq "steam" "0 gamesnack artwork: 3 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
eq "steam: api" \
    "auth $api/grids/steam/730?dimensions=600x900&styles=alternate,white_logo,material&$mimes&$filters
auth $api/heroes/steam/730?dimensions=1920x620,3840x1240&styles=alternate,material&$mimes&$filters
auth $api/logos/steam/730?mimes=image/png,image/webp&$filters" "$(requests | grep ' https://www')"
eq "steam: images without the key" 3 "$(requests | grep -c '^plain https://cdn2\.steamgriddb\.com/')"
eq "steam: calls" 6 "$(calls)"
sha=$(printf 'steam:730' | sha256sum)
sha=${sha%% *}
for kind in cover hero logo; do
    eq "steam: $kind" "$store/$sha-$kind.png" "$(applied steam:730 $kind)"
    eq "steam: $kind outcome" ok "$(outcome steam:730 $kind)"
done
eq "store mode" "700 600" "$(stat -c %a "$store") $(stat -c %a "$store/$sha-cover.png")"
reset_calls
fetch
eq "second run" "0 gamesnack artwork: nothing to do 0" "$status $out $(calls)"
# Also when the library already has the paths of the store.
"$artwork" apply <"$library" >"$tmp/applied.json"
fetch "$tmp/applied.json"
eq "applied library" "0 gamesnack artwork: nothing to do 0" "$status $out $(calls)"
# A deleted file is fetched again, alone.
rm -- "${store:?}/${sha:?}-hero.png"
eq "deleted file is not applied" "" "$(applied steam:730 hero)"
fetch "$tmp/applied.json"
eq "deleted file" "heroes/steam/730" "$(asked)"
[[ -f $store/$sha-hero.png ]] || fail "hero not fetched again"

# Only what is missing.
again
library "$(game steam:10 "Partly" /own/cover.png "" /own/logo.png)"
fetch
eq "missing only" "heroes/steam/10" "$(asked)"

# The type of the image decides the extension.
again
route '[[ $url == $cdn/heroes/* ]] && { jpg; return; }; [[ $url == $cdn/logos/* ]] && { webp; return; }; return 1'
library "$(game steam:11 "Types")"
fetch
eq "types" ".png .jpg .webp" "$(for kind in cover hero logo; do
    path=$(applied steam:11 $kind)
    printf '.%s\n' "${path##*.}"
done | paste -sd' ')"

# Title search: case, punctuation and trademark signs do not count.
again
search "1|Hollow Knight: Silksong" "2|HOLLOW KNIGHT" "3|Hollow"
library "$(game heroic:hk "Hollow Knight™")"
fetch
eq "title match" "search/autocomplete/Hollow%20Knight grids/game/2 heroes/game/2 logos/game/2" "$(asked)"
eq "title match: applied" ok "$(outcome heroic:hk cover)"

# matches TITLE TERM GAMEID|- RESULT...
matches() {
    local title=$1 term=$2 id=$3
    shift 3
    again
    search "$@"
    library "$(game manual:x "$title" "" /h.png /l.png)"
    fetch
    local expected="search/autocomplete/$term"
    [[ $id == - ]] || expected+=" grids/game/$id"
    eq "match of '$title'" "$expected" "$(asked)"
    [[ $id != - ]] || eq "'$title' is remembered" nomatch "$(outcome manual:x cover)"
}
matches "Hollow Knight" "Hollow%20Knight" - "1|Hollow Knight: Silksong" "3|Hollow" "4|Hollow Knight 2"
matches "Portal 2" "Portal%202" - "1|Portal" "2|Portal II"
matches "Baldur's Gate 3" "Baldur%27s%20Gate%203" 5 "5|Baldurs Gate 3"
matches "Ratchet & Clank" "Ratchet%20%26%20Clank" 6 "6|Ratchet and Clank"
matches "The Witcher 3: Wild Hunt - Game of the Year Edition" \
    "The%20Witcher%203%3A%20Wild%20Hunt" 7 "7|The Witcher 3: Wild Hunt"
matches "Sample (GOTY Edition)" "Sample" 8 "8|Sample"
matches "Sample GOTY" "Sample" 9 "9|Sample GOTY" "10|Sample"
matches "Sample Definitive Edition" "Sample%20Definitive%20Edition" - "1|Sample"
matches "Sample Remastered" "Sample%20Remastered" - "1|Sample"
matches "Sample" "Sample" - "1|Sample Remastered" "2|Sample 2"
matches "DOOM" "DOOM" - "1|DOOM|true" "2|Doom|true"
matches "Doom" "Doom" - "1|DOOM" "2|Doom"
matches "Prey" "Prey" 2 "1|Prey" "2|Prey|true"
matches "GOTY" "GOTY" 3 "3|Goty"

# Negative results are remembered for about 30 days.
again
route '[[ $url == $api/heroes/* ]] && { json "{\"success\":true,\"data\":[]}"; return; }
       [[ $url == $api/logos/* ]] && { code=404; json "{\"success\":false}"; return; }; return 1'
library "$(game steam:20 "Cover Only")" "$(game lutris:gone "Not There")"
fetch
eq "negative" "0 gamesnack artwork: 1 downloaded, 5 not found, 0 failed, 0 games left" "$status $out"
eq "negative: outcomes" "ok none none nomatch" \
    "$(outcome steam:20 cover) $(outcome steam:20 hero) $(outcome steam:20 logo) $(outcome lutris:gone cover)"
reset_calls
fetch
eq "negative cache" "0 0" "$status $(calls)"
# age DAYS
age() {
    jq --argjson by "$(($1 * 86400))" '.games[].art[].at -= $by' "$index" >"$tmp/index"
    cp "$tmp/index" "$index"
}
age 29
fetch
eq "after 29 days" 0 "$(calls)"
age 2
fetch
eq "after 31 days" "heroes/steam/20 logos/steam/20 search/autocomplete/Not%20There" \
    "$(asked | tr ' ' '\n' | sort | paste -sd' ')"
# Another title is another game for all sources but Steam.
reset_calls
library "$(game steam:20 "New Name")" "$(game lutris:gone "New Title")"
fetch
eq "changed title" "search/autocomplete/New%20Title" "$(asked)"

# A run does a limited number of games, those never tried first.
again
library "$(game steam:1 One "" "" "" 10)" "$(game steam:2 Two "" "" "" 30)" "$(game steam:3 Three "" "" "" 20)"
GAMESNACK_ARTWORK_LIMIT=2 fetch
eq "limit" "0 gamesnack artwork: 6 downloaded, 0 not found, 0 failed, 1 games left" "$status $out"
eq "recently played first" "grids/steam/2 heroes/steam/2 logos/steam/2 grids/steam/3 heroes/steam/3 logos/steam/3" "$(asked)"
reset_calls
GAMESNACK_ARTWORK_LIMIT=2 fetch
eq "the rest" "grids/steam/1 heroes/steam/1 logos/steam/1" "$(asked)"
again
GAMESNACK_ARTWORK_DEADLINE=0 fetch
eq "deadline" "0 gamesnack artwork: 0 downloaded, 0 not found, 0 failed, 3 games left 0" "$status $out $(calls)"

# Ids and titles are anything at all.
again
search "4|Sample"
long=manual:$(printf 'x%.0s' {1..5000})
ids=("manual:../../../escape" "lutris:a/b" "lutris:a_b" "$long" "manual:ü 漢字 ✓" 'manual:$(touch pwned)'
    "manual:two
lines" "steam:../../x" "steam:12,13" "shortcuts:-rf *")
games=()
for id in "${ids[@]}"; do
    games+=("$(game "$id" Sample)")
done
library "${games[@]}" "$(game "" Sample)" '{"id": 5}' '"text"' "$(game steam:1 One /a /b /c)"
cd "$tmp"
fetch
eq "odd ids" "0 gamesnack artwork: 30 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
eq "odd ids: a file each" 30 "$(stored)"
eq "odd ids: safe names" 30 "$(find "$store" -type f -regextype posix-extended -regex '.*/[0-9a-f]{64}-(cover|hero|logo)\.png' | wc -l)"
[[ ! -e pwned && ! -e escape && ! -e $XDG_DATA_HOME/escape ]] || fail "a file was made from an id"
[[ $(requests) != *steam/1[23]* && $(requests) != *steam/..* ]] || fail "not an appid: $(requests)"
"$artwork" apply <"$library" >"$tmp/applied.json"
eq "odd ids: applied" 30 "$(jq '[.[] | objects | .cover, .hero, .logo | strings | select(contains("steamgriddb"))] | length' "$tmp/applied.json")"

again
search "4|Nothing"
titles=('Say "Hello"' '$(touch pwned) `id`' '100% {a,b} [1-3]' 'two
lines' '../..' '..' '' '™' 'a#b?c&d=e' "$(printf 'long %.0s' {1..100})" '-rf' 'Ünïcode 漢字')
games=()
for i in "${!titles[@]}"; do
    games+=("$(game "manual:$i" "${titles[i]}")")
done
library "${games[@]}"
fetch
eq "odd titles: status" 0 "$status"
eq "odd titles: all remembered" "${#titles[@]}" "$(jq '[.games[] | select(.art.cover.outcome == "nomatch")] | length' "$index")"
[[ ! -e pwned ]] || fail "a title was run"
while read -r _ url; do
    term=${url#"$api/search/autocomplete/"}
    [[ $url == "$api/search/autocomplete/"* && $term =~ ^([A-Za-z0-9._~-]|%[0-9A-F]{2})+$ ]] ||
        fail "not an encoded search: $url"
done < <(requests)
# Titles without a single letter or digit, and very long ones, are not sent.
eq "odd titles: searches" 7 "$(calls)"
no_leftovers

finish

#!/usr/bin/env bash
# Manual games and art overrides through scan.sh.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

manifest "$steam" 1 "Steam Game"
cache=$steam/appcache/librarycache/1
file "$cache/library_600x900.jpg"

# field ID KEY, of the last scan.
of() {
    jq -r --arg id "$1" --arg key "$2" '.[] | select(.id == $id) | .[$key]' <<<"$json"
}

scan_json
eq "without games.json" steam:1 "$(jq -r 'map(.id) | join(" ")' <<<"$json")"

png "$tmp/c.png"
jpg "$tmp/h.jpg"
added --title "Kettle \"two\"" --cover "$tmp/c.png" -- true "a b" $'c\nd'
game=$id
manual art steam:1 cover "$tmp/c.png"
manual art steam:1 hero "$tmp/h.jpg"
manual art steam:404 hero "$tmp/h.jpg"
cover=$(stored "$game" .cover)
hero=$(jq -r '.art["steam:1"].hero' "$store")

scan_json
eq "the manual game" '{"id":"'"$game"'","source":"manual","title":"Kettle \"two\"","lastPlayed":0,"playtimeMin":0,"cover":"'"$cover"'","hero":"","logo":"","launch":["true","a b","c\nd"]}' \
    "$(jq -c --arg id "$game" '.[] | select(.id == $id)' <<<"$json")"
eq "the override wins over the launcher's file" "$cover" "$(of steam:1 cover)"
eq "override where there was nothing" "$hero" "$(of steam:1 hero)"
eq "nine keys" '["cover","hero","id","lastPlayed","launch","logo","playtimeMin","source","title"]' \
    "$(jq -c 'map(keys) | unique[]' <<<"$json")"

# A copy that is gone does not count.
rm -- "$cover" "$hero"
scan_json
eq "missing override" "$cache/library_600x900.jpg|" "$(of steam:1 cover)|$(of steam:1 hero)"
eq "missing art of a manual game" "" "$(of "$game" cover)"

manual edit "$game" --cover "$tmp/c.png"
manual art steam:1 hero "$tmp/h.jpg"
run "$scan"
eq "written" "0 gamesnack scan: 2 games, changed" "$status $out"

# A damaged games.json keeps the manual games, and says so.
good=$(content)
printf '{"version": 1, "games": [' >"$store"
run "$scan"
eq "damaged: status" 0 "$status"
has "damaged: adapter" "$err" "manual adapter failed (exit status 1), keeping its previous entries"
has "damaged: overrides" "$err" "games.json cannot be read, the art set by hand is left out"
eq "damaged: the game stays" 1 "$(jq '[.[] | select(.source == "manual")] | length' "$library")"
eq "damaged: untouched, no copy" '{"version": 1, "games": [|1' "$(content)|$(find "${store%/*}" -name 'games.json*' | wc -l)"
printf '%s\n' "$good" >"$store"

# Downloaded art fills what is still empty.
art=$XDG_DATA_HOME/gamesnack/artwork/steamgriddb
sum=$(printf 'steam:1' | sha256sum)
sum=${sum%% *}
for kind in cover hero logo; do
    file "$art/$sum-$kind.png"
done
jq -n --arg sum "$sum" '{version: 1, games: {"steam:1": {title: "Steam Game",
    art: (["cover", "hero", "logo"] | map({key: ., value: {outcome: "ok", at: 1,
        file: "\($sum)-\(.).png"}}) | from_entries)}}}' >"$art/index.json"
scan_json
eq "set by hand stays, the empty one is filled" \
    "$(stored "$game" .cover)|$hero|$art/$sum-logo.png" \
    "$(of "$game" cover)|$(of steam:1 hero)|$(of steam:1 logo)"
manual art steam:1 cover --clear
scan_json
eq "the launcher's file before the download" "$cache/library_600x900.jpg" "$(of steam:1 cover)"

# No games.json, no manual games; scan.sh never downloads.
manual remove "$game"
mkdir -p "$tmp/bin"
for tool in curl wget; do
    printf '#!/bin/sh\necho %s >>"%s"\nexit 1\n' "$tool" "$tmp/calls" >"$tmp/bin/$tool"
    chmod +x "$tmp/bin/$tool"
done
mkdir -p "$HOME/.config/gamesnack"
printf '{"steamGridDbKey": "0123456789abcdef"}' >"$HOME/.config/gamesnack/settings.json"
PATH=$tmp/bin:$PATH run "$scan"
eq "after remove" "0 steam:1" "$status $(jq -r 'map(.id) | join(" ")' "$library")"
[[ ! -e $tmp/calls ]] || fail "network tools were called: $(<"$tmp/calls")"

# artwork.sh failing changes nothing but is said.
copy=$tmp/copy
mkdir -p "$copy"
cp -R "$root/backend" "$copy/"
printf 'cat >/dev/null; echo half; exit 65\n' >"$copy/backend/artwork.sh"
run bash "$copy/backend/scan.sh" --stdout
eq "failing apply: status" 0 "$status"
has "failing apply: warning" "$err" "cannot add the downloaded art"
eq "failing apply: the library" "steam:1" "$(jq -r 'map(.id) | join(" ")' <<<"$out")"
eq "failing apply: without the download" "" "$(jq -r '.[0].logo' <<<"$out")"
eq "no temporary files" "" "$(ls -A "$TMPDIR")"

finish

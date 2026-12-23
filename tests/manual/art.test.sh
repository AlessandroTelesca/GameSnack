#!/usr/bin/env bash
# Images: copied, replaced, cleared, and checked.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

src="$tmp/my pictures"
png "$src/a.png"
jpg "$src/b.jpg"
webp "$src/c.webp" VP8X
# The name does not decide what a file is.
jpg "$src/-d.png" 10 10

added --title Art --cover "$src/a.png" --hero "$src/b.jpg" --logo "$src/c.webp" -- true
game=$id
cover=$(stored "$game" .cover)
hero=$(stored "$game" .hero)
logo=$(stored "$game" .logo)
for pair in "$cover|png|a.png" "$hero|jpg|b.jpg" "$logo|webp|c.webp"; do
    IFS='|' read -r copy extension original <<<"$pair"
    [[ $copy =~ ^"$artdir"/[0-9a-f]{64}\.$extension$ ]] || fail "name of the copy: $copy"
    cmp -s -- "$copy" "$src/$original" || fail "$original: the copy differs"
    eq "$original: mode" 600 "$(stat -c %a "$copy")"
done
mv "$src" "$tmp/moved"
[[ -f $cover && -f $hero && -f $logo ]] || fail "moving the originals broke the art"
mv "$tmp/moved" "$src"

# Replacing removes the copy that is no longer used; relative and dashed names.
cd "$src"
manual edit "$game" --cover -d.png
eq "replace: status" "0 " "$status $err"
new=$(stored "$game" .cover)
[[ $new == *.jpg && $new != "$cover" ]] || fail "replace: $new"
[[ ! -e $cover ]] || fail "replace: the old copy stays"
eq "replace: copies" 3 "$(copies)"
# The stored copy given again stays as it is.
manual edit "$game" --cover "$new"
eq "own copy" "0 $new" "$status $(stored "$game" .cover)"
[[ -f $new ]] || fail "own copy: gone"
manual art "$game" cover -- -d.png
eq "art with --" 0 "$status"
cd "$root"

manual edit "$game" --hero ""
eq "edit, empty" "0 |2" "$status $(stored "$game" .hero)|$(copies)"
manual --json art "$game" logo --clear
eq "art --clear on a manual game" '{"id":"'"$game"'","art":{"cover":"'"$new"'","hero":"","logo":""}}' \
    "$(jq -c '{id, art}' <<<"$out")"
eq "cleared" 1 "$(copies)"
eq "no override for a manual game" '{}' "$(jq -c .art "$store")"

# Any other game gets an override.
manual art steam:730 hero "$src/b.jpg"
eq "override" "0 gamesnack manual: hero set for steam:730" "$status $out"
manual --json art "heroic:legendary:A.b" cover "$src/a.png"
eq "override, JSON" "$cover" "$(jq -r .art.cover <<<"$out")"
manual art steam:730 cover "$src/a.png"
eq "one copy for two games" 3 "$(copies)"
manual list
has "list: override" "$out" $'art\tsteam:730\thero\t'"$hero"
manual art steam:730 cover --clear
eq "clear" "0 gamesnack manual: cover cleared for steam:730" "$status $out"
[[ -f $cover ]] || fail "removed a copy that another game uses"
manual art heroic:legendary:A.b cover --clear
[[ ! -e $cover ]] || fail "the copy stays after the last use"
manual art steam:730 hero --clear
eq "no empty entries" '{}' "$(jq -c .art "$store")"
manual art steam:999 hero --clear
eq "clearing nothing" 0 "$status"

# Removing a game removes its copies.
manual remove "$game"
eq "after remove" 0 "$(copies)"

# What is refused. Nothing changes and no copy stays.
added --title Plain -- true
game=$id
before=$(content)
printf 'GIF89a......' >"$tmp/x.gif"
printf '<svg/>' >"$tmp/x.svg"
: >"$tmp/empty.png"
png "$tmp/big.png"
truncate -s $((30 * 1024 * 1024 + 1)) "$tmp/big.png"
mkfifo "$tmp/fifo.png"
# refused STATUS MESSAGE ARGS...
refused() {
    local wanted=$1 message=$2
    shift 2
    manual "$@"
    eq "$*: status" "$wanted" "$status"
    has "$*: message" "$err" "$message"
    eq "$*: nothing changed" "$before" "$(content)"
    eq "$*: no copy" 0 "$(copies)"
    no_leftovers "$*"
}
for bad in x.gif x.svg empty.png; do
    refused 65 "not a PNG, JPEG or WebP image" art steam:1 cover "$tmp/$bad"
done
refused 65 "larger than 30 MiB" art steam:1 cover "$tmp/big.png"
refused 65 "not a file" art steam:1 cover "$tmp/fifo.png"
refused 65 "not a file" art steam:1 cover "$tmp"
refused 65 "not a file" art steam:1 cover /dev/zero
refused 66 "no such file" art steam:1 cover "$tmp/absent.png"
refused 66 "no such file" add --title x --cover "$tmp/absent.png" -- true
refused 65 "not a PNG" edit "$game" --title New --cover "$tmp/x.gif"
# A good image before a bad one: its copy does not stay.
refused 65 "not a PNG" add --title x --cover "$src/a.png" --hero "$tmp/x.gif" -- true
refused 66 "no manual game" art manual:none cover "$src/a.png"
refused 64 "not cover, hero or logo: icon" art steam:1 icon "$src/a.png"
refused 64 "not a game id" art 730 cover "$src/a.png"
refused 64 "not a game id" art steam: cover "$src/a.png"
refused 64 "a file or --clear" art steam:1 cover
refused 64 "no file given" art steam:1 cover ""
refused 64 "art --clear needs" art steam:1 cover "$src/a.png" --clear

finish

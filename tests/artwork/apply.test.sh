#!/usr/bin/env bash
# apply fills empty art from the store, and nothing else.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

apply() {
    status=0
    "$artwork" apply <"$1" >"$tmp/out" 2>"$tmp/err" || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
}

# Extra fields and an unusual order.
cat >"$tmp/in.json" <<'JSON'
[{"logo": "", "id": "steam:2", "title": "Second", "cover": "", "extra": {"z": 1, "a": null}, "hero": ""},
 {"id": "steam:1", "title": "Renamed", "cover": "/own/cover.png", "hero": "", "logo": ""},
 {"id": "lutris:same", "title": "Same", "cover": "", "hero": "", "logo": ""},
 {"id": "lutris:other", "title": "Now Another Game", "cover": "", "hero": "", "logo": ""},
 {"id": "steam:3", "title": "Unknown", "cover": "", "hero": "", "logo": ""},
 {"id": 7, "cover": ""}, "text", null]
JSON

apply "$tmp/in.json"
eq "no store: status" 0 "$status"
eq "no store: unchanged" "$(jq . "$tmp/in.json")" "$out"
[[ ! -e $store ]] || fail "apply made a store"

mkdir -p "$store"
a=$(printf 'a%.0s' {1..64})
b=$(printf 'b%.0s' {1..64})
c=$(printf 'c%.0s' {1..64})
for name in "$a-cover.png" "$a-hero.jpg" "$a-logo.webp" "$b-cover.png" "$b-hero.png" \
    "$c-cover.png" "$c-hero.png"; do
    echo x >"$store/$name"
done
: >"$store/$c-logo.png"
echo x >"$tmp/outside-cover.png"
jq -n --arg a "$a" --arg b "$b" --arg c "$c" '
    def ok($f): {outcome: "ok", at: 1, file: $f};
    {version: 1, notBefore: 0, games: {
        "steam:2": {title: "Old Name", art: {cover: ok("\($a)-cover.png"),
            hero: ok("\($a)-hero.jpg"), logo: ok("\($a)-logo.webp")}},
        "steam:1": {title: "First", art: {cover: ok("\($b)-cover.png"),
            hero: ok("\($b)-hero.png"), logo: ok("\($b)-logo.png")}},
        "lutris:same": {title: "Same", art: {cover: ok("\($c)-cover.png"),
            hero: {outcome: "rejected", at: 1, file: "\($c)-hero.png"}, logo: ok("\($c)-logo.png")}},
        "lutris:other": {title: "Before", art: {cover: ok("\($c)-cover.png")}},
        "steam:3": {title: "Unknown", art: {cover: ok("../../../outside-cover.png"),
            hero: ok("\($a)-cover.png"), logo: "junk"}}}}' >"$index"
cp "$index" "$tmp/index.good"

apply "$tmp/in.json"
eq "status" 0 "$status"
expected=$(jq --arg s "$store" --arg a "$a" --arg b "$b" --arg c "$c" '
    .[0].cover = "\($s)/\($a)-cover.png" | .[0].hero = "\($s)/\($a)-hero.jpg"
    | .[0].logo = "\($s)/\($a)-logo.webp"
    # The logo of steam:1 is gone from the store, the one of lutris:same is empty.
    | .[1].hero = "\($s)/\($b)-hero.png"
    | .[2].cover = "\($s)/\($c)-cover.png"' "$tmp/in.json")
eq "filled" "$expected" "$out"
eq "order of fields" "$(jq -c 'map(objects | keys_unsorted)' "$tmp/in.json")" \
    "$(jq -c 'map(objects | keys_unsorted)' <<<"$out")"

rm -- "${store:?}/${a:?}-hero.jpg"
apply "$tmp/in.json"
eq "a deleted file" "" "$(jq -r '.[0].hero' <<<"$out")"

for damaged in 'not json' '' '[]' '{"games": 5}' '{"games": {"steam:2": 5}}' \
    '{"games": {"steam:2": {"art": []}}}'; do
    printf '%s' "$damaged" >"$index"
    apply "$tmp/in.json"
    eq "damaged index '$damaged'" "0 $(jq -c . "$tmp/in.json")" "$status $(jq -c . <<<"$out")"
done
cp "$tmp/index.good" "$index"

for input in '{"id": "steam:2"}' 'nonsense' '' '[] []'; do
    printf '%s' "$input" >"$tmp/bad.json"
    apply "$tmp/bad.json"
    eq "input '$input'" "65 " "$status $out"
done

# Switched off or without a key, what is there is still used.
settings_key false
apply "$tmp/in.json"
eq "switched off" "$store/$a-cover.png" "$(jq -r '.[0].cover' <<<"$out")"

# 100 games, all with art in the store.
for i in {1..100}; do
    name=$(printf '%064d' "$i")
    for kind in cover hero logo; do
        echo x >"$store/$name-$kind.png"
    done
done
jq -n '{version: 1, games: ([range(1; 101) as $i | {key: "steam:\($i)", value: {title: "t",
    art: ([("cover", "hero", "logo") as $k | {key: $k, value: {outcome: "ok", at: 1,
        file: (("0" * 64 + "\($i)")[-64:] + "-\($k).png")}}] | from_entries)}}] | from_entries)}' >"$index"
jq -n '[range(1; 101) | {id: "steam:\(.)", title: "t", cover: "", hero: "", logo: ""}]' >"$tmp/big.json"
best=999999999
for _ in 1 2 3; do
    start=${EPOCHREALTIME//[!0-9]/}
    apply "$tmp/big.json"
    took=$((${EPOCHREALTIME//[!0-9]/} - start))
    ((took >= best)) || best=$took
done
eq "100 games filled" 300 "$(jq '[.[] | .cover, .hero, .logo | select(. != "")] | length' <<<"$out")"
echo "apply for 100 games: $((best / 1000)) ms"
# Generous, as other tests run at the same time.
((best < 500000)) || fail "apply takes $((best / 1000)) ms for 100 games"

eq "calls" 0 "$(calls)"
finish

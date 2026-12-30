#!/usr/bin/env bash
# search, images and pick: what the user asks for while choosing a picture.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

api=https://www.steamgriddb.com/api/v2
cdn=https://cdn2.steamgriddb.com
cache=$XDG_CACHE_HOME/gamesnack/browse

# browse STDIN ARGS...: sets status, out and err.
browse() {
    local input=$1
    shift
    status=0
    printf '%s\n' "$input" | timeout 60 "$artwork" "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
    [[ $out$err != *"$key"* ]] || fail "$*: the key is in the output"
}

code_of() {
    jq -r 'select(.ok == false) | .error.code' <<<"$out"
}

again() {
    reset_calls
    unroute
    rm -rf -- "${cache:?}" "${store:?}" "${FAKE:?}/search.json"
}

# Three images of a kind, each with a thumbnail.
listing='listing() {
    local i data=""
    for i in 1 2 3; do
        data+=",{\"id\":$i,\"url\":\"$cdn/$1/full$i.png\",\"thumb\":\"$cdn/$1/thumb$i.png\",\"width\":600,\"height\":900,\"style\":\"alternate\",\"author\":{\"name\":\"a$i\"}}"
    done
    json "{\"success\":true,\"page\":0,\"total\":45,\"limit\":20,\"data\":[${data#,}]}"
}'
# images_route [BODY_FIRST]
images_route() {
    {
        printf '%s\n' "$listing"
        printf 'route() {\n%s\nif [[ $url == "$api"/grids/game/* ]]; then listing grid; return; fi\nreturn 1\n}\n' "${1-}"
    } >"$FAKE/routes"
}

# Without a key nothing is sent.
printf '{}\n' >"$settings"
for command in "search" "images 5 cover" "pick cover"; do
    # shellcheck disable=SC2086
    browse "$cdn/grid/full1.png" $command
    eq "no key, $command" "78 no_key 0" "$status $(code_of) $(calls)"
done

# The switch for automatic fetching and hidden games do not count.
settings_key false
mkdir -p "${store%/artwork/*}"
printf 'nonsense' >"${store%/artwork/*}/state.json"
search '7|Kettle™ Deluxe|true' '8|Other'
jq '.data[0].release_date = 1300000000' "$FAKE/search.json" >"$tmp/s" && mv "$tmp/s" "$FAKE/search.json"
browse 'Kettle® "Deluxe" & co' search
eq "search" '0 {"ok":true,"games":[{"id":7,"name":"Kettle™ Deluxe","verified":true,"year":2011},{"id":8,"name":"Other","verified":false}]}' "$status $out"
eq "the term is encoded" "auth $api/search/autocomplete/Kettle%20%22Deluxe%22%20%26%20co" "$(requests)"
grep -q -- "$key" "$FAKE/argv" && fail "the key is on a command line"
grep -q Kettle "$FAKE/stdin" && fail "stdin of curl holds the title"
[[ ! -e $store ]] || fail "browsing made a store"
rm -f -- "${store%/artwork/*}/state.json"

# By appid: that game first, and not twice.
reset_calls
route 'if [[ $url == "$api/games/steam/440" ]]; then json "{\"success\":true,\"data\":{\"id\":8,\"name\":\"Other\"}}"; return; fi; return 1'
browse 'kettle' search steam:440
eq "by appid" '0 [8,true] [7,null]' "$status $(jq -c '.games[] | [.id, .exact]' <<<"$out" | paste -sd' ')"
browse '' search steam:440
eq "appid alone" '0 8' "$status $(jq -r '.games[].id' <<<"$out")"
browse '' search manual:abc
eq "nothing to search" "65 input" "$status $(code_of)"

again
browse 'nothing' search
eq "no result" "66 not_found" "$status $(code_of)"
route 'code=404; json ""'
browse 'nothing' search
eq "404" "66 not_found" "$status $(code_of)"

# A listing, then a line a thumbnail, then "done".
again
images_route
browse '' images 7 cover
eq "images: status" 0 "$status"
eq "images: lines" "page thumb thumb thumb done" "$(jq -r .type <<<"$out" | paste -sd' ')"
eq "images: page" '{"page":0,"more":true,"images":[{"id":1,"url":"'"$cdn"'/grid/full1.png","thumb":"","width":600,"height":900,"style":"alternate","author":"a1"}]}' \
    "$(head -n 1 <<<"$out" | jq -c '{page, more, images: [.images[0]]}')"
while read -r path; do
    [[ $path == "$cache"/thumbs/*.png && -s $path ]] || fail "thumbnail: $path"
done < <(jq -r 'select(.type == "thumb") | .thumb' <<<"$out")
eq "thumbnails of all" "1 2 3" "$(jq -r 'select(.type == "thumb") | .id' <<<"$out" | sort | paste -sd' ')"
has "filters" "$(requests)" "grids/game/7?dimensions=600x900,342x482,660x930&"
has "filters" "$(requests)" "&nsfw=false&humor=false&epilepsy=false&limit=20&page=0"
eq "no key for the images" 1 "$(grep -c '^auth ' "$FAKE/requests")"
# Again: what is here is not fetched again.
reset_calls
browse '' images 7 cover 1
eq "cached" "0 page done 1" "$status $(jq -r .type <<<"$out" | paste -sd' ') $(calls)"
eq "cached paths" 3 "$(head -n 1 <<<"$out" | jq '[.images[].thumb | select(. != "")] | length')"
eq "more of the second page" "1 true" "$(head -n 1 <<<"$out" | jq -r '"\(.page) \(.more)"')"
browse '' images 7 cover 2
eq "the last page" false "$(head -n 1 <<<"$out" | jq .more)"

# A thumbnail which cannot be had is "".
again
images_route 'if [[ $url == */thumb2.png ]]; then code=404; json ""; return; fi'
browse '' images 7 cover
eq "one failed" "0 1 done" "$status $(jq -s '[.[] | select(.type == "thumb" and .thumb == "")] | length' <<<"$out") $(jq -r .type <<<"$out" | tail -n 1)"

# The other kinds.
for kind in hero:heroes logo:logos icon:icons; do
    again
    browse '' images 7 "${kind%:*}"
    has "$kind" "$(requests)" "$api/${kind#*:}/game/7?"
done
again
route 'json "{\"success\":true,\"data\":[]}"'
browse '' images 7 cover
eq "no image" "66 not_found" "$status $(code_of)"
browse '' images 7 cover 1
eq "beyond the end" "0 page done" "$status $(jq -r .type <<<"$out" | paste -sd' ')"
for bad in "x cover" "7 banner" "7 cover -1" "../7 cover"; do
    # shellcheck disable=SC2086
    browse '' images $bad
    eq "bad: $bad" "64 input" "$status $(code_of)"
done

# pick
again
browse "$cdn/grid/full1.png" pick cover
eq "pick: status" 0 "$status"
path=$(jq -r .path <<<"$out")
[[ $path == "$cache"/picked/*.png && -s $path ]] || fail "picked: $path"
eq "pick: no key sent" "plain $cdn/grid/full1.png" "$(requests)"
reset_calls
browse "$cdn/grid/full1.png" pick cover
eq "picked again" "0 $path 0" "$status $(jq -r .path <<<"$out") $(calls)"
for bad in "https://example.org/a.png" "file:///etc/passwd" "$cdn/a.webm" ""; do
    browse "$bad" pick cover
    eq "pick '$bad'" "65 input 0" "$status $(code_of) $(calls)"
done
route 'printf "<html>%0200d" 0 >"$out"'
browse "$cdn/grid/html.png" pick cover
eq "not an image" "65 bad_image" "$status $(code_of)"
route jpg
browse "$cdn/logo/l.png" pick logo
eq "a logo in JPEG" "65 bad_image" "$status $(code_of)"
route 'code=302; redirect=https://example.org/a.png'
browse "$cdn/grid/away.png" pick cover
eq "redirect away" "65 bad_image 1" "$status $(code_of) $(grep -c away "$FAKE/requests")"

# Errors.
again
route 'code=401; json "{\"success\":false}"'
browse 'x' search
eq "rejected key" "77 key_rejected" "$status $(code_of)"
route 'status=7'
browse 'x' search
eq "no network" "69 offline" "$status $(code_of)"
browse "$cdn/grid/a.png" pick cover
eq "no network, pick" "69 offline" "$status $(code_of)"
route 'code=503; json ""'
browse '' images 7 cover
eq "server error" "69 offline" "$status $(code_of)"

# A short pause is waited for.
again
search '1|x'
route 'if [[ ! -e $FAKE/limited ]]; then : >"$FAKE/limited"; code=429; retry=1; json ""; return; fi; return 1'
browse 'x' search
eq "short 429" "0 2" "$status $(calls)"
# A long one is told, and remembered.
again
route 'code=429; retry=900; json ""'
browse 'x' search
eq "long 429" "75 rate_limited 900" "$status $(code_of) $(jq .error.retryAfter <<<"$out")"
reset_calls
unroute
browse 'x' search
eq "remembered" "75 rate_limited 0" "$status $(code_of) $(calls)"
[[ ! -e $index ]] || fail "browsing wrote the index"
# What fetch was told counts too.
again
mkdir -p "$store"
printf '{"version":1,"notBefore":%d,"games":{}}\n' $((EPOCHSECONDS + 600)) >"$index"
browse 'x' search
eq "notBefore of fetch" "75 rate_limited 0" "$status $(code_of) $(calls)"
# On a thumbnail.
again
images_route 'if [[ $url == */thumb*.png ]]; then code=429; retry=900; json ""; return; fi'
browse '' images 7 cover
eq "429 on thumbnails" "75 rate_limited page error" "$status $(code_of) $(jq -r .type <<<"$out" | paste -sd' ')"

# A running fetch does not block.
again
mkdir -p "$store"
search '1|x'
exec 8<"$store"
flock -n 8
browse 'x' search
eq "beside a fetch" 0 "$status"
exec 8<&-

# Killed in the middle: nothing runs on, and nothing is left.
again
images_route 'if [[ $url == */thumb*.png ]]; then png; : >"$FAKE/hanging.$BASHPID"; exec sleep 30; fi'
set -m
"$artwork" images 7 cover >"$tmp/out" 2>&1 </dev/null &
pid=$!
set +m
for ((i = 0; i < 200; i++)); do
    hanging=("$FAKE"/hanging.*)
    [[ ${#hanging[@]} -lt 3 || ! -e ${hanging[0]} ]] || break
    sleep 0.05
done
eq "three downloads at once" 3 "$(find "$FAKE" -name 'hanging.*' | wc -l)"
began=$SECONDS
kill -TERM "$pid"
status=0
wait "$pid" || status=$?
eq "killed" 143 "$status"
((SECONDS - began < 10)) || fail "not at once"
sleep 0.2
if kill -0 -- "-$pid" 2>/dev/null; then
    fail "something is still running"
    kill -KILL -- "-$pid" || true
fi
eq "nothing half-written" "" "$(find "$cache" -mindepth 1 ! -name thumbs ! -name picked)"

# The cache is bounded.
again
mkdir -p "$cache/thumbs" "$cache/picked" "$cache/.run.killed"
for file in thumbs/old picked/old thumbs/a thumbs/b picked/c; do
    head -c 1000 /dev/zero >"$cache/$file"
done
touch -d '8 days ago' "$cache/thumbs/old" "$cache/picked/old"
touch -d '2 hours ago' "$cache/.run.killed" "$cache/thumbs/a"
search '1|x'
GAMESNACK_BROWSE_MAX_BYTES=2500 browse 'x' search
eq "pruned" "picked/c thumbs/b" "$(find "$cache" -type f -printf '%P\n' | sort | paste -sd' ')"
[[ ! -e $cache/.run.killed ]] || fail "the directory of a killed run stays"

finish

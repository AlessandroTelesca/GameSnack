#!/usr/bin/env bash
# Rejected key, rate limiting, no network and bad downloads.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_key
api=https://www.steamgriddb.com/api/v2

# Forgets the calls and the store.
again() {
    reset_calls
    unroute
    rm -rf -- "${store:?}"
}
games=()
for i in {1..10}; do
    games+=("$(game steam:$i "Game $i")")
done
library "${games[@]}"

for rejected in 401 403; do
    again
    route "code=$rejected; json \"{\\\"success\\\":false,\\\"errors\\\":[\\\"$key\\\"]}\""
    fetch
    eq "$rejected: status" 77 "$status"
    eq "$rejected: line" "gamesnack artwork: 0 downloaded, 0 not found, 0 failed, 10 games left; stopped: SteamGridDB rejected the API key" "$out"
    eq "$rejected: stops at once" 1 "$(calls)"
    [[ $out$err != *"$key"* ]] || fail "$rejected: the key is in the output"
    [[ ! -e $index ]] || fail "$rejected: something was remembered"
    no_leftovers "$rejected"
done

# A short pause is waited for.
again
route 'if [[ $url == $api/grids/* && ! -e $FAKE/limited ]]; then
    : >"$FAKE/limited"; code=429; retry=1; json ""; return; fi; return 1'
library "${games[0]}"
start=${EPOCHREALTIME//[!0-9]/}
fetch
took=$((${EPOCHREALTIME//[!0-9]/} - start))
eq "429 once" "0 gamesnack artwork: 3 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
eq "429 once: asked again" 2 "$(requests | grep -c "$api/grids/")"
((took >= 1000000)) || fail "did not wait for Retry-After: $took us"

# A long one ends the run, and the next ones keep away.
library "${games[@]}"
for long in 120 "$(LC_ALL=C date -u -d '+10 min' '+%a, %d %b %Y %H:%M:%S GMT')"; do
    again
    route "code=429; retry='$long'; json ''"
    fetch
    eq "429 '$long': status" 69 "$status"
    has "429 '$long': line" "$out" "10 games left; stopped: SteamGridDB asked to wait"
    eq "429 '$long': calls" 1 "$(calls)"
    reset_calls
    unroute
    fetch
    eq "429 '$long': next run" "69 gamesnack artwork: waiting, as SteamGridDB asked 0" "$status $out $(calls)"
    jq '.notBefore = 1' "$index" >"$tmp/index"
    cp "$tmp/index" "$index"
    fetch
    eq "429 '$long': after the pause" 0 "$status"
done

again
route 'code=429; retry=1; json ""'
fetch
eq "429 again and again" "69 3" "$status $(calls)"

# An image host asking to wait counts too, and leaves no part of a file.
again
route '[[ $url == $cdn/* ]] && { code=429; retry=999; png; return; }; return 1'
fetch
eq "429 from the image host" "69 0" "$status $(stored)"
no_leftovers "429"

# Offline: a few attempts, and nothing is held against the games.
for failure in 6 7 28 35 56; do
    again
    route "status=$failure; code=000"
    fetch
    eq "curl $failure: status" 69 "$status"
    has "curl $failure: line" "$out" "stopped: SteamGridDB cannot be reached"
    eq "curl $failure: calls" 3 "$(calls)"
    eq "curl $failure: remembered as" error "$(outcome steam:1 cover)"
done
reset_calls
unroute
GAMESNACK_ARTWORK_LIMIT=3 fetch
eq "online again" "0 gamesnack artwork: 9 downloaded, 0 not found, 0 failed, 7 games left" "$status $out"

# Games that fail do not stand in front of the others.
again
route '[[ $url == $api/*/steam/* ]] && { code=500; json ""; return; }; return 1'
fetch
eq "server errors" "69 3" "$status $(calls)"
tried=$(jq -r '.games | keys[0]' "$index")
unroute
reset_calls
GAMESNACK_ARTWORK_LIMIT=1 fetch
[[ $(requests) != */steam/"${tried#steam:}"\?* ]] || fail "the failed game came first again: $(requests)"

# One game and no network, by title: the same.
again
library "$(game manual:a "Alone")"
route 'status=28; code=000'
fetch
eq "timeout of a search" "69 1 error" "$status $(calls) $(outcome manual:a logo)"

library "${games[0]}"
for answer in 'code=500; json ""' 'json "<html>"' 'json "{\"success\":false}"' 'json ""' \
    'code=400; json "{}"' 'status=63' 'code=302; redirect=https://evil.example/; json ""'; do
    again
    route "$answer"
    fetch
    # Three kinds, three failures in a row.
    eq "API '$answer': status" 69 "$status"
    eq "API '$answer': not negative" error "$(outcome steam:1 cover)"
    [[ $(requests) != *evil* ]] || fail "followed a redirect of the API"
    reset_calls
    fetch
    (($(calls) > 0)) || fail "API '$answer': not tried again"
done

# Bad downloads leave nothing behind, and are not tried again at once.
# bad DESCRIPTION ROUTE_FOR_IMAGES
bad() {
    again
    route "[[ \$url == \$cdn/* ]] || return 1
$2"
    fetch
    eq "$1" "0 gamesnack artwork: 0 downloaded, 0 not found, 3 failed, 0 games left" "$status $out"
    eq "$1: no file" 0 "$(stored)"
    eq "$1: outcome" rejected "$(outcome steam:1 cover)"
    no_leftovers "$1"
    reset_calls
    fetch
    eq "$1: not at once" 0 "$(calls)"
}
bad "HTML instead of an image" 'json "<!DOCTYPE html><html><body>$(printf "%200s" x)</body></html>"'
bad "SVG" 'json "<svg xmlns=\"http://www.w3.org/2000/svg\">$(printf "%200s" x)</svg>"'
bad "too small" 'printf "\x89PNG\r\n\x1a\n" >"$out"'
bad "empty" ': >"$out"'
bad "curl finds it too large" 'status=63; png'
bad "too large" 'png; truncate -s 40M "$out"'
bad "not there" 'code=404; png'
bad "forbidden" 'code=403; png'
jq '.games[].art[].at -= 90000' "$index" >"$tmp/index"
cp "$tmp/index" "$index"
unroute
fetch
eq "a day later" "0 3" "$status $(stored)"

again
route '[[ $url == $cdn/logos/* ]] && { jpg; return; }; return 1'
fetch
eq "a JPEG is no logo" "ok rejected" "$(outcome steam:1 cover) $(outcome steam:1 logo)"

# Broken off in the middle.
again
route '[[ $url == $cdn/* ]] && { png; status=18; return; }; return 1'
fetch
eq "partial download" "69 0 error" "$status $(stored) $(outcome steam:1 cover)"
no_leftovers "partial download"

# Redirects: only to the image hosts, and only a few.
again
route '[[ $url == $cdn/* ]] && { code=302; redirect=https://evil.example/a.png; json ""; return; }; return 1'
fetch
eq "redirect elsewhere" "0 0 rejected" "$status $(stored) $(outcome steam:1 cover)"
[[ $(requests) != *evil* ]] || fail "followed a redirect to another host"

again
route '[[ $url == $cdn/* ]] && { code=301; redirect=https://cdn.steamgriddb.com/moved.png; json ""; return; }
       [[ $url == https://cdn.steamgriddb.com/* ]] && { png; return; }; return 1'
fetch
eq "redirect between image hosts" "0 3" "$status $(stored)"
eq "redirect: without the key" 3 "$(requests | grep -c '^plain https://cdn\.steamgriddb\.com/moved\.png$')"

again
route '[[ $url == $cdn/* ]] && { code=302; redirect=$url; json ""; return; }; return 1'
fetch
eq "redirect loop" "0 0 12" "$status $(stored) $(requests | grep -c cdn2)"

# Addresses that are not SteamGridDB's image hosts are never asked.
for url in http://cdn2.steamgriddb.com/a.png https://evil.example/a.png \
    https://cdn2.steamgriddb.com.evil.example/a.png https://cdn2.steamgriddb.com@evil.example/a.png \
    https://user@cdn2.steamgriddb.com/a.png https://cdn2.steamgriddb.com:8443/a.png \
    'https://evil.example\\@cdn2.steamgriddb.com/a.png' https://cdn2.steamgriddb.com/a.svg \
    https://www.steamgriddb.com/api/v2/a.png file:///etc/passwd -oevil; do
    again
    route "[[ \$url == \$api/* ]] || return 1
json '{\"success\":true,\"data\":[{\"url\":\"$url\"}]}'"
    fetch
    eq "url $url" "3 rejected" "$(calls) $(outcome steam:1 cover)"
done

finish

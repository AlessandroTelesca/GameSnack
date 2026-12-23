# Shared by the tests of artwork.sh. Sourced. Everything lives in a temporary
# home, and "curl" is a fake that answers from the test's routes.
# shellcheck shell=bash

root=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
artwork=$root/backend/artwork.sh

for tool in jq flock sha256sum timeout; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
# The space is deliberate.
export HOME="$tmp/a user"
export XDG_CONFIG_HOME=$tmp/config
export XDG_DATA_HOME=$tmp/data
export XDG_CACHE_HOME=$tmp/cache
export TMPDIR=$tmp/tmp
export FAKE=$tmp/fake
export GAMESNACK_ARTWORK_INTERVAL_MS=0
unset GAMESNACK_ARTWORK_LIMIT GAMESNACK_ARTWORK_DEADLINE GAMESNACK_ARTWORK_MAX_WAIT
mkdir -p "$HOME" "$TMPDIR" "$FAKE" "$tmp/bin" "$XDG_CONFIG_HOME/gamesnack" \
    "$XDG_CACHE_HOME/gamesnack"
settings=$XDG_CONFIG_HOME/gamesnack/settings.json
library=$XDG_CACHE_HOME/gamesnack/library.json
store=$XDG_DATA_HOME/gamesnack/artwork/steamgriddb
index=$store/index.json
# Made up. No test talks to SteamGridDB.
key=0123456789abcdeffedcba9876543210
fails=0

cat >"$tmp/bin/curl" <<'FAKECURL'
#!/usr/bin/env bash
# Records the call, then answers: route URL (from $FAKE/routes) or by default.
# A route writes the body to $out and may set code, retry, redirect and status.
printf '%s\n' "$*" >>"$FAKE/argv"
config=$(cat)
printf '%s\n' "$config" >>"$FAKE/stdin"
url="" out=""
while (($#)); do
    case $1 in
        --url) url=$2 ;;
        --output) out=$2 ;;
    esac
    shift
done
auth=plain
[[ $config != *"Authorization: Bearer "* ]] || auth=auth
printf '%s %s\n' "$auth" "$url" >>"$FAKE/requests"

code=200 retry="" redirect="" status=0
api=https://www.steamgriddb.com/api/v2
cdn=https://cdn2.steamgriddb.com

json() { printf '%s' "$1" >"$out"; }
image() { # MAGIC
    printf "$1" >"$out"
    head -c 200 /dev/zero >>"$out"
}
png() { image '\x89PNG\r\n\x1a\n'; }
jpg() { image '\xff\xd8\xff\xe0'; }
webp() { image 'RIFF\x10\0\0\0WEBP'; }

default() {
    local kind name
    case $url in
        "$api"/search/autocomplete/*)
            if [[ -f $FAKE/search.json ]]; then
                cp "$FAKE/search.json" "$out"
            else
                json '{"success":true,"data":[]}'
            fi
            ;;
        "$api"/grids/* | "$api"/heroes/* | "$api"/logos/*)
            kind=${url#"$api/"}
            kind=${kind%%/*}
            name=$(printf '%s' "${url%%\?*}" | sha256sum)
            json "{\"success\":true,\"data\":[{\"id\":1,\"url\":\"$cdn/$kind/${name:0:32}.png\"}]}"
            ;;
        "$cdn"/*) png ;;
        *)
            code=404
            json '{"success":false}'
            ;;
    esac
}

route() { return 1; }
[[ ! -f $FAKE/routes ]] || source "$FAKE/routes"
route "$url" || default
printf '%s\n%s\n%s\n' "$code" "$retry" "$redirect"
exit "$status"
FAKECURL
chmod +x "$tmp/bin/curl"
export PATH=$tmp/bin:$PATH

fail() {
    printf 'FAILED: %s\n' "$1"
    fails=1
}

# eq DESCRIPTION EXPECTED ACTUAL
eq() {
    [[ $2 == "$3" ]] || fail "$1: expected '$2', got '$3'"
}

# has DESCRIPTION TEXT PART
has() {
    [[ $2 == *"$3"* ]] || fail "$1: '$3' is not in '$2'"
}

finish() {
    exit "$fails"
}

# run COMMAND [ARGS...]: sets status, out and err.
run() {
    status=0
    "$@" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
}

fetch() {
    run timeout 60 "$artwork" fetch "$@"
}

# settings_key [ONLINE]
settings_key() {
    printf '{"steamGridDbKey": "%s"%s}\n' "$key" "${1+, \"onlineArtwork\": $1}" >"$settings"
}

# route BODY: the routes of the fake, as the body of a function of the URL.
route() {
    printf 'route() {\n%s\n}\n' "$1" >"$FAKE/routes"
}

unroute() {
    rm -f -- "${FAKE:?}/routes"
}

# search 'ID|NAME[|VERIFIED]'...: what every title search finds.
search() {
    local spec id name verified
    for spec; do
        IFS='|' read -r id name verified <<<"$spec"
        jq -n --argjson id "$id" --arg name "$name" --argjson verified "${verified:-false}" \
            '{id: $id, name: $name, verified: $verified}'
    done | jq -s '{success: true, data: .}' >"$FAKE/search.json"
}

# game ID TITLE [COVER] [HERO] [LOGO] [LASTPLAYED]
game() {
    jq -cn --arg id "$1" --arg title "$2" --arg cover "${3-}" --arg hero "${4-}" \
        --arg logo "${5-}" --argjson played "${6:-0}" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $played,
          playtimeMin: 0, cover: $cover, hero: $hero, logo: $logo, launch: ["true"]}'
}

# library JSON...: writes the library file.
library() {
    printf '%s\n' "$@" | jq -s . >"$library"
}

# Forgets the calls made so far.
reset_calls() {
    rm -f -- "${FAKE:?}/argv" "${FAKE:?}/stdin" "${FAKE:?}/requests"
}

calls() {
    if [[ -f $FAKE/requests ]]; then
        wc -l <"$FAKE/requests"
    else
        echo 0
    fi
}

requests() {
    [[ ! -f $FAKE/requests ]] || cat "$FAKE/requests"
}

# outcome ID KIND
outcome() {
    jq -r --arg id "$1" --arg kind "$2" '.games[$id].art[$kind].outcome // "-"' "$index"
}

# applied ID KIND: the path apply fills in for the library file.
applied() {
    "$artwork" apply <"$library" |
        jq -r --arg id "$1" --arg kind "$2" '.[] | select(.id == $id) | .[$kind]'
}

# Files of the store other than the index.
stored() {
    if [[ -d $store ]]; then
        find "$store" -type f ! -name index.json | wc -l
    else
        echo 0
    fi
}

# No temporary file may be left, in the store or elsewhere.
no_leftovers() {
    local left
    left=$(
        find "$TMPDIR" -mindepth 1
        [[ ! -d $store ]] || find "$store" -name '.*' -type f
    )
    [[ -z $left ]] || fail "left behind${1:+ ($1)}: $left"
}

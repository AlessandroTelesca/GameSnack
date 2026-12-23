#!/usr/bin/env bash
# The Heroic adapter: the stores, DLCs, playtimes, cached artwork, how a game is
# launched, and files that cannot be read.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

native=$HOME/.config/heroic
flatpak=$HOME/.var/app/com.heroicgameslauncher.hgl/config/heroic
config=$native
url=https://images.invalid

# A PATH with what the adapter needs and, unless removed, a "heroic" command.
mkdir -p "$tmp/bin" "$tmp/stub"
for tool in bash jq mkdir mktemp rm sha256sum; do
    ln -s "$(command -v "$tool")" "$tmp/bin/$tool"
done
printf '#!/bin/sh\necho started >>"%s"\n' "$tmp/started" >"$tmp/stub/heroic"
chmod +x "$tmp/stub/heroic"
export PATH=$tmp/stub:$tmp/bin:$PATH

# state PATH JSON...: writes one of Heroic's files. JSON is a jq program.
state() {
    mkdir -p "$(dirname -- "$config/$1")"
    jq -n "$2" "${@:3}" >"$config/$1"
}
epic=legendaryConfig/legendary/installed.json
third=legendaryConfig/legendary/third-party-installed.json
gog=gog_store/installed.json
amazon=nile_config/nile/installed.json
sideload=sideload_apps/library.json
epic_library=store_cache/legendary_library.json
gog_library=store_cache/gog_library.json
amazon_library=store_cache/nile_library.json
times=store/timestamp.json

# cached URL [CONTENT]: the file Heroic would cache the image of URL in.
cached() {
    local sum
    sum=$(printf '%s' "$1" | sha256sum)
    file "$config/images-cache/${sum%% *}" "${2-image}"
    cached_path=$config/images-cache/${sum%% *}
}

# Not there, or nothing installed.
read_games heroic
eq "no Heroic" "[]" "$json"
mkdir -p "$config"
read_games heroic
eq "no state" "[]" "$json"
state $epic '{}'
state $third '[]'
state $gog '{}'
state $amazon '[]'
state $sideload '{}'
state $epic_library '{library: [{app_name: "Owned", title: "Owned", is_installed: false,
    install: {is_dlc: false}, runner: "legendary"}], __timestamp: {}}'
state $gog_library '{}'
state $amazon_library '{}'
state $times '{}'
read_games heroic
eq "owned, not installed" "[]" "$json"
eq "no warnings" "" "$err"

# Epic. What is installed comes from installed.json, not from the cache.
state $epic '{Kettle: {app_name: "Kettle", title: "Copper Kettle", is_dlc: false},
    Addon: {title: "Copper Kettle Hats", is_dlc: true},
    MarkedInCache: {title: "Extra Level", is_dlc: false},
    NotCached: {title: "Lantern Road", is_dlc: false}}'
state $third '[["EaGame", "Windows"], ["Kettle", "Windows"]]'
state $epic_library '{library: [
    {app_name: "Kettle", title: "Copper Kettle", install: {is_dlc: false},
     art_cover: "\($u)/wide", art_square: "\($u)/tall", art_logo: "\($u)/logo"},
    {app_name: "MarkedInCache", title: "Extra Level", install: {is_dlc: true}},
    {app_name: "EaGame", title: "From Elsewhere"},
    {app_name: "Stale", title: "Stale", is_installed: true}]}' --arg u "$url"
state $times '{Kettle: {firstPlayed: "2025-01-01T00:00:00.000Z",
    lastPlayed: "2023-11-14T22:13:20.123Z", totalPlayed: 75}}'
read_games heroic
eq "Epic" "legendary:EaGame legendary:Kettle legendary:NotCached" "$(names)"
eq "the entry" '{"id":"heroic:legendary:Kettle","source":"heroic","title":"Copper Kettle","lastPlayed":1700000000,"playtimeMin":75,"cover":"","hero":"","logo":"","launch":["heroic","heroic://launch?appName=Kettle&runner=legendary"],"aliases":["heroic:Kettle"]}' \
    "$(jq -c '.[] | select(.id == "heroic:legendary:Kettle")' <<<"$json")"
eq "third party" "From Elsewhere" "$(get heroic:legendary:EaGame title)"
eq "never played" "0 0" "$(get heroic:legendary:NotCached lastPlayed) $(get heroic:legendary:NotCached playtimeMin)"

# Cached art: the name is the hash of the requested URL.
cached "$url/tall?h=400&resize=1&w=300"
small=$cached_path
cached "$url/wide?h=800&resize=1&w=600"
wide=$cached_path
cached "$url/logo?h=400&resize=1&w=300"
logo=$cached_path
read_games heroic
eq "cover" "$small" "$(get heroic:legendary:Kettle cover)"
eq "hero" "$wide" "$(get heroic:legendary:Kettle hero)"
eq "logo" "$logo" "$(get heroic:legendary:Kettle logo)"
cached "$url/tall"
eq_path=$cached_path
read_games heroic
eq "the full size wins" "$eq_path" "$(get heroic:legendary:Kettle cover)"
: >"$eq_path"
read_games heroic
eq "an empty file" "$small" "$(get heroic:legendary:Kettle cover)"
rm -rf -- "${config:?}/images-cache"
read_games heroic
eq "nothing cached" "||" "$(get heroic:legendary:Kettle cover)|$(get heroic:legendary:Kettle hero)|$(get heroic:legendary:Kettle logo)"

# One image for both is a cover only.
state $epic_library '{library: [{app_name: "Kettle", title: "One Picture",
    art_cover: $u, art_square: $u}]}' --arg u "$url/one \"\$(x)\" 'y' \\z ü"
cached "$url/one \"\$(x)\" 'y' \\z ü"
read_games heroic
eq "one picture: cover" "$cached_path" "$(get heroic:legendary:Kettle cover)"
eq "one picture: hero" "" "$(get heroic:legendary:Kettle hero)"

# GOG and Amazon.
state $epic '{}'
state $third '[]'
state $gog '{installed: [{appName: "1001", is_dlc: false}, {appName: "1002", is_dlc: true},
    {appName: "gog-redist"}, {appName: "1003"}]}'
state $gog_library '{games: [
    {app_name: "1001", title: "Quiet Harbour", art_square: "\($u)/gog-tall", art_cover: "\($u)/gog-wide"},
    {app_name: "1002", title: "Quiet Harbour Soundtrack"},
    {app_name: "1003", title: "Paper Moon"},
    {app_name: "1004", title: "Not Installed", is_installed: true}]}' --arg u "$url"
id=amzn1.adg.product.0000-aa
state $amazon '[{id: $id, path: "/games/x", version: "1"}]' --arg id "$id"
state $amazon_library '{library: [{app_name: $id, title: "Iron Orchard"}]}' --arg id "$id"
# Heroic nests an app name with dots.
state $times '{"1001": {lastPlayed: "2023-11-14T22:13:20Z", totalPlayed: 5.9},
    amzn1: {adg: {product: {"0000-aa": {lastPlayed: "2023-11-14T22:13:21.000Z", totalPlayed: 3}}}},
    "1003": {lastPlayed: "not a date", totalPlayed: "x"}}'
cached "$url/gog-wide"
read_games heroic
eq "GOG and Amazon" "gog:1001 gog:1003 nile:$id" "$(names)"
eq "GOG times" "1700000000 5" "$(get heroic:gog:1001 lastPlayed) $(get heroic:gog:1001 playtimeMin)"
eq "GOG hero" "$cached_path" "$(get heroic:gog:1001 hero)"
eq "GOG odd times" "0 0" "$(get heroic:gog:1003 lastPlayed) $(get heroic:gog:1003 playtimeMin)"
eq "Amazon times" "1700000001 3" "$(get "heroic:nile:$id" lastPlayed) $(get "heroic:nile:$id" playtimeMin)"
eq "Amazon launch" "heroic://launch?appName=$id&runner=nile" \
    "$(jq -r --arg id "heroic:nile:$id" '.[] | select(.id == $id) | .launch[1]' <<<"$json")"

# Sideloaded apps, with local art.
state $gog '{installed: []}'
state $amazon '[]'
state $times '{}'
picture="$tmp/my pictures/tall one.png"
file "$picture"
file "$tmp/my pictures/100% wide.png"
state $sideload '{games: [
    {app_name: "abc123", title: "Homebrew", is_installed: true, runner: "sideload",
     art_square: $p, art_cover: "file://\($d | gsub("%"; "%25") | gsub(" "; "%20"))/100%25%20wide.png"},
    {app_name: "gone", title: "Removed", is_installed: false},
    {app_name: "missing-art", title: "No Picture", is_installed: true,
     art_square: "/nowhere.png", art_cover: "fallback", art_logo: "relative.png"}]}' \
    --arg p "$picture" --arg d "$tmp/my pictures"
read_games heroic
eq "sideload" "sideload:abc123 sideload:missing-art" "$(names)"
eq "a local path" "$picture" "$(get heroic:sideload:abc123 cover)"
eq "a file URL" "$tmp/my pictures/100% wide.png" "$(get heroic:sideload:abc123 hero)"
eq "no art" "||" "$(get heroic:sideload:missing-art cover)|$(get heroic:sideload:missing-art hero)|$(get heroic:sideload:missing-art logo)"

# Only plain app names reach a URL; one bad entry does not cost the others.
state $sideload '{games: (["good_1.a-b", "-dash", "a b", "a&runner=gog", "a/b", "a?b", "a#b",
    "a%20b", "", "two\nlines", "ü", null, 7] | map({app_name: ., title: "T", is_installed: true})
    + ["not an object"])}'
state $amazon '["not an object", {id: "fine"}, {}]'
state $amazon_library '{library: ["x", {app_name: "fine", title: "Fine"}]}'
read_games heroic
eq "app names" "nile:fine sideload:-dash sideload:good_1.a-b" "$(names)"
has "bad app name" "$err" 'sideload: unusable app name "a&runner=gog", skipped'
has "not an object" "$err" "nile: unusable app name null, skipped"
state $sideload '{}'

# Titles are data.
titles=('Say "Cheese"' "\$(touch $tmp/pwned)" $'Two\nLines' 'Über Straße 東京' '-rf' 'back\slash')
state $epic '[$ARGS.positional | to_entries[] | {key: "t\(.key)", value: {title: .value}}]
    | from_entries' --args -- "${titles[@]}"
state $amazon '[{id: "untitled"}]'
state $amazon_library '{}'
read_games heroic
for i in "${!titles[@]}"; do
    eq "title $i" "${titles[i]}" "$(get "heroic:legendary:t$i" title)"
done
[[ ! -e $tmp/pwned ]] || fail "a title was run"
has "no title" "$err" "nile untitled: no title, skipped"

# How a game is started.
state $amazon '[]'
state $epic '{Kettle: {title: "Copper Kettle"}}'
launch() {
    jq -c '.[0].launch' <<<"$json"
}
read_games heroic
eq "heroic command" '["heroic","heroic://launch?appName=Kettle&runner=legendary"]' "$(launch)"
PATH=$tmp/bin read_games heroic
eq "no heroic command" '["xdg-open","heroic://launch?appName=Kettle&runner=legendary"]' "$(launch)"
mkdir -p "$flatpak"
PATH=$tmp/bin read_games heroic
eq "a native directory left behind" "[]" "$json"
read_games heroic
eq "native before Flatpak" '["heroic","heroic://launch?appName=Kettle&runner=legendary"]' "$(launch)"
rm -rf -- "${native:?}"
config=$flatpak
state $epic '{Kettle: {title: "Copper Kettle"}}'
read_games heroic
eq "Flatpak" '["flatpak","run","com.heroicgameslauncher.hgl","heroic://launch?appName=Kettle&runner=legendary"]' "$(launch)"
GAMESNACK_HEROIC_CONFIG=$flatpak read_games heroic
eq "a Flatpak override" flatpak "$(jq -r '.[0].launch[0]' <<<"$json")"
rm -rf -- "${flatpak:?}"
config="$tmp/xdg config/heroic"
state $epic '{Kettle: {title: "Copper Kettle"}}'
XDG_CONFIG_HOME="$tmp/xdg config" read_games heroic
eq "XDG_CONFIG_HOME" legendary:Kettle "$(names)"
GAMESNACK_HEROIC_CONFIG=$config read_games heroic
eq "GAMESNACK_HEROIC_CONFIG" legendary:Kettle "$(names)"
[[ ! -e $tmp/started ]] || fail "Heroic was started"

# Files that cannot be read.
config=$native
state $epic '{Kettle: {title: "Copper Kettle"}}'
state $gog '{installed: [{appName: "1001"}]}'
state $gog_library '{games: [{app_name: "1001", title: "Quiet Harbour"}]}'
state $amazon '[]'
state $sideload '{}'
state $times '{}'

# broken FILE CONTENT: the adapter must fail, and leave the file alone.
broken() {
    local saved before
    saved=$(cat -- "$config/$1" 2>/dev/null || echo '{}')
    printf '%s' "$2" >"$config/$1"
    before=$(snapshot "$config")
    adapter heroic
    [[ $status != 0 && -z $out ]] || fail "broken $1 '$2': $status '$out'"
    eq "broken $1: unchanged" "$before" "$(snapshot "$config")"
    printf '%s' "$saved" >"$config/$1"
}
for path in $epic $third $gog $amazon $sideload; do
    mkdir -p "$(dirname -- "$config/$path")"
    [[ -e $config/$path ]] || state "$path" "$([[ $path == "$third" ]] && echo '[]' || echo '{}')"
    [[ $path != "$amazon" ]] || state "$path" '[]'
    broken "$path" '{"cut off'
    broken "$path" ''
    broken "$path" '"a string"'
done
broken $gog '{"installed": {}}'
broken $sideload '{"games": 1}'
# Without its library cache a GOG game has no name.
broken $gog_library '{"cut off'
has "why" "$err" "no title for gog 1001: its library cache is not valid"

# The other caches are not needed for that.
printf '{"cut off' >"$config/$epic_library"
printf 'junk' >"$config/$times"
read_games heroic
eq "bad cache and times" "gog:1001 legendary:Kettle" "$(names)"
has "bad cache" "$err" "the legendary library cache is not valid"
has "bad times" "$err" "timestamp.json is not valid"

if ((EUID != 0)); then
    state $times '{}'
    chmod 000 "$config/$epic"
    adapter heroic
    [[ $status != 0 && -z $out ]] || fail "unreadable file: $status '$out'"
    chmod 644 "$config/$epic"
    chmod 000 "$config/gog_store"
    adapter heroic
    [[ $status != 0 && -z $out ]] || fail "unreadable directory: $status '$out'"
    chmod 755 "$config/gog_store"
fi

finish

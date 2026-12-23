#!/usr/bin/env bash
# Non-Steam games: the shortcuts the user added to Steam, as a JSON array in the
# format described in scan.sh. Reads Steam's files only. The binary
# shortcuts.vdf is parsed by native/shortcuts2json.c, which must have been built.
# A game is always started through Steam, never with its own command line.
#
# GAMESNACK_STEAM_ROOT: the Steam directory to read, instead of looking for it.
# GAMESNACK_SHORTCUTS2JSON: the built program, instead of build/shortcuts2json.
set -euo pipefail
shopt -s nullglob

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")

warn() {
    printf 'gamesnack scan: shortcuts: %s\n' "$1" >&2
}

vdf() {
    LC_ALL=C awk -f "$here/../lib/vdf2json.awk" -- "$@"
}

# shellcheck source=../lib/steam.sh
source "$here/../lib/steam.sh"

root=$(steam_root) || {
    echo '[]'
    exit 0
}

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT

users=()
if [[ -f $root/config/loginusers.vdf ]]; then
    # shellcheck disable=SC2016  # jq variables
    vdf "$root/config/loginusers.vdf" | jq -r "$steam_users_jq"'
        if .error then "warn \(.file): \(.error)" else "user \(users_by_last_use)" end' >"$tmp/users"
    while read -r tag value; do
        case $tag in
            user) users+=("$value") ;;
            warn) warn "$value" ;;
        esac
    done <"$tmp/users"
fi

account=$(steam_account "$root" "${users[@]}")

if [[ -z $account || ! -e $account/config/shortcuts.vdf ]]; then
    echo '[]'
    exit 0
fi

program=${GAMESNACK_SHORTCUTS2JSON:-$here/../../build/shortcuts2json}
if [[ ! -f $program || ! -x $program ]]; then
    warn "cannot read the shortcuts, not built (meson setup build native && meson compile -C build): $program"
    exit 1
fi
"$program" "$account/config/shortcuts.vdf" >"$tmp/shortcuts"
vdf "$account/config/localconfig.vdf" >"$tmp/settings"

# Custom art, the only art a shortcut has: "mtime<TAB>path".
grid=$account/config/grid
: >"$tmp/art"
if [[ -d $grid ]]; then
    find -L "$grid" -mindepth 1 -maxdepth 2 -type f -size +0 \
        \( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.webp' \) \
        -printf '%T@\t%p\0' >"$tmp/art" || warn "some artwork could not be listed"
fi

# shellcheck disable=SC2016  # jq variables
filter='
def number: if type == "string" and test("\\A[0-9]{1,18}\\z") then tonumber else 0 end;

# A shortcut which only starts a game of Lutris or Heroic says which one, as
# scan.sh reads it: a launch URL that is a word of its own in the program or the
# launch options. Both are free text, so nothing else in them is looked at.
def heroic:
  (capture("\\Aheroic://launch/?\\?(?<query>.*)\\z").query
   | split("&") | map(split("=") | {key: (.[0] // ""), value: (.[1] // "")}) | from_entries
   | select((.appName // "") != "")
   | if (.runner // "") != "" then "heroic:\(.runner):\(.appName)" else "heroic:\(.appName)" end),
  (capture("\\Aheroic://launch/(?<first>[^/?]+)(/(?<second>[^/?]+))?/?\\z")
   | if .second then "heroic:\(.first):\(.second)" else "heroic:\(.first)" end);
def starts:
  [(.exe, .launchOptions) | strings | scan("[^\\s\"\u0027]+")
   | (capture("\\Alutris:(//)?rungameid/(?<id>[0-9]{1,18})\\z") | "lutris:\(.id)"),
     (capture("\\Alutris:(//)?rungame/(?<slug>[^/]+)\\z") | "lutris:slug/\(.slug)"),
     heroic]
  | unique | if length == 1 then .[0] else null end;

($settings[0]) as $config
| ((try ($config.data.userlocalconfigstore.software.valve.steam.apps | objects) catch null) // {}) as $apps
| ($art | split("\u0000") | map(select(. != "")
    | index("\t") as $tab
    | (.[:$tab] | tonumber) as $time
    | .[$tab + 1:] as $path
    | ($path | split("/")[-1])
    | capture("\\A(?<id>[0-9]+)(?<kind>p|_hero|_logo)\\.(png|jpg|jpeg|webp)\\z")
    | {key: "\(.id)/\({p: "cover", _hero: "hero", _logo: "logo"}[.kind])",
       rank: [-$time, $path], path: $path})
  | group_by(.key) | map({key: .[0].key, value: min_by(.rank).path}) | from_entries) as $best
| [.[] | select(.hidden | not)
   | if .name == "" then {bad: "a shortcut without a name, skipped"}
     elif .exe == "" or .exe == "\"\"" then {bad: "\(.name | tojson): no program, skipped"}
     elif .appid == null then {bad: "\(.name | tojson): no appid, skipped (Steam gives it one)"}
     else . end] as $checked
| ([$checked[] | select(.bad == null)] | group_by(.appid)) as $groups
| {warnings:
     (($config.error | if . then ["\($config.file): \(.), no playtimes"] else [] end)
      + [$checked[] | .bad // empty]
      + [$groups[] | select(length > 1) | "\(.[0].name | tojson): \(length) shortcuts with one id, one kept"]),
   games:
     [$groups[] | max_by(.lastPlayTime)
      | .appid as $id
      # localconfig.vdf names a shortcut by its appid as a signed number.
      | (if $id > 2147483647 then $id - 4294967296 else $id end) as $signed
      | ((try ($apps["\($signed)"] | objects) catch null) // {}) as $mine
      | {id: "shortcuts:\($id)", source: "shortcuts", title: .name,
         lastPlayed: (if .lastPlayTime > 0 then .lastPlayTime else $mine.lastplayed | number end),
         playtimeMin: ($mine.playtime | number),
         cover: ($best["\($id)/cover"] // ""),
         hero: ($best["\($id)/hero"] // ""),
         logo: ($best["\($id)/logo"] // ""),
         launch: ["steam", "steam://rungameid/\(.gameid)"]}
      + (starts as $starts | if $starts then {starts: $starts} else {} end)]}
'

jq --rawfile art "$tmp/art" --slurpfile settings "$tmp/settings" "$filter" \
    "$tmp/shortcuts" >"$tmp/result"
jq -r '.warnings[]' "$tmp/result" >"$tmp/warnings"
while IFS= read -r line; do
    warn "$line"
done <"$tmp/warnings"
jq '.games' "$tmp/result"

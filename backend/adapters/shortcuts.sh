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

# The installation and the account are chosen by the rules of steam.sh, so that
# both adapters read the same ones. A change there belongs here too.
find_root() {
    local data candidates candidate flatpak=$HOME/.var/app/com.valvesoftware.Steam
    data=${XDG_DATA_HOME-}
    [[ $data == /* ]] || data=$HOME/.local/share
    if [[ -n ${GAMESNACK_STEAM_ROOT-} ]]; then
        candidates=("$GAMESNACK_STEAM_ROOT")
    else
        candidates=("$HOME/.steam/steam" "$data/Steam" "$HOME/.local/share/Steam"
            "$flatpak/.local/share/Steam" "$flatpak/data/Steam")
    fi
    for candidate in "${candidates[@]}"; do
        if [[ -d $candidate/steamapps ]]; then
            (cd -P -- "$candidate" && pwd -P)
            return
        fi
    done
    return 1
}

root=$(find_root) || {
    echo '[]'
    exit 0
}

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT

users=()
if [[ -f $root/config/loginusers.vdf ]]; then
    # shellcheck disable=SC2016  # jq variables
    vdf "$root/config/loginusers.vdf" | jq -r '
        def number: tostring | if test("\\A[0-9]{1,12}\\z") then tonumber else 0 end;
        if .error then "warn \(.file): \(.error)"
        else
          [.data.users | objects | to_entries[]
           | select((.key | test("\\A[0-9]{17}\\z")) and (.value | type) == "object")]
          | sort_by([.value.mostrecent == "1", (.value.timestamp // "0" | number)])
          | reverse[] | "user \(.key)"
        end' >"$tmp/users"
    while read -r tag value; do
        case $tag in
            user) users+=("$value") ;;
            warn) warn "$value" ;;
        esac
    done <"$tmp/users"
fi

account=""
for user in "${users[@]}"; do
    # The directory is named after the low 32 bits of the SteamID64.
    dir=$root/userdata/$((10#$user & 0xFFFFFFFF))
    if [[ -r $dir/config/localconfig.vdf ]]; then
        account=$dir
        break
    fi
done
if [[ -z $account ]]; then
    for file in "$root"/userdata/[1-9]*/config/localconfig.vdf; do
        if [[ -z $account || $file -nt $account/config/localconfig.vdf ]]; then
            account=${file%/config/localconfig.vdf}
        fi
    done
fi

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
         launch: ["steam", "steam://rungameid/\(.gameid)"]}]}
'

jq --rawfile art "$tmp/art" --slurpfile settings "$tmp/settings" "$filter" \
    "$tmp/shortcuts" >"$tmp/result"
jq -r '.warnings[]' "$tmp/result" >"$tmp/warnings"
while IFS= read -r line; do
    warn "$line"
done <"$tmp/warnings"
jq '.games' "$tmp/result"

#!/usr/bin/env bash
# Steam adapter: prints the installed games as a JSON array, in the format
# described in scan.sh. Reads Steam's files only. Fails (non-zero) if the result
# would be incomplete; a game that cannot be read is skipped with a warning.
#
# GAMESNACK_STEAM_ROOT: the Steam directory to read, instead of looking for it.
set -euo pipefail
shopt -s nullglob

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")

warn() {
    printf 'gamesnack scan: steam: %s\n' "$1" >&2
}

vdf() {
    LC_ALL=C awk -f "$here/../lib/vdf2json.awk" -- "$@"
}

# The real path of a directory.
real() {
    (cd -P -- "$1" 2>/dev/null && pwd -P)
}

# Only one installation is read, the first one found. ~/.steam/steam is Steam's
# own link to the one in use. The Flatpak one comes last, as the "steam" command
# of the launch line starts the native one.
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
            real "$candidate"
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

# Library folders, and the accounts in order of last use.
folders=$root/steamapps/libraryfolders.vdf
meta=()
for file in "$folders" "$root/config/loginusers.vdf"; do
    [[ ! -f $file ]] || meta+=("$file")
done

# NUL-separated pairs: a tag and a value.
# shellcheck disable=SC2016  # jq variables
meta_filter='
def number: tostring | if test("\\A[0-9]{1,12}\\z") then tonumber else 0 end;
def record($tag): "\($tag)\u0000\(.)\u0000";
inputs
| .file as $file
| if $file == $folders then
    if (.data.libraryfolders | type) != "object" then "\(.error // "no libraryfolders")" | record("bad")
    else
      .data.libraryfolders | to_entries[] | select(.key | test("\\A[0-9]+\\z"))
      | .value | if type == "object" then .path else . end
      | strings | select(startswith("/")) | record("library")
    end
  elif .error then "\($file): \(.error)" | record("warn")
  else
    [.data.users | objects | to_entries[]
     | select((.key | test("\\A[0-9]{17}\\z")) and (.value | type) == "object")]
    | sort_by([.value.mostrecent == "1", (.value.timestamp // "0" | number)])
    | reverse[] | .key | record("user")
  end
'

libraries=("$root")
users=()
if ((${#meta[@]})); then
    vdf "${meta[@]}" | jq -nj --arg folders "$folders" "$meta_filter" >"$tmp/meta"
    while IFS= read -r -d '' tag && IFS= read -r -d '' value; do
        case $tag in
            library) libraries+=("$value") ;;
            user) users+=("$value") ;;
            warn) warn "$value" ;;
            bad)
                warn "$folders: $value"
                exit 1
                ;;
        esac
    done <"$tmp/meta"
fi

manifests=()
declare -A seen=()
for library in "${libraries[@]}"; do
    if ! dir=$(real "$library/steamapps") || [[ ! -r $dir ]]; then
        warn "library not available, skipped: $library"
        continue
    fi
    [[ -z ${seen[$dir]-} ]] || continue
    seen[$dir]=1
    for file in "$dir"/appmanifest_*.acf; do
        [[ ! -f $file ]] || manifests+=("$file")
    done
done

# Playtime and custom art are those of the account used last. Without a usable
# loginusers.vdf: the one whose settings changed last.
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
config=""
[[ -z $account ]] || config=$account/config/localconfig.vdf

# NUL-separated pairs: warnings, the appids, then the games as JSON.
# shellcheck disable=SC2016  # jq variables
games_filter='
def digits: type == "string" and test("\\A[0-9]{1,18}\\z");
def number: if digits then tonumber else 0 end;
def record($tag): "\($tag)\u0000\(.)\u0000";

# Proton, the Linux runtimes and the redistributables. The names are matched as
# a whole or from the start, so that "Proton Pulse" stays a game.
def tool($id; $name):
  ["228980", "858280", "930400", "961940", "996510", "1054830", "1070560",
   "1113280", "1161040", "1245040", "1391110", "1420170", "1493710", "1580130",
   "1628350", "1826330", "1887720", "2180100", "2348590", "2805730", "3658110",
   "4183110"] as $known
  | any($known[]; . == $id)
    or ($name | test("\\AProton( -)? ([0-9]+\\.[0-9]+( \\(?Beta\\)?)?|Experimental|Hotfix|Next|(BattlEye|EasyAntiCheat) Runtime)\\z"; "i"))
    or ($name | test("\\A(Steam Linux Runtime( |\\z)|Steamworks Common Redistributables)"; "i"));

[inputs] as $docs
| (first($docs[] | select(.file == $config)) // {}) as $settings
| ((try ($settings.data.userlocalconfigstore.software.valve.steam.apps | objects) catch null) // {}) as $apps
| (if $settings.error then "\($config): \($settings.error), no playtimes" | record("warn") else empty end),
  ([$docs[] | select(.file != $config)
    | . as $doc
    | ((.data.appstate | objects) // {})
    | if (.appid | digits) and (.stateflags | digits) and (.name | type == "string" and . != "") then .
      else {bad: "\($doc.file): \($doc.error // "no appid, name or StateFlags"), skipped"}
      end]
   | (.[] | .bad // empty | record("warn")),
     ([.[] | select(.bad == null)
       # StateFlags is a bit set, 4 meaning installed.
       | select((.stateflags | tonumber / 4 | floor % 2) == 1)
       | select(tool(.appid; .name) | not)]
      | group_by(.appid)
      | map(max_by([(.lastupdated | number), (.lastplayed | number)])
            | .appid as $id
            | ((try ($apps[$id] | objects) catch null) // {}) as $mine
            | (.lastplayed | number) as $played
            # A manifest can say 0 for a game that has been played (seen after a
            # library moved to another path). localconfig.vdf still knows then.
            | {appid: $id, title: .name,
               lastPlayed: (if $played > 0 then $played else $mine.lastplayed | number end),
               playtimeMin: ($mine.playtime | number)})
      | (.[] | .appid | record("app")),
        (tojson | record("games"))))
'

sources=("${manifests[@]}")
[[ -z $config ]] || sources+=("$config")
vdf "${sources[@]}" | jq -nj --arg config "$config" "$games_filter" >"$tmp/games"

cache=$root/appcache/librarycache
grid=""
[[ -z $account ]] || grid=$account/config/grid
art_dirs=()
[[ -z $grid || ! -d $grid ]] || art_dirs+=("$grid")
games='[]'
while IFS= read -r -d '' tag && IFS= read -r -d '' value; do
    case $tag in
        warn) warn "$value" ;;
        app) [[ ! -d $cache/$value ]] || art_dirs+=("$cache/$value") ;;
        games) games=$value ;;
    esac
done <"$tmp/games"

# One listing for all games: "mtime<TAB>path". Some art sits in subdirectories
# named after a hash.
: >"$tmp/art"
if ((${#art_dirs[@]})); then
    find -L "${art_dirs[@]}" -mindepth 1 -maxdepth 2 -type f -size +0 \
        \( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.webp' \) \
        -printf '%T@\t%p\0' >"$tmp/art" || warn "some artwork could not be listed"
fi

# Custom art from the grid wins over Steam's cache, then the preferred name,
# then the newest file. The blurred hero and the landscape header are not used.
# shellcheck disable=SC2016  # jq variables
art_filter='
{"library_600x900.jpg": ["cover", 0], "library_capsule.jpg": ["cover", 1],
 "library_hero.jpg": ["hero", 0], "logo.png": ["logo", 0]} as $cached
| ($art | split("\u0000") | map(select(. != "")
    | index("\t") as $tab
    | (.[:$tab] | tonumber) as $time
    | .[$tab + 1:] as $path
    | ($path | split("/")[-1]) as $name
    | if $grid != "" and ($path | startswith($grid + "/")) then
        ($name | capture("\\A(?<id>[0-9]+)(?<kind>p|_hero|_logo)\\.(png|jpg|jpeg|webp)\\z"))
        | {key: "\(.id)/\({p: "cover", _hero: "hero", _logo: "logo"}[.kind])",
           rank: [0, 0, -$time, $path], path: $path}
      elif $path | startswith($cache + "/") then
        ($path | ltrimstr($cache + "/") | split("/")[0]) as $id
        | $cached[$name] // empty
        | {key: "\($id)/\(.[0])", rank: [1, .[1], -$time, $path], path: $path}
      else empty end)
  | group_by(.key) | map({key: .[0].key, value: min_by(.rank).path}) | from_entries) as $best
| map(.appid as $id
    | {id: "steam:\($id)", source: "steam", title, lastPlayed, playtimeMin,
       cover: ($best["\($id)/cover"] // ""),
       hero: ($best["\($id)/hero"] // ""),
       logo: ($best["\($id)/logo"] // ""),
       launch: ["steam", "steam://rungameid/\($id)"]})
'

jq --rawfile art "$tmp/art" --arg cache "$cache" --arg grid "$grid" "$art_filter" <<<"$games"

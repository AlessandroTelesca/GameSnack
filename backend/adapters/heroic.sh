#!/usr/bin/env bash
# Heroic adapter: prints the installed games (Epic, GOG, Amazon and sideloaded)
# as a JSON array, in the format described in scan.sh. Reads Heroic's files
# only. Fails (non-zero) if the result would be incomplete; a game that cannot
# be read is skipped with a warning.
#
# GAMESNACK_HEROIC_CONFIG: Heroic's configuration directory, instead of looking
# for it.
set -euo pipefail
shopt -s nullglob

warn() {
    printf 'gamesnack scan: heroic: %s\n' "$1" >&2
}

die() {
    warn "$1"
    exit 1
}

flatpak_id=com.heroicgameslauncher.hgl
flatpak=$HOME/.var/app/$flatpak_id/config/heroic
config=${XDG_CONFIG_HOME-}
[[ $config == /* ]] || config=$HOME/.config
native=$config/heroic

# Only one installation is read. A native directory that is left behind does not
# win over a Flatpak one.
if [[ -n ${GAMESNACK_HEROIC_CONFIG-} ]]; then
    config=$GAMESNACK_HEROIC_CONFIG
    [[ $config == /* ]] || config=$PWD/$config
elif [[ -d $native ]] && { command -v heroic >/dev/null || [[ ! -d $flatpak ]]; }; then
    config=$native
elif [[ -d $flatpak ]]; then
    config=$flatpak
else
    config=""
fi
if [[ -z $config || ! -d $config ]]; then
    echo '[]'
    exit 0
fi
[[ -r $config && -x $config ]] || die "cannot read $config"

# How a heroic:// URL reaches this installation.
if [[ $config == */.var/app/"$flatpak_id"/* ]]; then
    launcher=(flatpak run "$flatpak_id")
elif command -v heroic >/dev/null; then
    launcher=(heroic)
else
    launcher=(xdg-open)
fi

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
printf null >"$tmp/missing"

# The state files, as --rawfile arguments of jq.
files=()
add() {
    local file=$config/$2 dir=$config/${2%/*}
    [[ ! -d $dir || -x $dir ]] || die "cannot read $dir"
    if [[ ! -e $file ]]; then
        file=$tmp/missing
    elif [[ ! -f $file || ! -r $file ]]; then
        die "cannot read $file"
    fi
    files+=(--rawfile "$1" "$file")
}
add legendary legendaryConfig/legendary/installed.json
add third legendaryConfig/legendary/third-party-installed.json
add gog gog_store/installed.json
add nile nile_config/nile/installed.json
add sideload sideload_apps/library.json
add epic_library store_cache/legendary_library.json
add gog_library store_cache/gog_library.json
add nile_library store_cache/nile_library.json
add times store/timestamp.json

# NUL-separated pairs: warnings, the art references, then the games as JSON. The
# installed.json files say what is installed; the library caches only add names
# and art, and their is_installed can be out of date.
# shellcheck disable=SC2016  # jq variables
games_filter='
def record($tag): "\($tag)\u0000\(.)\u0000";
def parse($raw; $kind):
  (try ($raw | fromjson | {value: .}) catch {value: false})
  | if .value == null or (.value | type) == $kind then . else {bad: true} end;
def object: if type == "object" then . else {} end;
def string: if type == "string" and (contains("\u0000") | not) then . else "" end;
# The games of a library cache by app name, or null if it cannot be read.
def cache($raw; $key):
  parse($raw; "object")
  | if .bad then null
    else (.value // {})[$key] // []
      | if type == "array" then
          map(select(type == "object" and (.app_name | type) == "string")
              | {key: .app_name, value: .}) | from_entries
        else null end
    end;

{legendary: parse($legendary; "object"), "third-party": parse($third; "array"),
 gog: parse($gog; "object"), nile: parse($nile; "array"),
 sideload: parse($sideload; "object")} as $state
| {legendary: cache($epic_library; "library"), gog: cache($gog_library; "games"),
   nile: cache($nile_library; "library"), sideload: {}} as $libraries
| parse($times; "object") as $times
| [$state | to_entries[] | select(.value.bad) | .key] as $bad
| ($state.gog.value.installed // []) as $gog_installed
| ($state.sideload.value.games // []) as $sideloaded
| if $bad != [] or ($gog_installed | type) != "array" or ($sideloaded | type) != "array" then
    "not valid: \(if $bad != [] then $bad | join(", ") else "gog or sideload" end)" | record("bad")
  else
    (if $times.bad then "timestamp.json is not valid, no playtimes" | record("warn") else empty end),
    ($libraries | to_entries[] | select(.value == null)
     | "the \(.key) library cache is not valid" | record("warn")),
    ([(($state.legendary.value // {}) | to_entries[]
        | {runner: "legendary", app: .key, info: (.value | object)}),
      (($state["third-party"].value // [])[]
        | {runner: "legendary", app: (if type == "array" then .[0] else null end), info: {}}),
      ($gog_installed[]
        | {runner: "gog", app: (object | .appName), info: object}),
      (($state.nile.value // [])[]
        | {runner: "nile", app: (object | .id), info: object}),
      ($sideloaded[] | object | select(.is_installed == true)
        | {runner: "sideload", app: .app_name, info: {}, entry: .})]
     | map(
         if (.app | type == "string" and test("\\A[A-Za-z0-9._-]{1,200}\\z")) then .
         else {bad: "\(.runner): unusable app name \(.app | tojson), skipped"}
         end)
     | (map(select(.bad))[] | .bad | record("warn")),
       ([map(select(.bad == null)) | group_by([.runner, .app])[] | .[0]
         | .runner as $runner | .app as $app
         | ((.entry // $libraries[$runner][$app]) | object) as $game
         | select((.info.is_dlc == true or ($game.install | object | .is_dlc) == true
                   or $app == "gog-redist") | not)
         | (first(($game.title, .info.title) | string | select(. != "")) // "") as $title
         | . + {game: $game, title: $title}]
        | (.[] | select(.title == "")
           | if $libraries[.runner] == null then
               "no title for \(.runner) \(.app): its library cache is not valid" | record("bad")
             else "\(.runner) \(.app): no title, skipped" | record("warn")
             end),
          ([.[] | select(.title != "")
            | .app as $app
            | .game as $game
            | ($times.value | object) as $all
            # Heroic reads dots in an app name as nesting (Amazon ids have them).
            | ($all[$app] // (try ($all | getpath($app / ".")) catch null) | object) as $time
            | ($game.art_square | string) as $square
            | ($game.art_cover | string) as $wide
            | {id: "heroic:\(.runner):\($app)", source: "heroic", title,
               lastPlayed: (try ($time.lastPlayed | sub("\\.[0-9]+Z\\z"; "Z") | fromdateiso8601)
                            catch 0 | if . > 0 then floor else 0 end),
               playtimeMin: ($time.totalPlayed
                             | if type == "number" and . > 0 and . < 1e9 then floor else 0 end),
               cover: $square,
               # One image for both is a cover, not a background.
               hero: (if $wide == $square then "" else $wide end),
               logo: ($game.art_logo | string),
               launch: ($ARGS.positional
                        + ["heroic://launch?appName=\($app | @uri)&runner=\(.runner)"]),
               # A launch URL need not name the runner.
               aliases: ["heroic:\($app)"]}]
           | (map(.cover, .hero, .logo) | unique[] | select(. != "") | record("art")),
             (tojson | record("games")))))
  end
'

jq -nj "${files[@]}" "$games_filter" --args "${launcher[@]}" >"$tmp/result"

games='[]'
refs=()
while IFS= read -r -d '' tag && IFS= read -r -d '' value; do
    case $tag in
        warn) warn "$value" ;;
        bad) die "$value" ;;
        art) refs+=("$value") ;;
        games) games=$value ;;
    esac
done <"$tmp/result"

# NUL-separated pairs: an art reference of the library and the local file.
: >"$tmp/art"
found() {
    [[ -f $2 && -s $2 ]] || return 1
    printf '%s\0%s\0' "$1" "$2" >>"$tmp/art"
}

urls=()
for ref in "${refs[@]}"; do
    case $ref in
        http://* | https://*) urls+=("$ref") ;;
        file:///*)
            path=${ref#file://}
            path=${path//\\/\\\\}
            printf -v path '%b' "${path//\%/\\x}" 2>/dev/null
            found "$ref" "$path" || true
            ;;
        /*) found "$ref" "$ref" || true ;;
    esac
done

# Heroic caches an image as images-cache/<SHA-256 of the URL it requested>. For
# Epic games that URL has a size appended; the largest one there is wins.
images=$config/images-cache
sizes=('' '?h=800&resize=1&w=600' '?h=400&resize=1&w=300')
cached=("$images"/*)
if ((${#urls[@]} && ${#cached[@]})); then
    mkdir "$tmp/urls"
    for i in "${!urls[@]}"; do
        for k in "${!sizes[@]}"; do
            printf '%s%s' "${urls[i]}" "${sizes[k]}" >"$tmp/urls/$i.$k"
        done
    done
    # One process for all of them.
    (cd -- "$tmp/urls" && sha256sum -- *) >"$tmp/sums"
    declare -A digest=()
    while read -r sum name; do
        digest[$name]=$sum
    done <"$tmp/sums"
    for i in "${!urls[@]}"; do
        for k in "${!sizes[@]}"; do
            ! found "${urls[i]}" "$images/${digest[$i.$k]}" || break
        done
    done
fi

# shellcheck disable=SC2016  # jq variables
art_filter='
($art | split("\u0000")) as $pairs
| (reduce range(0; ($pairs | length) - 1; 2) as $i ({}; .[$pairs[$i]] = $pairs[$i + 1])) as $path
| map(.cover = ($path[.cover] // "") | .hero = ($path[.hero] // "") | .logo = ($path[.logo] // ""))
'

jq --rawfile art "$tmp/art" "$art_filter" <<<"$games"

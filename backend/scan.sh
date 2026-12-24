#!/usr/bin/env bash
# Scans the launchers and writes the library for the UI to
# ${XDG_CACHE_HOME:-~/.cache}/gamesnack/library.json (safe to delete).
#
# usage: scan.sh [--stdout]
#   --stdout  print the library instead of writing it
#
# Prints one line, "gamesnack scan: N games, changed|unchanged", on stdout (on
# stderr with --stdout). Warnings go to stderr.
# Exit status: 0 a library was produced, 1 none could be produced, 64 usage,
# 75 another scan is still running.
#
# Every adapters/NAME.sh is one launcher. It is run with bash, gets no arguments
# and prints a JSON array of objects with exactly these keys:
#   id           "NAME:...", unique
#   source       "NAME"
#   title        string
#   lastPlayed   unix time in seconds, 0 if never
#   playtimeMin  minutes, 0 if unknown
#   cover, hero, logo  absolute path of an existing local file, or ""
#   launch       the command that starts the game, as an argument array
# and optionally, to join entries which are one game, both left out of the
# library:
#   aliases      other names of this game, as an array of strings
#   starts       the id, or an alias, of the game of another source which this
#                entry merely starts. If exactly one such game is listed, this
#                entry is dropped; that one takes over its art where it has none,
#                and the larger lastPlayed and playtimeMin.
# It exits non-zero if it cannot tell what is installed: its entries of the
# previous library are then kept. "[]" means that nothing is installed.
#
# After merging the adapters' entries: the art set by hand (games.json, see
# manual.sh) replaces theirs, entries which are one game are joined, and what is
# still missing comes from the store of artwork.sh. No network is used.
#
# An adapter switched off in settings.json, {"sources": {"NAME": false}}, is not
# run and its entries are left out, also those of the previous library. Should
# the file not be readable as such, every adapter runs.
#
# Environment: GAMESNACK_ADAPTERS_DIR, GAMESNACK_ADAPTER_TIMEOUT (seconds, 30),
# GAMESNACK_LOCK_WAIT (seconds, 10), and what the adapters and manual.sh read.
set -euo pipefail
shopt -s nullglob

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
# shellcheck source=lib/games.sh
source "$here/lib/games.sh"

warn() {
    printf 'gamesnack scan: %s\n' "$1" >&2
}

to_stdout=0
case $#:${1-} in
    0:) ;;
    1:--stdout) to_stdout=1 ;;
    1:-h | 1:--help)
        echo "usage: scan.sh [--stdout]"
        exit 0
        ;;
    *)
        echo "usage: scan.sh [--stdout]" >&2
        exit 64
        ;;
esac

cache=${XDG_CACHE_HOME-}
[[ $cache == /* ]] || cache=$HOME/.cache
dir=$cache/gamesnack
library=$dir/library.json
adapters=${GAMESNACK_ADAPTERS_DIR:-$here/adapters}

work=""
pending=""
pids=()
cleanup() {
    [[ -z $pending ]] || rm -f -- "${pending:?}"
    [[ -z $work ]] || rm -rf -- "${work:?}"
}
stop() {
    kill "${pids[@]}" 2>/dev/null || true
    wait || true
    exit "$1"
}
trap cleanup EXIT
trap 'stop 130' INT
trap 'stop 143' TERM
trap 'stop 129' HUP

if ((!to_stdout)); then
    mkdir -p -- "$dir"
    # The lock is on the directory, so there is no lock file.
    exec 9<"$dir"
    flock -w "${GAMESNACK_LOCK_WAIT:-10}" 9 || {
        warn "another scan is still running"
        exit 75
    }
    # Left by a scan that was killed.
    rm -f -- "${dir:?}"/.library.??????
fi
work=$(mktemp -d)

# shellcheck disable=SC2016  # jq variables
contract='
def count: type == "number" and . >= 0 and . == floor;
def art: type == "string" and (. == "" or startswith("/"));
def entry($source):
  type == "object"
  and keys - ["aliases", "starts"] == ["cover", "hero", "id", "lastPlayed", "launch", "logo", "playtimeMin", "source", "title"]
  and (.aliases | . == null or (type == "array" and all(.[]; type == "string")))
  and (.starts | . == null or type == "string")
  and .source == $source
  and (.id | type == "string" and startswith($source + ":") and length > ($source | length) + 1)
  and (.title | type) == "string"
  and (.lastPlayed | count) and (.playtimeMin | count)
  and (.cover | art) and (.hero | art) and (.logo | art)
  and (.launch | type == "array" and length > 0 and all(.[]; type == "string") and .[0] != "");
'

# The adapters switched off. Read under the lock, so that a scan which waited
# knows of the latest change.
declare -A off=()
config=${XDG_CONFIG_HOME-}
[[ $config == /* ]] || config=${HOME-}/.config
settings=$config/gamesnack/settings.json
if [[ -e $settings ]]; then
    # jq's messages could quote the file, and with it the key for SteamGridDB.
    # shellcheck disable=SC2016  # jq variables
    if [[ -f $settings && -r $settings ]] && list=$(jq -rn '
        [inputs]
        | if length != 1 or (.[0] | type) != "object" then halt_error(1) else .[0] end
        | if has("sources") | not then empty
          else .sources
            | if type == "object" and all(to_entries[];
                  (.key | test("\\A[a-z0-9][a-z0-9_-]*\\z")) and (.value | type == "boolean"))
              then to_entries[] | select(.value == false) | .key
              else "?" end
          end' "$settings" 2>/dev/null); then
        if [[ $list == "?" ]]; then
            warn "settings.json has an invalid \"sources\", every launcher is scanned"
        else
            while IFS= read -r name; do
                [[ -z $name ]] || off[$name]=1
            done <<<"$list"
        fi
    else
        warn "settings.json cannot be read, every launcher is scanned"
    fi
fi

names=()
for adapter in "$adapters"/*.sh; do
    name=${adapter##*/}
    name=${name%.sh}
    [[ -z ${off[$name]-} ]] || continue
    names+=("$name")
    timeout -k 2 "${GAMESNACK_ADAPTER_TIMEOUT:-30}" bash "$adapter" \
        >"$work/$name.out" </dev/null 9<&- &
    pids+=($!)
done

failed=0
for i in "${!names[@]}"; do
    name=${names[i]}
    status=0
    wait "${pids[i]}" || status=$?
    if ((status == 0)) &&
        jq -ne --arg source "$name" "$contract"'
            [inputs] | length == 1 and (.[0] | type == "array" and all(.[]; entry($source))
            and (map(.id) | length == (unique | length)))' "$work/$name.out" >/dev/null; then
        mv -- "$work/$name.out" "$work/$name.json"
        continue
    fi
    failed=$((failed + 1))
    if ((status)); then
        warn "$name adapter failed (exit status $status), keeping its previous entries"
    else
        warn "$name adapter: output does not match the contract, keeping its previous entries"
    fi
    if [[ -f $library ]]; then
        if jq -n --arg source "$name" "$contract"'
            [inputs] | .[0] | arrays | map(select(entry($source)))' \
            "$library" >"$work/$name.old"; then
            mv -- "$work/$name.old" "$work/$name.json"
        else
            warn "cannot read the previous library"
        fi
    fi
done
pids=()

if ((failed && failed == ${#names[@]})) && [[ ! -f $library ]]; then
    warn "every adapter failed and there is no previous library"
    exit 1
fi

# The art set by hand, for any game. A file that is gone does not count.
printf '{"art": {}}\n' >"$work/store"
: >"$work/present"
if [[ -e $games_file || -L $games_file ]]; then
    if [[ -f $games_file && -r $games_file ]] && games_read "$games_file" >"$work/games"; then
        mv -- "$work/games" "$work/store"
        games_art_present "$work/store" >"$work/present"
    else
        warn "$games_file cannot be read, the art set by hand is left out"
    fi
fi

# shellcheck disable=SC2016  # jq variables
join_entries='
def kinds: "cover", "hero", "logo";
(INDEX($present | split("\u0000")[]; .)) as $present
| $store[0].art as $art
| [inputs[]]
| map(.id as $id
      | reduce kinds as $kind (.;
          ($art[$id][$kind] // "") as $file
          | if $file != "" and $present[$file] then .[$kind] = $file else . end))
# Every name of the games that stand for themselves, with the ids it can mean.
| (reduce (.[] | select(.starts == null) | .id as $id | (.id, .aliases[]?) | [., $id]) as [$name, $id]
     ({}; .[$name] += [$id])) as $names
# Only an entry whose game is exactly one of another source is dropped.
| [.[] | . as $entry
   | select(.starts != null)
   | ($names[.starts] // [] | unique) as $ids
   | select(($ids | length) == 1 and ($ids[0] | startswith($entry.source + ":") | not))
   | . + {into: $ids[0]}] as $copies
| (INDEX($copies[]; .id)) as $dropped
| (reduce $copies[] as $copy ({}; .[$copy.into] += [$copy])) as $joined
| map(select($dropped[.id] == null)
      | reduce ($joined[.id] // [])[] as $copy (.;
          reduce kinds as $kind (.; if .[$kind] == "" then .[$kind] = $copy[$kind] else . end)
          | .lastPlayed = ([.lastPlayed, $copy.lastPlayed] | max)
          | .playtimeMin = ([.playtimeMin, $copy.playtimeMin] | max)))
| sort_by(.id)
| map({id, source, title, lastPlayed, playtimeMin, cover, hero, logo, launch})
'
results=("$work"/*.json)
jq -n --rawfile present "$work/present" --slurpfile store "$work/store" \
    "$join_entries" "${results[@]}" </dev/null >"$work/library"

# The store of downloaded art, for what is still missing.
if bash "$here/artwork.sh" apply <"$work/library" >"$work/applied" 9<&-; then
    mv -f -- "$work/applied" "$work/library"
else
    warn "cannot add the downloaded art"
fi
count=$(jq length "$work/library")

state=changed
! cmp -s -- "$work/library" "$library" || state=unchanged

if ((to_stdout)); then
    cat -- "$work/library"
    warn "$count games, $state"
    exit 0
fi

if [[ $state == changed ]]; then
    # Renamed into place, so that the UI never reads half a file.
    pending=$(mktemp "$dir/.library.XXXXXX")
    cat -- "$work/library" >"$pending"
    mv -fT -- "$pending" "$library"
    pending=""
fi
printf 'gamesnack scan: %d games, %s\n' "$count" "$state"

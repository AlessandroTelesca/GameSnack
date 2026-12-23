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
# It exits non-zero if it cannot tell what is installed: its entries of the
# previous library are then kept. "[]" means that nothing is installed.
#
# Environment: GAMESNACK_ADAPTERS_DIR, GAMESNACK_ADAPTER_TIMEOUT (seconds, 30),
# GAMESNACK_LOCK_WAIT (seconds, 10), and what the adapters read.
set -euo pipefail
shopt -s nullglob

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")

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
  and keys == ["cover", "hero", "id", "lastPlayed", "launch", "logo", "playtimeMin", "source", "title"]
  and .source == $source
  and (.id | type == "string" and startswith($source + ":") and length > ($source | length) + 1)
  and (.title | type) == "string"
  and (.lastPlayed | count) and (.playtimeMin | count)
  and (.cover | art) and (.hero | art) and (.logo | art)
  and (.launch | type == "array" and length > 0 and all(.[]; type == "string") and .[0] != "");
'

names=()
for adapter in "$adapters"/*.sh; do
    name=${adapter##*/}
    name=${name%.sh}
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

results=("$work"/*.json)
jq -n '[inputs[]] | sort_by(.id)
    | map({id, source, title, lastPlayed, playtimeMin, cover, hero, logo, launch})' \
    "${results[@]}" </dev/null >"$work/library"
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

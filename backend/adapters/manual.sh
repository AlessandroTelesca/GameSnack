#!/usr/bin/env bash
# The games added by hand, as a JSON array in the format described in scan.sh.
# Reads games.json, which manual.sh writes. Fails (non-zero) if it cannot be
# read, so that the games of the previous library stay.
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
# shellcheck source=../lib/games.sh
source "$here/../lib/games.sh"

die() {
    printf 'gamesnack scan: manual: %s\n' "$1" >&2
    exit 1
}

if [[ ! -e $games_file && ! -L $games_file ]]; then
    echo '[]'
    exit 0
fi
[[ -f $games_file && -r $games_file ]] || die "cannot read $games_file"

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
games_read "$games_file" >"$tmp/store" || die "$games_file is not valid"
games_art_present "$tmp/store" >"$tmp/present"

# The history of these games is the shell's to keep.
jq --rawfile present "$tmp/present" '
    (INDEX($present | split("\u0000")[]; .)) as $present
    | def art: if . != "" and $present[.] then . else "" end;
    .games | map({id, source: "manual", title, lastPlayed: 0, playtimeMin: 0,
                  cover: (.cover | art), hero: (.hero | art), logo: (.logo | art),
                  launch: .command})' "$tmp/store"

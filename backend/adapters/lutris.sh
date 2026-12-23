#!/usr/bin/env bash
# Lutris adapter: prints the installed games as a JSON array, in the format
# described in scan.sh. Reads Lutris' database and artwork only. Fails
# (non-zero) if the database cannot be read; a game without a name is skipped
# with a warning.
#
# GAMESNACK_LUTRIS_DATA: the Lutris data directory (the one with pga.db),
# instead of the one under XDG_DATA_HOME.
set -euo pipefail

warn() {
    printf 'gamesnack scan: lutris: %s\n' "$1" >&2
}

die() {
    warn "$1"
    exit 1
}

data=${XDG_DATA_HOME-}
[[ $data == /* ]] || data=$HOME/.local/share
data=${GAMESNACK_LUTRIS_DATA:-$data/lutris}
[[ $data == /* ]] || data=$PWD/$data
# Lutris keeps its artwork in the data directory; the cache is looked at too.
cache=${XDG_CACHE_HOME-}
[[ $cache == /* ]] || cache=$HOME/.cache
cache=$cache/lutris

[[ ! -d $data || (-r $data && -x $data) ]] || die "cannot read $data"
if [[ ! -e $data/pga.db ]]; then
    echo '[]'
    exit 0
fi
db=$(readlink -f -- "$data/pga.db")
[[ -f $db && -r $db ]] || die "cannot read $db"

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT

stamp() {
    stat -c '%s %y' -- "$db" "$db-wal" 2>/dev/null || true
}

# Reading a database in WAL mode creates or updates the files next to it, even
# with mode=ro, so a copy is read instead. It is taken again if Lutris wrote in
# the meantime.
copy_database() {
    local try before
    for try in 1 2 3; do
        before=$(stamp)
        rm -f -- "$tmp/pga.db" "$tmp/pga.db-wal" "$tmp/pga.db-shm"
        cat -- "$db" >"$tmp/pga.db"
        # The log can be removed at any time, by Lutris closing the database.
        if [[ -f $db-wal ]]; then
            cat -- "$db-wal" >"$tmp/pga.db-wal" || true
        fi
        [[ $(stamp) != "$before" ]] || return 0
        sleep 0.1
    done
    die "$db keeps changing"
}

# Byte 18 of the header is 2 for WAL, 1 for a rollback journal.
if [[ $(od -An -tu1 -j18 -N1 -- "$db") == *2 ]]; then
    copy_database
    uri=$tmp/pga.db
else
    # Read in place, under SQLite's own locks.
    uri=${db//\%/%25}
    uri=${uri//\?/%3f}
    uri="file:${uri//\#/%23}?mode=ro"
fi

query() {
    sqlite3 -batch -bail -init /dev/null -cmd '.timeout 2000' "$@"
}

tables=$'\n'$(query -list "$uri" "SELECT name FROM sqlite_master WHERE type = 'table';")$'\n' ||
    die "cannot read $db"
[[ $tables == *$'\ngames\n'* ]] || die "$db: no games table"

# All columns, as they differ between versions of Lutris.
sql="BEGIN; SELECT 'game' AS gs_row, * FROM games WHERE installed;"
# Hidden games are those in the category ".hidden"; older versions had a column.
if [[ $tables == *$'\ncategories\n'* && $tables == *$'\ngames_categories\n'* ]]; then
    sql+=" SELECT 'hidden' AS gs_row, game_id FROM games_categories
        JOIN categories ON categories.id = games_categories.category_id
        WHERE categories.name = '.hidden';"
fi
query -json "$uri" "$sql COMMIT;" >"$tmp/rows" || die "cannot read $db"

art_dirs=()
for dir in "$data/coverart" "$cache/coverart"; do
    [[ ! -d $dir ]] || art_dirs+=("$dir")
done
: >"$tmp/art"
if ((${#art_dirs[@]})); then
    find -L "${art_dirs[@]}" -mindepth 1 -maxdepth 1 -type f -size +0 \
        \( -name '*.jpg' -o -name '*.png' \) -print0 >"$tmp/art" ||
        warn "some artwork could not be listed"
fi

# NUL-separated pairs: warnings, then the games as JSON. The banners are small
# and wide, so they serve neither as cover nor as hero.
# shellcheck disable=SC2016  # jq variables
filter='
def amount($max):
  (if type == "number" then . elif type == "string" then (tonumber? // 0) else 0 end)
  | if . > 0 and . < $max then . else 0 end;
def text: if type == "number" then tostring elif type == "string" then . else "" end;
def record($tag): "\($tag)\u0000\(.)\u0000";

([inputs] | add // []) as $rows
| ([$rows[] | select(.gs_row == "hidden") | {key: (.game_id | tostring), value: true}]
   | from_entries) as $hidden
| ($art | split("\u0000") | map({key: ., value: true}) | from_entries) as $files
| [$rows[] | select(.gs_row == "game")
   | select(.runner != "steam")
   | select($hidden[.id | tostring] | not)
   | select((.hidden // 0) == 0)
   | . + {title: (.name | text | if . == "" then null else . end)}
   | .title //= (.slug | text)
   | if (.id | type == "number" and . > 0 and . == floor) and .title != "" then .
     else {bad: "entry \(.id | tojson): no id, name or slug, skipped"}
     end] as $games
| ($games[] | .bad // empty | record("warn")),
  ([$games[] | select(.bad == null)
    | (.slug | text) as $slug
    | {id: "lutris:\(.id)", source: "lutris", title,
       lastPlayed: (.lastplayed | amount(1e11) | floor),
       # Hours in the database.
       playtimeMin: (.playtime | amount(1e7) * 60 | round),
       cover: (if $slug == "" or ($slug | contains("/")) then ""
               else first(($data, $cache) as $dir | ("jpg", "png") as $ext
                          | "\($dir)/coverart/\($slug).\($ext)" | select($files[.])) // ""
               end),
       hero: "", logo: "",
       # By id: a slug can belong to several entries.
       launch: ["lutris", "lutris:rungameid/\(.id)"],
       aliases: (if $slug == "" then [] else ["lutris:slug/\($slug)"] end)}]
   | tojson | record("games"))
'

jq -nj --rawfile art "$tmp/art" --arg data "$data" --arg cache "$cache" "$filter" \
    "$tmp/rows" >"$tmp/result"

games='[]'
while IFS= read -r -d '' tag && IFS= read -r -d '' value; do
    case $tag in
        warn) warn "$value" ;;
        games) games=$value ;;
    esac
done <"$tmp/result"
printf '%s\n' "$games"

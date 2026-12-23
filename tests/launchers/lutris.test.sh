#!/usr/bin/env bash
# The Lutris adapter: which entries count, older and newer databases, artwork,
# and databases that are busy, in WAL mode or broken.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

data=$HOME/.local/share/lutris
db=$data/pga.db

sql() {
    sqlite3 -batch -bail -init /dev/null "$db" "$1" >/dev/null
}

# A database as Lutris 0.5.23 makes it.
new_db() {
    rm -rf -- "${data:?}"
    mkdir -p "$data"
    sql "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, sortname TEXT,
             slug TEXT, runner TEXT, directory TEXT, lastplayed INTEGER,
             installed INTEGER, configpath TEXT, playtime REAL, service TEXT);
         CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT UNIQUE);
         CREATE TABLE games_categories (game_id INTEGER, category_id INTEGER);"
}

q() {
    printf "'%s'" "${1//\'/\'\'}"
}

# game ID SLUG NAME [RUNNER] [INSTALLED] [LASTPLAYED] [PLAYTIME]
game() {
    sql "INSERT INTO games (id, slug, name, runner, installed, lastplayed, playtime)
         VALUES ($1, $(q "$2"), $(q "$3"), $(q "${4-wine}"), ${5-1}, ${6-0}, ${7-0})"
}

# Not there, or nothing installed.
read_games lutris
eq "no Lutris" "[]" "$json"
mkdir -p "$data"
read_games lutris
eq "no database" "[]" "$json"
new_db
read_games lutris
eq "empty database" "[]" "$json"
game 1 gone "Gone" wine 0
read_games lutris
eq "nothing installed" "[]" "$json"

# A normal entry.
new_db
game 7 copper-kettle "Copper Kettle" wine 1 1700000000 1.5
read_games lutris
eq "the entry" '[{"id":"lutris:7","source":"lutris","title":"Copper Kettle","lastPlayed":1700000000,"playtimeMin":90,"cover":"","hero":"","logo":"","launch":["lutris","lutris:rungameid/7"],"aliases":["lutris:slug/copper-kettle"]}]' \
    "$(jq -c . <<<"$json")"

# Hidden, uninstalled and Steam games are left out; a slug used twice is not.
new_db
game 1 lantern-road "Lantern Road" linux
game 2 lantern-road "Lantern Road" wine
game 3 secret "Secret"
game 4 from-steam "From Steam" steam
game 5 gone "Gone" wine 0
game 6 favourite "Favourite"
sql "INSERT INTO categories VALUES (1, '.hidden'), (2, 'favorite');
     INSERT INTO games_categories VALUES (3, 1), (6, 2), (99, 1);"
read_games lutris
eq "which games" "1 2 6" "$(names)"
eq "a repeated slug" lutris:rungameid/2 "$(jq -r '.[] | select(.id == "lutris:2") | .launch[1]' <<<"$json")"
eq "no warnings" "" "$err"

# Older versions: a column instead of the category, and columns that are not
# there.
rm -f -- "${db:?}"
sql "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT, installed INTEGER, hidden INTEGER);
     INSERT INTO games VALUES (1, 'Shown', 'shown', 1, 0), (2, 'Hidden', 'hidden', 1, 1),
         (3, 'Unset', 'unset', 1, NULL);"
read_games lutris
eq "hidden column" "1 3" "$(names)"
rm -f -- "${db:?}"
sql "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, installed INTEGER);
     INSERT INTO games VALUES (1, 'Bare', 1);"
read_games lutris
eq "only the needed columns" "Bare 0 0 " "$(get lutris:1 title) $(get lutris:1 lastPlayed) $(get lutris:1 playtimeMin) $(get lutris:1 cover)"
rm -f -- "${db:?}"
sql "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT);"
adapter lutris
[[ $status != 0 && -z $out ]] || fail "no installed column: $status '$out'"

# NULLs and values of the wrong type.
new_db
sql "INSERT INTO games (id, name, slug, installed) VALUES (1, NULL, 'only-a-slug', 1),
         (2, NULL, NULL, 1), (3, 'No Slug', NULL, 1), (4, '', '', 1);
     INSERT INTO games (id, name, slug, installed, lastplayed, playtime)
         VALUES (5, 'Odd Values', 'odd', 1, 'yesterday', 'a while'),
                (6, 'Negative', 'negative', 1, -5, -2.0),
                (7, 1984, 'number', 1, 1700000000.7, 0.001);"
read_games lutris
eq "NULLs" "1 3 5 6 7" "$(names)"
eq "title from the slug" only-a-slug "$(get lutris:1 title)"
eq "odd values" "0 0" "$(get lutris:5 lastPlayed) $(get lutris:5 playtimeMin)"
eq "negative values" "0 0" "$(get lutris:6 lastPlayed) $(get lutris:6 playtimeMin)"
eq "numbers" "1984 1700000000 0" "$(get lutris:7 title) $(get lutris:7 lastPlayed) $(get lutris:7 playtimeMin)"
has "no name" "$err" "entry 2: no id, name or slug, skipped"
has "empty name" "$err" "entry 4: no id, name or slug, skipped"

# Titles are data.
new_db
titles=('Say "Cheese"' "It's Here" "\$(touch $tmp/pwned) \`id\`" $'Two\nLines' 'Über Straße 東京'
    '-rf --help' 'back\slash\n' "'); DROP TABLE games; --" $'tab\there' '] [ , | {}')
for i in "${!titles[@]}"; do
    game "$((i + 1))" "slug-$i" "${titles[i]}"
done
read_games lutris
eq "odd titles: count" "${#titles[@]}" "$(jq length <<<"$json")"
for i in "${!titles[@]}"; do
    eq "title $i" "${titles[i]}" "$(get "lutris:$((i + 1))" title)"
done
[[ ! -e $tmp/pwned ]] || fail "a title was run"

# Artwork: coverart in the data directory, then in the cache; never a banner.
new_db
game 1 has-jpg A
game 2 has-png B
game 3 in-cache C
game 4 banner-only D
game 5 empty-file E
game 6 ../coverart/has-jpg F
game 7 "with space '\$x'" G
file "$data/coverart/has-jpg.jpg"
file "$data/coverart/has-png.png"
file "$XDG_CACHE_HOME/lutris/coverart/in-cache.jpg"
file "$XDG_CACHE_HOME/lutris/coverart/has-jpg.jpg"
file "$data/banners/banner-only.jpg"
file "$data/coverart/empty-file.jpg" ""
file "$data/coverart/with space '\$x'.jpg"
read_games lutris
eq "jpg" "$data/coverart/has-jpg.jpg" "$(get lutris:1 cover)"
eq "png" "$data/coverart/has-png.png" "$(get lutris:2 cover)"
eq "cache" "$XDG_CACHE_HOME/lutris/coverart/in-cache.jpg" "$(get lutris:3 cover)"
eq "banner" "|" "$(get lutris:4 cover)|$(get lutris:4 hero)"
eq "empty file" "" "$(get lutris:5 cover)"
eq "slug with a path" "" "$(get lutris:6 cover)"
eq "slug with spaces" "$data/coverart/with space '\$x'.jpg" "$(get lutris:7 cover)"

# Where the data is.
new_db
game 1 a A
odd="$tmp/50% ?mode=rw #1 data"
mkdir -p "$odd"
mv -- "$db" "$odd/pga.db"
GAMESNACK_LUTRIS_DATA=$odd read_games lutris
eq "GAMESNACK_LUTRIS_DATA with URI characters" 1 "$(names)"
mkdir -p "$tmp/xdg/lutris"
cp -- "$odd/pga.db" "$tmp/xdg/lutris/pga.db"
rm -rf -- "${data:?}"
XDG_DATA_HOME=$tmp/xdg read_games lutris
eq "XDG_DATA_HOME" 1 "$(names)"
mkdir -p "$data"
ln -s "$odd/pga.db" "$db"
read_games lutris
eq "a linked database" 1 "$(names)"

# Reading changes nothing.
new_db
game 1 a A
before=$(snapshot "$data")
read_games lutris
eq "rollback journal: unchanged" "$before" "$(snapshot "$data")"

# hold SQL: a second process runs the statements and keeps the database open.
hold() {
    : >"$tmp/hold"
    rm -f -- "$tmp/held"
    {
        printf '%s\n.shell touch "%s"\n' "$1" "$tmp/held"
        while [[ -e $tmp/hold ]]; do sleep 0.02; done
    } | sqlite3 -batch -init /dev/null "$db" >/dev/null &
    holder=$!
    for ((tries = 0; tries < 250; tries++)); do
        [[ ! -e $tmp/held ]] || return 0
        sleep 0.02
    done
    fail "the database was not opened: $1"
}
release() {
    rm -f -- "$tmp/hold"
    wait "$holder" || true
}

# Lutris is writing: reading goes on until it locks everybody out.
hold "BEGIN IMMEDIATE; INSERT INTO games (id, name, installed) VALUES (2, 'B', 1);"
read_games lutris
eq "a writer: the committed games" 1 "$(names)"
release
hold "BEGIN EXCLUSIVE; INSERT INTO games (id, name, installed) VALUES (3, 'C', 1);"
before=$(snapshot "$data")
adapter lutris
[[ $status != 0 && -z $out ]] || fail "locked: $status '$out'"
has "locked: message" "$err" "cannot read"
eq "locked: unchanged" "$before" "$(snapshot "$data")"
release

# WAL mode, closed: no files appear next to the database.
new_db
game 1 a A
sql "PRAGMA journal_mode = WAL;"
before=$(snapshot "$data")
read_games lutris
eq "WAL: games" 1 "$(names)"
eq "WAL: unchanged" "$before" "$(snapshot "$data")"

# WAL mode, open, with a game that is only in the log.
hold "PRAGMA wal_autocheckpoint = 0; INSERT INTO games (id, name, installed) VALUES (2, 'B', 1);"
[[ -s $db-wal && -e $db-shm ]] || fail "no log to test with"
before=$(snapshot "$data")
read_games lutris
eq "active WAL: games" "1 2" "$(names)"
eq "active WAL: unchanged" "$before" "$(snapshot "$data")"
release
eq "no temporary files" "" "$(ls -A "$TMPDIR")"

# Broken databases.
for content in "" "not a database, but long enough to have a header to look at"; do
    new_db
    printf '%s' "$content" >"$db"
    before=$(snapshot "$data")
    adapter lutris
    [[ $status != 0 && -z $out ]] || fail "broken ('$content'): $status '$out'"
    eq "broken: unchanged" "$before" "$(snapshot "$data")"
done
new_db
for ((i = 1; i <= 200; i++)); do
    printf "INSERT INTO games (id, name, installed) VALUES (%d, '%0100d', 1);\n" "$i" "$i"
done | sqlite3 -batch -bail -init /dev/null "$db"
truncate -s 8192 "$db"
before=$(snapshot "$data")
adapter lutris
[[ $status != 0 && -z $out ]] || fail "truncated: $status '$out'"
eq "truncated: unchanged" "$before" "$(snapshot "$data")"

if ((EUID != 0)); then
    new_db
    chmod 000 "$db"
    adapter lutris
    [[ $status != 0 && -z $out ]] || fail "unreadable: $status '$out'"
    chmod 644 "$db"
    chmod 000 "$data"
    adapter lutris
    [[ $status != 0 && -z $out ]] || fail "unreadable directory: $status '$out'"
    chmod 755 "$data"
fi

finish

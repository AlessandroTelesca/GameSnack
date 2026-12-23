#!/usr/bin/env bash
# A Steam shortcut that only starts a game of Lutris or Heroic is that game.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../shortcuts/lib.sh"
command -v sqlite3 >/dev/null || {
    echo "skipped: sqlite3 not found"
    exit 77
}
compile "$root/native/shortcuts2json.c" "$converter"
export GAMESNACK_SHORTCUTS2JSON=$converter

mkdir -p "$steam/steamapps"
localconfig 1001 1:120:1600000000
grid=$steam/userdata/1001/config/grid
file "$grid/1p.png"
file "$grid/1_hero.jpg"
file "$grid/1_logo.png"

# shortcuts EXE OPTIONS [EXE OPTIONS]...: entries 1, 2, ...
entries() {
    local n=1
    while (($#)); do
        shortcut "$n" "Kettle $n" "$1" $((n == 1 ? 1700000000 : 0)) 0 "$2"
        n=$((n + 1))
        shift 2
    done
}
shortcuts() {
    document entries "$@" >"$steam/userdata/1001/config/shortcuts.vdf"
}

data=$HOME/.local/share/lutris
mkdir -p "$data"
sqlite3 "$data/pga.db" "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT,
    runner TEXT, lastplayed INTEGER, installed INTEGER, playtime REAL);
    INSERT INTO games VALUES (3, 'Kettle 1', 'copper-kettle', 'wine', 1500000000, 1, 3);
    INSERT INTO games VALUES (4, 'Twin', 'twin', 'wine', 0, 1, 0);
    INSERT INTO games VALUES (5, 'Twin again', 'twin', 'wine', 0, 1, 0);"
file "$data/coverart/copper-kettle.jpg"

heroic=$HOME/.config/heroic
mkdir -p "$heroic/legendaryConfig/legendary" "$heroic/store_cache"
printf '{"Lantern": {"title": "Lantern Road"}, "Twice": {"title": "Twice"}}' \
    >"$heroic/legendaryConfig/legendary/installed.json"
mkdir -p "$heroic/gog_store"
printf '{"installed": [{"appName": "Twice"}]}' >"$heroic/gog_store/installed.json"
printf '{"games": [{"app_name": "Twice", "title": "Twice"}]}' >"$heroic/store_cache/gog_library.json"

list() {
    jq -r '[.[].id] | join(" ")' <<<"$json"
}
all="heroic:gog:Twice heroic:legendary:Lantern heroic:legendary:Twice lutris:3 lutris:4 lutris:5"
of() {
    jq -r --arg id "$1" '.[] | select(.id == $id) | '"$2" <<<"$json"
}

# The real case.
shortcuts '"lutris"' 'lutris:rungameid/3'
scan_json
eq "merged" "$all" "$(list)"
eq "the launcher's entry, with the shortcut's art where it had none" \
    "Kettle 1|$data/coverart/copper-kettle.jpg|$grid/1_hero.jpg|$grid/1_logo.png|1700000000|180|lutris lutris:rungameid/3" \
    "$(of lutris:3 '"\(.title)|\(.cover)|\(.hero)|\(.logo)|\(.lastPlayed)|\(.playtimeMin)|\(.launch | join(" "))"')"
eq "nine keys" '["cover","hero","id","lastPlayed","launch","logo","playtimeMin","source","title"]' \
    "$(jq -c 'map(keys) | unique[]' <<<"$json")"
# The larger playtime, whichever it is.
sqlite3 "$data/pga.db" "UPDATE games SET playtime = 1 WHERE id = 3;"
rm -- "$data/coverart/copper-kettle.jpg"
scan_json
eq "from the shortcut" "$grid/1p.png|120" "$(of lutris:3 '"\(.cover)|\(.playtimeMin)"')"

# Art set by hand: the launcher's own first, then the shortcut's.
printf '\x89PNG\r\n\x1a\n' >"$tmp/c.png"
printf '\xff\xd8\xff\xe0' >"$tmp/h.jpg"
bash "$root/backend/manual.sh" art lutris:3 cover "$tmp/c.png" >/dev/null
bash "$root/backend/manual.sh" art shortcuts:1 cover "$tmp/h.jpg" >/dev/null
bash "$root/backend/manual.sh" art shortcuts:1 hero "$tmp/h.jpg" >/dev/null
scan_json
[[ $(of lutris:3 .cover) == *.png && $(of lutris:3 .hero) == *.jpg && $(of lutris:3 .hero) != "$grid"/* ]] ||
    fail "art set by hand: $(of lutris:3 '"\(.cover) \(.hero)"')"
rm -rf -- "${HOME:?}/.local/share/gamesnack"

# merges ID EXE OPTIONS: the shortcut joins that game.
merges() {
    shortcuts "$2" "$3"
    scan_json
    eq "$2 $3: merged" "$all" "$(list)"
    eq "$2 $3: into $1" "$grid/1_logo.png" "$(of "$1" .logo)"
}
# stays EXE OPTIONS: nothing says for sure which game it is.
stays() {
    shortcuts "$1" "$2"
    scan_json
    eq "$1 $2: stays" "$all shortcuts:1" "$(list)"
}
merges lutris:3 '"/usr/bin/lutris"' '"lutris:rungameid/3"'
merges lutris:3 '"flatpak"' 'run net.lutris.Lutris lutris:rungameid/3'
merges lutris:3 '"env"' 'LUTRIS_SKIP_INIT=1 lutris "lutris:rungame/copper-kettle"'
merges lutris:3 '"lutris" "lutris:rungameid/3"' ''
merges heroic:legendary:Lantern '"heroic"' '--no-gui "heroic://launch?appName=Lantern&runner=legendary"'
merges heroic:legendary:Lantern '"heroic"' "'heroic://launch?runner=legendary&appName=Lantern'"
merges heroic:legendary:Lantern '"heroic"' 'heroic://launch/legendary/Lantern'
merges heroic:legendary:Lantern '"heroic"' 'heroic://launch/Lantern'
merges heroic:legendary:Lantern '"heroic"' 'heroic://launch?appName=Lantern'
merges heroic:gog:Twice '"heroic"' 'heroic://launch?appName=Twice&runner=gog'

stays '"lutris"' 'lutris:rungameid/99'
stays '"lutris"' 'lutris:rungame/absent'
stays '"lutris"' 'lutris:rungame/twin'
stays '"lutris"' ''
stays '"lutris"' 'rungameid/3'
stays '"lutris"' 'xlutris:rungameid/3'
stays '"lutris"' 'lutris:rungameid/3x'
stays '"lutris"' 'lutris:rungameid/3 lutris:rungameid/4'
stays '"heroic"' 'heroic://launch/Twice'
stays '"heroic"' 'heroic://launch?appName=Lantern&runner=gog'
stays '"heroic"' 'heroic://launch?appName=$(x)&runner=legendary'

# The same title is no evidence.
shortcuts '"/opt/kettle"' '-x'
scan_json
eq "same title" "$all shortcuts:1" "$(list)"
eq "same title: both" "Kettle 1|Kettle 1" "$(of lutris:3 .title)|$(of shortcuts:1 .title)"

# Two shortcuts for one game, and another one beside them.
shortcuts '"lutris"' 'lutris:rungameid/3' '"lutris"' 'lutris:rungame/copper-kettle' '"other"' ''
scan_json
eq "two for one" "$all shortcuts:3" "$(list)"

# The launcher's adapter fails without a previous library: the shortcut stays.
shortcuts '"lutris"' 'lutris:rungameid/3'
cp "$data/pga.db" "$tmp/pga.db"
printf 'garbage garbage garbage garbage' >"$data/pga.db"
scan_json
eq "adapter failed" "heroic:gog:Twice heroic:legendary:Lantern heroic:legendary:Twice shortcuts:1" "$(list)"
# With one, the kept entry is the game.
cp "$tmp/pga.db" "$data/pga.db"
run "$scan"
printf 'garbage garbage garbage garbage' >"$data/pga.db"
run "$scan"
eq "kept entry: status" 0 "$status"
eq "kept entry" "$all" "$(jq -r '[.[].id] | join(" ")' "$library")"
# Not listed any more: the shortcut is all there is.
cp "$tmp/pga.db" "$data/pga.db"
sqlite3 "$data/pga.db" "UPDATE games SET installed = 0 WHERE id = 3;"
scan_json
eq "game not listed" "heroic:gog:Twice heroic:legendary:Lantern heroic:legendary:Twice lutris:4 lutris:5 shortcuts:1" "$(list)"

finish

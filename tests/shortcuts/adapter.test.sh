#!/usr/bin/env bash
# adapters/shortcuts.sh, run by scan.sh.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
compile "$root/native/shortcuts2json.c" "$converter"

adapter=$root/backend/adapters/shortcuts.sh
# Only this adapter.
export GAMESNACK_ADAPTERS_DIR=$tmp/adapters
export GAMESNACK_STEAM_ROOT=$tmp/steam
export GAMESNACK_SHORTCUTS2JSON=$converter
mkdir -p "$GAMESNACK_ADAPTERS_DIR"
ln -s "$adapter" "$GAMESNACK_ADAPTERS_DIR/shortcuts.sh"
steam=$GAMESNACK_STEAM_ROOT

# vdf ACCOUNT COMMAND [ARGS...]: the account's shortcuts.vdf, with the entries
# that the command writes.
vdf() {
    local dir=$steam/userdata/$1/config
    shift
    mkdir -p "$dir"
    document "$@" >"$dir/shortcuts.vdf"
}
get() {
    jq -r "$1" <<<"$json"
}
# entry APPID KEY
entry() {
    jq -r --arg id "shortcuts:$1" --arg key "$2" '.[] | select(.id == $id) | .[$key]' <<<"$json"
}

scan_json
eq "no Steam" "[]" "$json"

mkdir -p "$steam/steamapps"
scan_json
eq "Steam without accounts" "[]" "$json"

localconfig 1001 7:1
loginusers 1001::1000
scan_json
eq "no shortcuts.vdf" "[]" "$json"
# Without the file it does not matter whether the program is built.
GAMESNACK_SHORTCUTS2JSON=$tmp/absent run bash "$adapter"
eq "not built, no file" "0 [] " "$status $out $err"

# Two Steam knows as non-Steam games; 3000000001 is -1294967295 signed.
normal() {
    shortcut -1294967295 'Copper Kettle' '"/opt/copper kettle/run" --flag' 1700000000
    shortcut 2147483649 'Glass Harbor' '"harbor"'
}
vdf 1001 normal
GAMESNACK_SHORTCUTS2JSON=$tmp/absent run bash "$adapter"
eq "not built: status" 1 "$status"
eq "not built: no output" "" "$out"
has "not built: warning" "$err" "not built"
has "not built: how" "$err" "meson compile -C build"

localconfig 1001 -1294967295:71:1600000000 -2147483647:5:1650000000 3000000001:999
scan_json
eq "the entry" '{"id":"shortcuts:3000000001","source":"shortcuts","title":"Copper Kettle","lastPlayed":1700000000,"playtimeMin":71,"cover":"","hero":"","logo":"","launch":["steam","steam://rungameid/12884901892328521728"]}' \
    "$(jq -c '.[] | select(.title == "Copper Kettle")' <<<"$json")"
eq "count" 2 "$(get length)"
eq "LastPlayed of the account, when the file has 0" 1650000000 "$(entry 2147483649 lastPlayed)"
eq "playtime" 5 "$(entry 2147483649 playtimeMin)"

printf '"UserLocalConfigStore"\n{\n\t"Soft' >"$steam/userdata/1001/config/localconfig.vdf"
scan_json
eq "broken localconfig: entries stay" 2 "$(get length)"
eq "broken localconfig: no playtime" 0 "$(entry 3000000001 playtimeMin)"
has "broken localconfig: warning" "$err" "localconfig.vdf: truncated"
localconfig 1001 7:1

# What is left out.
mixed() {
    shortcut 10 'Kept' 'k'
    shortcut 11 '' 'no name'
    shortcut 12 'No Exe' ''
    shortcut 13 'Empty Exe' '""'
    shortcut 14 'Hidden' 'h' 0 1
    shortcut 0 'No Appid' 'z'
    shortcut "" 'Old Entry' 'o'
    shortcut 15 'Twice' 'a' 100
    shortcut 15 'Twice newer' 'b' 200
    shortcut 16 $'  Spaced "Title"\x1b\n ' 's'
    shortcut 17 $'Broken \xff bytes' 's'
}
vdf 1001 mixed
scan_json
eq "ids" "shortcuts:10 shortcuts:15 shortcuts:16 shortcuts:17" "$(get 'map(.id) | join(" ")')"
eq "the more recently played duplicate" "Twice newer" "$(entry 15 title)"
eq "title as it is" $'  Spaced "Title"\x1b\n ' "$(entry 16 title)"
eq "replaced bytes" $'Broken \xef\xbf\xbd bytes' "$(entry 17 title)"
has "no name" "$err" "a shortcut without a name, skipped"
has "no exe" "$err" '"No Exe": no program, skipped'
has "empty quotes" "$err" '"Empty Exe": no program, skipped'
has "no appid" "$err" '"No Appid": no appid, skipped'
has "old entry" "$err" '"Old Entry": no appid, skipped'
has "duplicate" "$err" '"Twice": 2 shortcuts with one id, one kept'
[[ $err != *Hidden* ]] || fail "a hidden entry is warned about"
[[ $err != *$'\x1b'* ]] || fail "control characters reach the terminal"

# Art: only custom art, the newest file of a kind.
vdf 1001 normal
grid=$steam/userdata/1001/config/grid
file "$grid/3000000001p.jpg"
file "$grid/3000000001p.png"
touch -d '2001-01-01' "$grid/3000000001p.jpg"
file "$grid/3000000001_hero.webp"
file "$grid/3000000001_logo.jpeg"
# The landscape picture and the icon are not used, nor an empty file.
file "$grid/2147483649.jpg"
file "$grid/2147483649_icon.jpg"
file "$grid/2147483649_logo.png" ""
file "$grid/2147483649_hero.json"
file "$steam/userdata/1002/config/grid/2147483649p.png"
scan_json
art() {
    jq -r --arg id "shortcuts:$1" '.[] | select(.id == $id) | [.cover, .hero, .logo] | join("|")' <<<"$json" |
        sed "s|$grid/|G/|g"
}
eq "art" "G/3000000001p.png|G/3000000001_hero.webp|G/3000000001_logo.jpeg" "$(art 3000000001)"
eq "no art" "||" "$(art 2147483649)"

# The account used last, chosen as the Steam adapter does.
other() {
    shortcut 20 'Other Account' 'o'
}
localconfig 1002 7:1
vdf 1002 other
loginusers 1001::1000 1002::2000
scan_json
eq "newest timestamp" "Other Account" "$(get 'map(.title) | join(",")')"
loginusers 1001:1:1000 1002:0:2000
scan_json
eq "MostRecent wins" 2 "$(get length)"
loginusers 1003::3000 1002::1000 1001::500
scan_json
eq "account without settings is passed over" "Other Account" "$(get 'map(.title) | join(",")')"
rm -- "$steam/config/loginusers.vdf"
touch -d '2001-01-01' "$steam/userdata/1002/config/localconfig.vdf"
scan_json
eq "no loginusers: newest settings" 2 "$(get length)"
# The last used account has none: another account's are not shown instead.
loginusers 1001::2000 1002::1000
rm -- "$steam/userdata/1001/config/shortcuts.vdf"
scan_json
eq "only the last used account" "[]" "$json"

# A file that cannot be read keeps the entries of the previous library. The
# cache is the temporary one of these tests.
vdf 1001 normal
run "$scan"
eq "written" "0 gamesnack scan: 2 games, changed" "$status $out"
printf '\0shortcuts\0\0000\0\2appid' >"$steam/userdata/1001/config/shortcuts.vdf"
run "$scan"
eq "truncated file" "0 gamesnack scan: 2 games, unchanged" "$status $out"
has "truncated file: message" "$err" "truncated"
has "truncated file: kept" "$err" "shortcuts adapter failed"
: >"$steam/userdata/1001/config/shortcuts.vdf"
run "$scan"
eq "empty file" "0 gamesnack scan: 2 games, unchanged" "$status $out"
GAMESNACK_SHORTCUTS2JSON=$tmp/absent run "$scan"
eq "program gone" "0 gamesnack scan: 2 games, unchanged" "$status $out"
vdf 1001 true
run "$scan"
eq "all shortcuts removed" "0 gamesnack scan: 0 games, changed" "$status $out"

# Without the variable: build/ in the repository that holds the adapter.
repo="$tmp/a checkout"
mkdir -p "$repo/backend/adapters" "$repo/backend/lib" "$repo/build"
cp "$adapter" "$repo/backend/adapters/"
cp "$root/backend/lib/vdf2json.awk" "$root/backend/lib/steam.sh" "$repo/backend/lib/"
cp "$converter" "$repo/build/"
vdf 1001 normal
unset GAMESNACK_SHORTCUTS2JSON
run bash "$repo/backend/adapters/shortcuts.sh"
eq "default place: status ($err)" 0 "$status"
eq "default place" 2 "$(jq length <<<"$out")"

eq "no temporary files" "" "$(ls -A "$TMPDIR")"

finish

#!/usr/bin/env bash
# "Your games" on the settings page, inside a nested niri, with the real
# manual.sh and scan: adding by hand and from an installed app, editing, removing,
# pictures of any game, every way it can fail, forms which are left unsaved, the
# editing in the fields and the key, which stays as private as it was. Exit code
# 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype wl-copy wl-paste gcc wayland-scanner pkg-config pgrep base64 flock"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
fi
enter_nested "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"

# A scan which finds the own games, and one of a launcher with a picture of its
# own. Nothing of what is installed here.
pics="$work/my pictures"
mkdir "$pics"
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
# picture NAME: a small PNG, unlike every other one.
picture() {
    base64 -d <<<"$png" >"$pics/$1"
    printf '%s' "$1" >>"$pics/$1"
}
for name in "my cover.png" own.png one.png two.png three.png; do picture "$name"; done
export GAMESNACK_NO_SCAN=0
ln -s "$root/backend/adapters/manual.sh" "$GAMESNACK_ADAPTERS_DIR/manual.sh"
jq -n --arg cover "$pics/own.png" \
    '[{id: "steam:620", source: "steam", title: "Portal Two", lastPlayed: 900, playtimeMin: 0,
       cover: $cover, hero: "", logo: "", launch: ["true"]}]' >"$work/steam.json"
export STEAM_SAMPLE=$work/steam.json
printf '#!/usr/bin/env bash\ncat -- "$STEAM_SAMPLE"\n' >"$GAMESNACK_ADAPTERS_DIR/steam.sh"
chmod +x "$GAMESNACK_ADAPTERS_DIR/steam.sh"

# Installed apps: one which only its generic name finds, one which menus leave
# out, and an id which ends in ".desktop" beside the entry it could be taken for.
export XDG_DATA_DIRS=$work/share
apps=$XDG_DATA_HOME/applications
mkdir -p "$apps" "$work/share/applications"
# entry FILE NAME [LINE...]
entry() {
    local file=$1 name=$2
    shift 2
    printf '%s\n' '[Desktop Entry]' Type=Application "Name=$name" Exec=true "$@" >"$file"
}
entry "$apps/alpha.desktop" "Alpha Racer"
entry "$apps/beta.desktop" "Beta Quest" GenericName=Puzzle
entry "$apps/unseen.desktop" "Unseen Tool" NoDisplay=true
entry "$apps/org.example.desktop.desktop" "Dotted Game"
entry "$work/share/applications/org.example.desktop" "Decoy"

# Stands in front of manual.sh: notes what it is asked, then does what the mode
# says.
export REAL_MANUAL=$root/backend/manual.sh
export GAMESNACK_MANUAL_SCRIPT=$work/manual.sh
cat >"$GAMESNACK_MANUAL_SCRIPT" <<'SCRIPT'
mode=$(<"$FAKE_DIR/mode")
[[ ${2-} != list ]] || mode=real
[[ ${2-} == list ]] || printf '%s\0' "${@:2}" | jq -Rsc 'split("\u0000")[:-1]' >>"$FAKE_DIR/calls"
case $mode in
    real) exec bash "$REAL_MANUAL" "$@" ;;
    held)
        for _ in {1..500}; do
            [[ ! -e $FAKE_DIR/go ]] || break
            sleep 0.02
        done
        exec bash "$REAL_MANUAL" "$@"
        ;;
    missing) exit 127 ;;
    hang) exec sleep 60 ;;
esac
SCRIPT
echo real >"$FAKE_DIR/mode"
: >"$FAKE_DIR/calls"
export GAMESNACK_LOCK_WAIT=1 GAMESNACK_MANUAL_LIMIT_MS=2500

# A pad which presses what is written into a fifo.
mkfifo "$FAKE_DIR/pad.fifo"
exec 8<>"$FAKE_DIR/pad.fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'PAD'
#!/usr/bin/env bash
exec 3<>"$FAKE_DIR/pad.fifo"
while IFS= read -r -t 0.05 -u 3 _; do :; done
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do printf '%s\n' "$line"; done
PAD
chmod +x "$GAMESNACK_PAD"

# ------------------------------------------------------------------ helpers

read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
games=$XDG_DATA_HOME/gamesnack/games.json
library=$XDG_CACHE_HOME/gamesnack/library.json

pointer() {
    "$work/vpointer" "$width" "$height" "$@"
}

page() {
    debug page | grep -m1 -E '^(\{|null)'
}

# on_page JQ-FILTER: $p in it is the report itself.
on_page() {
    local reply
    reply=$(page 2>/dev/null) && jq -e ". as \$p | $1" <<<"$reply" >/dev/null
}

expect_page() {
    local deadline=$((SECONDS + 10))
    until on_page "$2"; do
        ((SECONDS < deadline)) || die "$1: $(page) $(cat "$FAKE_DIR/calls")"
        sleep 0.02
    done
}

keyboard_there() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.keyboard' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

open_page() {
    "$cli" settings || die "gamesnack settings failed"
    expect_page "the page" '$p != null'
    wait_for "the keyboard" keyboard_there
}

closed() {
    expect_page "${1:-no page}" '$p == null'
}

# row ID: of the report.
row() {
    printf '(.rows[] | select(.id == "%s"))' "$1"
}

focused() {
    page | jq -r .focus
}

at() {
    expect_page "the focus on $1" ".focus == \"$1\""
}

# to ID: by Up and Down, which work in a field as well.
to() {
    local try now key
    for try in {1..60}; do
        now=$(focused)
        [[ $now != "$1" ]] || return 0
        key=$(page | jq -r --arg to "$1" --arg now "$now" \
            '[.rows[].id] as $ids | if $to == "@tabs" or ($ids | index($to)) < ($ids | index($now) // -1)
             then "Up" else "Down" end')
        press "$key"
        expect_page "a row on the way to $1" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

# section KEY: from a section, by the tabs.
section() {
    local try now
    to @tabs
    for try in {1..8}; do
        now=$(page | jq -r .section)
        [[ $now != "$1" ]] || break
        press Right
        expect_page "a section on" ".section != \"$now\""
    done
    expect_page "section $1" ".section == \"$1\""
}

opened_on_games() {
    open_page
    section games
    press Down
    at add
}

# placeholder ID TEXT: the field is empty and says this.
placeholder() {
    expect_page "$1 says $2 while empty" "$(row "$1").field | .text == \"\" and .placeholder == \"$2\""
}

own_facts() {
    debug report | grep -m1 '^{' | jq -e '.details.lines[0] == ["Source", "Added by you"]' >/dev/null
}

# holds ID TEXT: the field has it.
holds() {
    local deadline=$((SECONDS + 10))
    until page | jq -e --arg id "$1" --arg text "$2" 'any(.rows[]; .id == $id and .field.text == $text)' >/dev/null
    do
        ((SECONDS < deadline)) || die "$1 does not hold '$2': $(page)"
        sleep 0.02
    done
}

# fill ID TEXT: in place of what is there.
fill() {
    to "$1"
    chord ctrl a
    press BackSpace
    holds "$1" ""
    [[ -z $2 ]] || enter "$2"
    holds "$1" "$2"
}

# says ID PATTERN: the detail or note of the row.
says() {
    expect_page "$1 says $2" "$(row "$1").detail | test(\"$2\")"
}

# rect JQ-PATH: of the page; sets x, y, w, h.
rect() {
    read -r x y w h < <(page | jq -r "$1 | \"\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)\"")
    [[ $h == [0-9]* ]] || die "no $1: $(page)"
}

click() {
    rect "$1"
    pointer move $((x + w / 2)) $((y + h / 2)) click
}

seen() {
    debug pad | grep -m1 '^{' | jq .seen
}

deliver() {
    local before
    before=$(seen)
    printf '%s\n' "$@" >&8
    local deadline=$((SECONDS + 10))
    until (($(seen) >= before + $#)); do
        ((SECONDS < deadline)) || die "pad lines not read: $(debug pad)"
        sleep 0.02
    done
}

tap() {
    local button
    for button in "$@"; do
        deliver "press $button" "release $button"
    done
}

calls() {
    wc -l <"$FAKE_DIR/calls"
}

# called JSON: the last thing manual.sh was asked, after "--json".
called() {
    local last
    last=$(tail -n 1 "$FAKE_DIR/calls")
    jq -en --argjson got "$last" --argjson want "$1" '$got == $want' >/dev/null || die "asked $last, not $1"
}

# filed JQ-FILTER: of games.json.
filed() {
    local deadline=$((SECONDS + 10))
    until jq -e "$1" "$games" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || die "not in games.json: $1: $(cat "$games") $(page)"
        sleep 0.02
    done
}

# shelved JQ-FILTER: of library.json, once a scan has written it.
shelved() {
    local deadline=$((SECONDS + 10))
    until jq -e "$1" "$library" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || die "not in the library: $1: $(cat "$library")"
        sleep 0.02
    done
}

id_of() {
    jq -r --arg title "$1" '.games[] | select(.title == $title) | .id' "$games"
}

# The lock on the folder of games.json, as manual.sh takes it.
lock_free() {
    flock -n "${games%/*}" true
}
lock_taken() {
    ! lock_free
}

clipboard_is() {
    [[ $(timeout 2 wl-paste --no-newline 2>/dev/null) == "$1" ]]
}

# ------------------------------------------------------------------ the list, and adding

start
wait_for "the surface" surface_up
shelved 'length == 1'
opened_on_games
expect_page "nothing yet" '[.rows[].id] == ["add", "pictures", "note:empty"]'
says note:empty "No games of your own"
expect_page "the selected game" "$(row pictures).label == \"Pictures for Portal Two\""

press Return
expect_page "a new form" '.sub == "game" and .title == "Add a game" and .focus == "name"'
# What a gamepad cannot do is said only while one is in use.
expect_page "no word about a gamepad" '[.rows[].id] | index("note:keyboard") == null'
says note:pictures "^Pictures .optional.*PNG, JPEG or WebP.*30 MiB"
says apps "^Added right away. Or fill in the form below.$"
says command "^Use quotes around words with spaces."
placeholder cover "No picture"
expect_page "no way to remove what is not there" '[.rows[].id] | index("remove") == null and index("clear:cover") == null'
expect_page "nothing to discard" "$(row cancel).label == \"Cancel\""
# A placeholder stands where the text will, and after the caret while typed into.
expect_page "where the text begins" "$(row cover).field | .placeholderAt.x == .lettersAt.x"
expect_page "a caret before the placeholder" "$(row name).field
    | .caret and .caretAt.w >= 2 and .placeholderAt.x >= .caretAt.x + .caretAt.w"
enter "My Game"
press Down
at command
enter "sh -c 'echo \"hi there\"' x\\ y ''"
press Tab
at cover
enter "file://${pics// /%20}/my%20cover.png"
no_windows "the form"
press Return
expect_page "back on the list, at the new game" \
    '.sub == "" and (.focus | startswith("game:manual:")) and .status == "Added"'
mine=$(id_of "My Game")
[[ $mine == manual:* ]] || die "no game: $(cat "$games")"
at "game:$mine"
called "$(jq -nc --arg cover "$pics/my cover.png" \
    '["add", "--title", "My Game", "--cover", $cover, "--", "sh", "-c", "echo \"hi there\"", "x y", ""]')"
filed '.games[0].command == ["sh", "-c", "echo \"hi there\"", "x y", ""]'
filed '.games[0].cover | test("/artwork/manual/[0-9a-f]{64}\\.png$")'
filed '.games[0].hero == ""'
cmp -s "$pics/my cover.png" "$(jq -r '.games[0].cover' "$games")" || die "not the picture"
shelved "any(.[]; .id == \"$mine\" and .title == \"My Game\")"
expect_page "with its command" "$(row "game:$mine").detail | test(\"^sh -c 'echo\")"

# ------------------------------------------------------------------ editing only what was changed

press Return
expect_page "the form of it" '.sub == "game" and .title == "Edit game" and .focus == "name"'
holds name "My Game"
holds command "sh -c 'echo \"hi there\"' 'x y' ''"
# The file kept has a name which says nothing, so it is not shown.
placeholder cover "Your picture is set"
placeholder hero "No picture"
expect_page "a way to remove what is there" '[.rows[].id] as $ids
    | ($ids | index("clear:cover")) == ($ids | index("cover")) + 1 and ($ids | index("clear:hero")) == null'
expect_page "in words" "$(row clear:cover) | .label == \"Remove your cover\" and .action == \"Remove\""
expect_page "nothing to discard" "$(row cancel).label == \"Cancel\""
cover_file=$(jq -r '.games[0].cover' "$games")
# The field with the focus and left alone is not sent.
to cover
fill name "Renamed"
press Return
expect_page "saved" ".sub == \"\" and .focus == \"game:$mine\" and .status == \"Saved\""
called "[\"edit\", \"$mine\", \"--title\", \"Renamed\"]"
shelved 'any(.[]; .title == "Renamed")'

# Nothing changed: nothing is run.
press Return
at name
before=$(calls)
press Return
expect_page "back" ".sub == \"\" and .focus == \"game:$mine\""
(($(calls) == before)) || die "saved without a change"

filed ".games[0].cover == \"$cover_file\""

# A field which was typed into and emptied again changes nothing either.
press Return
fill cover "x"
expect_page "something to discard" "$(row cancel).label == \"Discard changes\""
fill cover ""
expect_page "nothing to discard" "$(row cancel).label == \"Cancel\""
fill cover "   "
before=$(calls)
press Return
expect_page "back" ".sub == \"\" and .focus == \"game:$mine\""
(($(calls) == before)) || die "an empty picture field was sent"
filed ".games[0].cover == \"$cover_file\""

# Removing a picture is a row of its own; the form stays, with what was typed.
press Return
fill name "Not saved yet"
to clear:cover
press Return
expect_page "removed, and still here" '.sub == "game" and .status == "Removed" and .focus == "hero"'
called "[\"edit\", \"$mine\", \"--cover\", \"\"]"
filed '.games[0].cover == "" and .games[0].title == "Renamed"'
holds name "Not saved yet"
placeholder cover "No picture"
expect_page "no longer set" '[.rows[].id] | index("clear:cover") == null'
to cancel
press Return
expect_page "discarded" "$(row "game:$mine").mark == \"\""

# A command which was not touched is not sent, whatever it holds.
odd=(run $'line\nbreak' "it's \"so\"" 'a\b' "" "é ü 漢字" $'tab\there' '~/x' "  ")
bash "$REAL_MANUAL" add --title "Odd" -- "${odd[@]}" >/dev/null 2>&1
other=$(id_of Odd)
wanted=$(jq -c '.games[] | select(.title == "Odd") | .command' "$games")
# The list is read again when the section is shown.
section launchers
section games
press Down
to "game:$other"
press Return
at name
fill name "Still odd"
press Return
expect_page "saved" '.sub == ""'
called "[\"edit\", \"$other\", \"--title\", \"Still odd\"]"
filed ".games[] | select(.id == \"$other\") | .command == $wanted"
# Touched, it splits back into the same arguments and the new one.
press Return
to command
press End
enter " z"
press Return
expect_page "saved" '.sub == ""'
filed ".games[] | select(.id == \"$other\") | .command == ($wanted + [\"z\"])"

# Longer than any limit of the key's field.
long=$(printf 'x%.0s' {1..700})
press Return
fill command "run $long"
expect_page "the caret in sight" "$(row command).field | .caret and .caretAt.x >= .box.x
    and .caretAt.x + .caretAt.w <= .box.x + .box.w and .cursor == 704"
press Home
expect_page "and at the start" "$(row command).field | .cursor == 0 and .caretAt.x >= .box.x
    and .caretAt.x < .box.x + .box.w / 4"
press Return
expect_page "saved" '.sub == ""'
filed ".games[] | select(.id == \"$other\") | .command == [\"run\", \"$long\"]"
# A form opened on a long command. Selected leftwards from the end, what is
# selected stays in sight: nothing scrolls until the caret would leave the field.
press Return
to command
expect_page "the end in sight" "$(row command).field | .cursor == 704 and .caretAt.x > .box.x + .box.w - 30"
spare
wtype -k "$spare_key" -M shift -k Left -k Left -k Left -k Left -k Left -k Left -m shift
expect_page "a selection in sight" "$(row command).field | .selected == 6 and .caretAt.x >= .box.x
    and .caretAt.x + .caretAt.w < .box.x + .box.w - 30"
press Escape
expect_page "back" '.sub == ""'
at "game:$other"

# ------------------------------------------------------------------ what is wrong

to add
press Return
at name
expect_page "no sign, a thin border" "$(row name) | .sign == null and .field.border == 2"
before=$(calls)
press Return
expect_page "a name is needed" '.sub == "game" and .focus == "name" and .failed'
says name "Give the game a name"
says command "Enter the command"
# Told apart from help without colour: a sign and a heavier border, with and
# without the focus. The design here is "dms", whose focused field has one of 2.
expect_page "marked as wrong" "$(row name) | .sign != null and .field.border == 3"
expect_page "without the focus too" "$(row command) | (.focused | not) and .sign != null and .field.border == 3
    and .field.edge == \"#f2b8b5\""
expect_page "and only there" "$(row cover) | .sign == null and .field.border == 1"
# It is said of that page: leaving takes it away.
press Escape
expect_page "gone with the page" '.sub == "" and .status == ""'
to add
press Return
at name
enter "Broken"
press Return
at command
says command "Enter the command"
enter "a 'b"
says command "Use quotes around words"
press Return
says command "quote ' is not closed"
fill command "true"
fill cover "relative.png"
press Down Down Down
press Return
at cover
says cover "full path"
(($(calls) == before)) || die "a form with mistakes was sent"

# From manual.sh, and the form keeps what was typed.
fill cover "/etc/hostname"
press Return
at cover
says cover "Not a PNG, JPEG or WebP image"
holds name "Broken"
holds command "true"
fill cover "$work/nothing.png"
press Return
says cover "No such file"
fill cover ""

# Another change is running.
flock "${games%/*}" sleep 30 &
holder=$!
pids+=("$holder")
wait_for "the lock to be taken" lock_taken
press Return
expect_page "busy elsewhere" '.sub == "game" and .focus == "save"'
says note:problem "Another change is still running"
expect_page "a sign on the note" "$(row note:problem).sign != null"
pkill -P "$holder" 2>/dev/null || true
wait "$holder" || true
wait_for "the lock to be free" lock_free

# Damaged: nothing is changed.
cp "$games" "$work/games.good"
echo '{"version": 1, "games": [' >"$games"
press Return
says note:problem "games.json, is damaged"
[[ $(<"$games") == '{"version": 1, "games": [' ]] || die "a damaged file was written over"
cp "$work/games.good" "$games"

# Its program cannot be run, or never ends.
echo missing >"$FAKE_DIR/mode"
press Return
says note:problem "cannot be run"
echo hang >"$FAKE_DIR/mode"
press Return
expect_page "under way" "$(row save).label == \"Saving…\" and ($(row save).enabled | not)"
says note:problem "took too long"
expect_page "free again" "$(row save).enabled"
# One run at a time.
echo held >"$FAKE_DIR/mode"
rm -f "$FAKE_DIR/go"
before=$(calls)
press Return
expect_page "under way" "$(row save).label == \"Saving…\""
press Return Return
touch "$FAKE_DIR/go"
expect_page "saved" '.sub == "" and .status == "Added"'
(($(calls) == before + 1)) || die "run more than once"
echo real >"$FAKE_DIR/mode"

# A command which is not there is saved, and said.
to add
press Return
enter "Warned"
press Down
enter "no-such-program-here"
press Return
expect_page "saved with a warning" '.sub == "" and (.status | test("Added, but note: no such command"))'
says note:notice "no such command"

# ------------------------------------------------------------------ left unsaved

to add
press Return
enter "Half done"
expect_page "it says what Cancel does now" "$(row cancel).label == \"Discard changes\""
press Escape
expect_page "kept" '.sub == "" and .focus == "add" and (.status | test("kept, not saved"))'
expect_page "marked" "$(row add).mark == \"Not saved\""
press Return
holds name "Half done"
# The page closed, by the chord, by the sign and by the end of navigation mode.
chord ctrl comma
closed
opened_on_games
press Return
holds name "Half done"
click .close
closed "the sign"
opened_on_games
press Return
holds name "Half done"
expect 0 "" nav off
closed "nav off"
opened_on_games
press Return
holds name "Half done"
to cancel
press Return
expect_page "cancelled" ".sub == \"\" and $(row add).mark == \"\""
press Return
holds name ""
press Escape
expect_page "nothing to keep" '.sub == "" and (.status | test("kept") | not)'

# Of a game: kept for that one.
to "game:$mine"
press Return
fill name "Renamed again"
press Escape
expect_page "marked" "$(row "game:$mine").mark == \"Not saved\" and $(row add).mark == \"\""
filed 'any(.games[]; .title == "Renamed")'
press Return
holds name "Renamed again"
to cancel
press Return
expect_page "cancelled" "$(row "game:$mine").mark == \"\""

# ------------------------------------------------------------------ removing

to "game:$other"
press Return
to remove
press Return
expect_page "asked" '.sub == "remove" and .focus == "keep" and .title == "Remove this game?"'
says note:ask "^This removes “Still odd” and its pictures from GameSnack. The game itself stays on your computer.$"
press Return
expect_page "kept" '.sub == "game" and .focus == "remove"'
filed "any(.games[]; .id == \"$other\")"
press Return
to remove
next=$(jq -r --arg id "$other" '.games | (map(.id) | index($id)) as $at | (.[$at + 1] // .[$at - 1]).id' "$games")
press Return
expect_page "removed" ".sub == \"\" and .status == \"Removed\" and .focus == \"game:$next\""
called "[\"remove\", \"$other\"]"
filed "any(.games[]; .id == \"$other\") | not"
shelved "any(.[]; .id == \"$other\") | not"

# ------------------------------------------------------------------ installed apps

to add
press Return
to apps
press Return
expect_page "the apps" '.sub == "apps" and .focus == "filter" and .title == "Installed apps"'
# Those of menus, by name.
expect_page "sorted" '[.rows[] | select(.id | startswith("app:")) | .label]
    == ["Alpha Racer", "Beta Quest", "Decoy", "Dotted Game"]'
no_windows "the apps"
placeholder filter "Type to search"
expect_page "what Enter does" '.hints.text | test("Enter Go to results")'
enter "puz"
expect_page "by what it is" '[.rows[].id] == ["filter", "app:beta"]'
chord ctrl a
press BackSpace
enter "no such thing"
says note:none "No app has that name"
chord ctrl a
press BackSpace
enter "dotted"
expect_page "one" '[.rows[].id] == ["filter", "app:org.example.desktop"]'
press Return
at app:org.example.desktop
press Return
expect_page "added" '.sub == "" and (.focus | startswith("game:")) and .status == "Added"'
called '["add", "--desktop", "org.example.desktop.desktop"]'
dotted=$(id_of "Dotted Game")
at "game:$dotted"
filed ".games[] | select(.id == \"$dotted\") | .command == [\"gio\", \"launch\", \"$apps/org.example.desktop.desktop\"]"

# By pad alone.
press Escape
closed
tap start
expect_page "the page" '$p != null'
wait_for "the keyboard" keyboard_there
tap rb rb rb
expect_page "your games" '.section == "games" and .focus == "add"'
tap a
expect_page "the form, on what a pad can do" '.sub == "game" and .focus == "apps"'
says note:keyboard "gamepad cannot enter text"
tap a
expect_page "the first app" '.sub == "apps" and .focus == "app:alpha"'
tap a
expect_page "added" '.sub == "" and .status == "Added"'
filed 'any(.games[]; .title == "Alpha Racer" and .command[0] == "gio")'
# Removing as well.
tap a
expect_page "a form" '.sub == "game" and .focus == "cancel"'
tap down a
expect_page "asked" '.sub == "remove"'
tap down a
expect_page "removed" '.sub == "" and .status == "Removed"'
filed 'any(.games[]; .title == "Alpha Racer") | not'
press Escape
closed

# ------------------------------------------------------------------ pictures of a game of a launcher

art() {
    printf '.art["steam:620"].%s' "$1"
}
open_page
section games
press Down Down
at pictures
press Return
expect_page "its pictures" '.sub == "pictures" and .focus == "cover"'
says note:intro "^Your own pictures for “Portal Two”. Enter the path.*With a gamepad you can only remove pictures.$"
says cover "^None of your own.$"
placeholder cover "Path of a picture"
expect_page "nothing to clear" '[.rows[].id] == ["note:intro", "cover", "hero", "logo", "save", "cancel"]'
expect_page "nothing to discard" "$(row cancel).label == \"Cancel\""
enter "$pics/one.png"
expect_page "something to discard" "$(row cancel).label == \"Discard changes\""
press Return
expect_page "saved" '.sub == "" and .focus == "pictures" and .status == "Saved"'
called "[\"art\", \"steam:620\", \"cover\", \"$pics/one.png\"]"
filed "$(art cover) | test(\"/artwork/manual/\")"
set_cover=$(jq -r "$(art cover)" "$games")
shelved "any(.[]; .id == \"steam:620\" and .cover == \"$set_cover\")"
press Return
says cover "^Your picture. Enter another path to replace it.$"
placeholder cover "Your picture is set"
expect_page "no mark" "$(row cover).mark == \"\""
expect_page "in words" "$(row clear:cover) | .label == \"Remove your cover\" and .action == \"Remove\"
    and .detail == \"The launcher's or a downloaded one is used again.\""
# Saved with the fields left as they are: nothing is run.
before=$(calls)
press Return
expect_page "back" '.sub == ""'
(($(calls) == before)) || die "an untouched picture field was sent"
filed "$(art cover) == \"$set_cover\""
press Return
# Nor is a field which was emptied: that removes nothing.
fill cover "x"
fill cover ""
press Return
expect_page "back" '.sub == ""'
(($(calls) == before)) || die "an emptied picture field was sent"
filed "$(art cover) == \"$set_cover\""
press Return
# Two at once, one run each.
before=$(calls)
fill hero "$pics/two.png"
fill logo "$pics/three.png"
press Return
expect_page "saved" '.sub == ""'
(($(calls) == before + 2)) || die "two pictures, $(($(calls) - before)) runs"
filed "($(art hero) | length > 0) and ($(art logo) | length > 0) and $(art cover) == \"$set_cover\""
press Return
to clear:cover
press Return
expect_page "removed, and still here" '.sub == "pictures" and .status == "Removed" and .focus == "hero"'
called '["art", "steam:620", "cover", "--clear"]'
filed "$(art cover) == null"
# The launcher's own again.
shelved "any(.[]; .id == \"steam:620\" and .cover == \"$pics/own.png\")"
expect_page "no longer set" '[.rows[].id] | index("clear:cover") == null'
to clear:hero
press Return
expect_page "removed" '.status == "Removed"'
called '["art", "steam:620", "hero", "--clear"]'
filed "$(art hero) == null"
press Escape
expect_page "back" '.sub == ""'
# And by pad.
press Return
at cover
tap down
expect_page "the pad" '.hints.text | test("B Back")'
to clear:logo
tap a
expect_page "removed by the pad" '.status == "Removed"'
filed '.art == {}'
# What is wrong is said there too.
fill cover "/etc/hostname"
press Return
at cover
says cover "Not a PNG"
press Escape
expect_page "kept" ".sub == \"\" and $(row pictures).mark == \"Not saved\""
press Return
holds cover "/etc/hostname"
to cancel
press Return
press Escape
closed

# An own game on the shelf has its form, not this.
debug select "$(debug view | grep -m1 '^{' | jq --arg id "$mine" '.ids | index($id)')" >/dev/null
# Its facts say who put it there.
debug view | grep -m1 '^{' | jq -e 'any(.categories[]?; .name == "Your games")' >/dev/null ||
    die "no category: $(debug view)"
# Navigation mode is still on, after the page.
wait_for "the keyboard" keyboard_there
press i
wait_for "the facts of an own game" own_facts
press Escape
expect_ui "the facts closed" '.details | not'
open_page
section games
expect_page "no row for it" '[.rows[].id] | index("pictures") == null'
says note:pictures "select it on the shelf"
press Escape
closed
debug select 0 >/dev/null

# ------------------------------------------------------------------ in the fields

marker=MaRkEr-of-a-command
opened_on_games
press Return
at name
# Undo in one field brings nothing back from another, though both are empty.
enter "abc"
chord ctrl a
press BackSpace
holds name ""
press Down
at command
chord ctrl z
enter "x"
holds command "x"
fill command ""
to name
enter "hello world"
press Home
press Right Right
expect_page "a caret" "$(row name).field.cursor == 2"
press End
expect_page "at the end" "$(row name).field.cursor == 11"
spare
wtype -k "$spare_key" -M shift -k Left -k Left -k Left -k Left -k Left -m shift
expect_page "selected" "$(row name).field.selected == 5"
chord ctrl c
press Down
at command
chord ctrl v
holds command "world"
chord ctrl a
chord ctrl x
holds command ""
chord ctrl v
chord ctrl v
holds command "worldworld"
press Up
at name
holds name "hello world"
spare
wtype -k "$spare_key" -M shift -k Tab -m shift
expect_page "up from the first field" '.focus == "apps"'
press Tab
at name
# A click focuses a field, and the keys go there.
click "$(row command).field.box"
at command
wait_for "the keyboard" keyboard_there
chord ctrl a
enter "$marker"
holds command "$marker"
click "$(row name).field.box"
at name
wait_for "the keyboard" keyboard_there
press End
enter "!"
holds name "hello world!"
# A pointer which moves does not take the focus from a field.
rect "$(row logo).field.box"
pointer move $((x + 30)) $((y + 10))
pointer move $((x + 50)) $((y + 10))
sleep 0.2
at name
# Nothing typed is in the log or said to anyone who asks.
for reply in "$("$cli" status)" "$(debug ui)" "$(debug view)" "$(debug report)"; do
    [[ $reply != *"$marker"* ]] || die "a field is given out: $reply"
done
! grep -qF -- "$marker" "$log" || die "a field is in the log"
to cancel
press Return

# The key is masked, and cannot be copied out.
key=SeCrEtKeY0123456789abcdef
printf 'sentinel' | wl-copy --foreground >/dev/null 2>&1 &
pids+=("$!")
wait_for "the clipboard" clipboard_is sentinel
press Escape
closed
open_page
section artwork
press Down
to key
press Return
expect_page "the key" '.sub == "key" and .focus == "field"'
enter "$key"
expect_page "dots" "$(row field).field | .length == ${#key} and (.shown | test(\"^•+\$\")) and (has(\"text\") | not)"
chord ctrl a
chord ctrl c
chord ctrl x
sleep 0.3
clipboard_is sentinel || die "the key was copied: $(timeout 5 wl-paste)"
expect_page "nothing cut" "$(row field).field.length == ${#key}"
for reply in "$(page)" "$("$cli" status)" "$(debug ui)"; do
    [[ $reply != *"$key"* ]] || die "the key is given out: $reply"
done
press Escape
section games
press Down
press Return
at name
# Neither the key nor, by Undo, anything typed before is in another field.
expect_page "an empty field" "$(row name).field.text == \"\""
chord ctrl z
sleep 0.2
holds name ""
press Escape Escape
closed
! grep -qF -- "$key" "$log" "$FAKE_DIR/calls" || die "the key got out"
! grep -qF -- "$marker" "$log" || die "a field is in the log"
no_windows "at the end"
press Escape
# The shelf may still name a picture which manual.sh has just removed, until
# the scan is over.
log_clean "Cannot open: file://$XDG_DATA_HOME/gamesnack/artwork/manual/"
stop
! pgrep -f "$work/manual.sh" >/dev/null || die "a helper is left"

# ------------------------------------------------------------------ at rest

: >"$log"
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
idle() {
    local frames_before
    # Qt draws once more, some 4 s after a surface which takes the keys was first
    # mapped, and the scan at the start writes the library.
    sleep 5
    frames_before=$(frames)
    sleep 4
    (($(frames) == frames_before)) || die "$1: $(($(frames) - frames_before)) frames were drawn"
}
opened_on_games
(($(frames) > 0)) || die "no frames were counted at all"
idle "the list"
press Return
enter "abc"
idle "a form, left alone"
press Escape Escape
stop

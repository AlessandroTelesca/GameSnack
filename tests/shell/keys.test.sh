#!/usr/bin/env bash
# The keys of navigation mode in each of its states, what is typed into the
# search field, and every way out from every state, inside a nested niri. Exit
# code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
# Long enough to be seen on a busy machine.
export GAMESNACK_LAUNCH_WAIT_MS=3000 GAMESNACK_UNDO_MS=6000
library=$XDG_CACHE_HOME/gamesnack/library.json

# game ID TITLE LASTPLAYED
game() {
    jq -nc --arg id "$1" --arg title "$2" --argjson last "$3" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $last, launch: ["true"]}'
}

{
    game steam:fish "Fish and Ink" 900
    game steam:uber "Über den Wolken" 800
    game lutris:cafe "Café Noir" 700
    game heroic:street "Straße der Öfen" 600
    game steam:hut "The Hut" 500
    game manual:iron "Iron Fields" 400
    game lutris:ice "Ice Harbor" 300
    game steam:moss "Moss" 200
} | jq -cs . >"$library"

all='["steam:fish","steam:uber","lutris:cafe","heroic:street","steam:hut","manual:iron","lutris:ice","steam:moss"]'

# pick ID: by id, as launches change the order of the games.
pick() {
    local index
    index=$(debug view | grep -m1 '^{' | jq --arg id "$1" '.ids | index($id)')
    [[ $index == [0-9]* ]] || die "$1 is not listed: $(debug view)"
    debug select "$index" >/dev/null
    expect_view "picked $1" ".selectedId == \"$1\""
}

# selected DESCRIPTION ID
selected() {
    expect_view "$1" ".selectedId == \"$2\""
}

# searches DESCRIPTION TEXT JSON-ARRAY: what is in the field and what is found.
searches() {
    expect_view "$1" ".search == \"$2\" and .ids == $3"
}

# closed: navigation mode is over and nothing is left open.
closed() {
    nav_ended "$1"
    expect_ui "after $1" '(.nav | not) and (.searching | not) and (.details | not) and .search == ""'
}

reset() {
    debug setSearch "" >/dev/null
    debug setCategory all >/dev/null
    expect_view "reset" ".ids == $all and .search == \"\""
    pick steam:fish
}

# Both restored by every run of the matrix below.
launch_over() {
    expect_ui "the end of a launch" '.launching == "" and .search == ""'
}

start
wait_for "the surface" surface_up
expect_view "the library" ".ids == $all"
start_probe
expect_ui "at rest" '(.nav | not) and (.searching | not) and (.details | not)'

# Moving.
nav_on
press Right
selected "Right" steam:uber
press Left Left
selected "Left stops at the first" steam:fish
press End
selected "End" steam:moss
press Right
selected "Right stops at the last" steam:moss
press Home
selected "Home" steam:fish
page=$(debug ui | grep -m1 '^{' | jq .pageSize)
((page >= 1 && page <= 5)) || die "a page of $page"
press Next
expect_view "Page Down" ".selected == $((page < 7 ? page : 7))"
press Prior
selected "Page Up" steam:fish
chord shift Right
selected "Shift+Right outside Favorites" steam:uber
chord shift Left
selected "Shift+Left outside Favorites" steam:fish

# Categories: up and down, round both ends.
press Down
expect_view "Down" '.category == "recent"'
press Up
expect_view "Up" '.category == "all"'
press Up
expect_view "Up, round" '.category == "source:manual"'
press Down
expect_view "Down, round" '.category == "all"'

# Favorites, their own order.
for id in steam:fish steam:uber lutris:cafe; do
    pick "$id"
    press f
    expect_view "F on $id" ".favorites | index(\"$id\") != null"
done
press f
expect_view "F again" '.favorites == ["steam:fish","steam:uber"]'
press f
expect_view "F once more" '.favorites == ["steam:fish","steam:uber","lutris:cafe"]'
press Down
expect_view "to Favorites" '.category == "favorites" and .ids == ["steam:fish","steam:uber","lutris:cafe"]'
pick lutris:cafe
chord shift Left
expect_view "Shift+Left moves" '.ids == ["steam:fish","lutris:cafe","steam:uber"] and .selectedId == "lutris:cafe"'
chord shift Right
expect_view "Shift+Right moves" '.ids == ["steam:fish","steam:uber","lutris:cafe"] and .selectedId == "lutris:cafe"'
chord shift Left
press Left
selected "plain Left does not move the game" steam:fish
expect_view "the order" '.ids == ["steam:fish","lutris:cafe","steam:uber"]'
press Up
expect_view "back to All" '.category == "all"'

# Keys with other modifiers are not commands.
pick steam:hut
chord alt f
press x
pick steam:hut
expect_view "no favorite by Alt+F" '.favorites | index("steam:hut") == null'

# Details, and hiding from there only.
press h
press i
expect_ui "I opens" '.details and .nav'
pick steam:hut
press h
expect_view "H hides" '.hidden == ["steam:hut"] and .selectedId == "manual:iron"'
expect_ui "the panel stays for the next one" '.details and .undoable == ["steam:hut"]'
press h
expect_view "H again" '.hidden == ["steam:hut","manual:iron"]'
press u
expect_view "U brings back" '.hidden == ["steam:hut"] and .selectedId == "manual:iron"'
chord ctrl z
expect_view "Ctrl+Z brings back" '.hidden == [] and .selectedId == "steam:hut"'
expect_ui "nothing left to undo" '.undoable == []'
press u
press i
expect_ui "I closes" '(.details | not) and .nav'
press h
press i
expect_ui "open again" '.details'
expect_view "H did nothing while closed" '.hidden == []'
press Escape
expect_ui "Escape closes the details first" '(.details | not) and .nav'
press Escape
closed escape
types a

# The offer to undo ends by itself.
nav_on
pick steam:moss
press i h
expect_ui "hidden" '.undoable == ["steam:moss"]'
expect_ui "the offer is over" '.undoable == []'
press u
expect_view "and stays hidden" '.hidden == ["steam:moss"]'
debug setHidden steam:moss false >/dev/null
press Escape Escape
closed escape

# The search field: letters which are commands elsewhere are text.
nav_on
reset
favorites=$(debug view | grep -m1 '^{' | jq -c .favorites)
press slash
expect_ui "/ opens the field" '.searching and .nav and .search == "" and .cursor == 0'
searches "nothing typed, nothing filtered" "" "$all"
enter "fi"
searches "f and i are text" "fi" '["steam:fish","manual:iron"]'
enter "hu"
searches "so are h and u" "fihu" '[]'
debug report | grep -m1 '^{' | jq -e '.empty and .count == 0 and .bar.field.typing' >/dev/null ||
    die "nothing found: $(debug report)"
expect_view "no command ran" ".favorites == $favorites and .hidden == []"
expect_ui "no panel" '(.details | not)'

# Editing: Backspace, the cursor, Ctrl+A, Ctrl+Backspace, Delete.
press BackSpace BackSpace
searches "Backspace" "fi" '["steam:fish","manual:iron"]'
press BackSpace BackSpace BackSpace
searches "Backspace on nothing" "" "$all"
expect_ui "the field stays" '.searching'
enter "fsh"
press Left Left
expect_ui "the cursor" '.cursor == 1'
enter "i"
searches "typed in the middle" "fish" '["steam:fish"]'
press Home
expect_ui "Home" '.cursor == 0'
press End
expect_ui "End" '.cursor == 4'
chord ctrl a
enter "moss"
searches "Ctrl+A, then over it" "moss" '["steam:moss"]'
press Home Delete
searches "Delete" "oss" '["steam:moss"]'
chord ctrl a
press BackSpace
enter "iron fie"
chord ctrl BackSpace
searches "Ctrl+Backspace takes a word" "iron " '["manual:iron"]'
press Tab
searches "Tab is not typed" "iron " '["manual:iron"]'
chord ctrl a
press BackSpace

# Umlauts, Shift, dead keys.
enter "über"
searches "an umlaut" "über" '["steam:uber"]'
chord ctrl a
enter "Straße Ö"
searches "capitals and sharp s" "Straße Ö" '["heroic:street"]'
chord ctrl a
spare
wtype -k "$spare_key" -M shift Ü -m shift
searches "Shift held" "Ü" '["steam:uber","steam:hut"]'
chord ctrl a
enter "caf"
spare
wtype -k "$spare_key" -k dead_acute -k e
searches "an accent by dead key" "café" '["lutris:cafe"]'
chord ctrl a
spare
wtype -k "$spare_key" -k dead_diaeresis -k o
searches "an umlaut by dead key" "ö" \
    '["steam:uber","lutris:cafe","heroic:street","manual:iron","lutris:ice","steam:moss"]'

# Up and Down choose among the results, and lose nothing.
chord ctrl a
enter "i"
expect_view "results for i" '.ids == ["steam:fish","manual:iron","lutris:ice","lutris:cafe"] or (.ids | length) > 2'
results=$(debug view | grep -m1 '^{' | jq -c .ids)
pick "$(jq -r '.[0]' <<<"$results")"
press Down
selected "Down" "$(jq -r '.[1]' <<<"$results")"
press Down Up
selected "Down and Up" "$(jq -r '.[1]' <<<"$results")"
press Up Up
selected "Up stops at the first" "$(jq -r '.[0]' <<<"$results")"
searches "the text is as it was" "i" "$results"
expect_ui "still typing" '.searching'

# Enter keeps the results, a second one plays.
press Return
expect_ui "Enter leaves the field" '(.searching | not) and .nav and .search == "i"'
(($(lines "$log" "gamesnack: activate ") == 0)) || die "the first Enter activated"
press Right
selected "Right in the results" "$(jq -r '.[1]' <<<"$results")"
press f
expect_view "F in the results" ".favorites != $favorites"
press f
press i
expect_ui "details in the results" '.details'
press slash
expect_ui "/ again, with the text and the panel" '.searching and .details and .search == "i" and .cursor == 1'
enter "ro"
searches "typing on" "iro" '["manual:iron"]'

# Escape: the field, then the panel, then the mode.
press Escape
expect_ui "Escape clears the search" '(.searching | not) and .search == "" and .details and .nav'
searches "all again" "" "$all"
selected "the same game" manual:iron
press Escape
expect_ui "then the panel" '(.details | not) and .nav'
press Escape
closed escape
types b

# Ctrl+F opens the field as "/" does, and is no F.
nav_on
reset
pick steam:hut
favorites=$(debug view | grep -m1 '^{' | jq -c .favorites)
chord ctrl f
expect_ui "Ctrl+F opens the field" '.searching and .nav and .search == "" and .cursor == 0'
selected "on the same game" steam:hut
# In the open field it does nothing: no "f", and text and cursor stay.
chord ctrl f
enter "mss"
press Left Left
chord ctrl f
enter "o"
searches "Ctrl+F in the field" "moss" '["steam:moss"]'
expect_ui "the cursor after Ctrl+F" '.searching and .cursor == 2'
expect_view "no favorite by Ctrl+F" ".favorites == $favorites"
# From the results it opens the field again, with the text.
press Return
expect_ui "the results" '(.searching | not) and .search == "moss"'
chord ctrl f
expect_ui "Ctrl+F again, with the text" '.searching and .search == "moss" and .cursor == 4'
expect_view "still no favorite" ".favorites == $favorites"
press Escape Escape
closed escape
# "/" is shifted on many layouts, a German one among them.
nav_on
chord shift slash
expect_ui "Shift and / open the field" '.searching and .nav and .search == ""'
press Escape Escape
closed escape

# An empty field is closed by one Escape.
nav_on
press slash Escape
expect_ui "empty field closed" '(.searching | not) and .nav'
press Escape
closed escape
# And by Enter.
nav_on
press slash Return
expect_ui "Enter on an empty field" '(.searching | not) and .nav'
(($(lines "$log" "gamesnack: activate ") == 0)) || die "Enter on an empty field activated"

# Results without the field: the panel first, then the search, then the mode.
press slash
enter "moss"
press Return i Escape
expect_ui "the panel first" '(.details | not) and .search == "moss" and .nav'
press Escape
expect_ui "then the results" '.search == "" and .nav'
press slash
enter "moss"
press Return Down
expect_view "Down ends the results" '.search == "" and .category == "favorites"'
press Up Escape
closed escape
# No matches: Enter does nothing.
nav_on
press slash
enter "zzzz"
press Return Return
sleep 0.3
expect_ui "no matches" '.nav and .search == "zzzz"'
(($(lines "$log" "gamesnack: activate ") == 0)) || die "activated with no matches"
press Escape Escape
closed escape
types c

# A held key stops at what it was pressed for.
hold() {
    spare
    wtype -k "$spare_key" -P "$1" -s 1200 -p "$1"
}
nav_on
reset
press slash
enter "moss"
hold Escape
expect_ui "a held Escape" '(.searching | not) and .search == "" and .nav'
press slash
enter "moss"
hold Return
expect_ui "a held Enter" '(.searching | not) and .nav'
(($(lines "$log" "gamesnack: activate ") == 0)) || die "a held Enter activated"
press Escape Escape
closed escape

# Nothing is lost and nothing gets through where one state turns into another.
nav_on
spare
wtype -k "$spare_key" -k slash -- "moss"
searches "typed at once after /" "moss" '["steam:moss"]'
spare
wtype -k "$spare_key" -k Escape -- "i"
expect_ui "a command at once after Escape" '.details and .search == ""'
press Escape Escape
closed escape
types d

# Every way out, from every state.
enter_state() {
    nav_on
    reset
    case $1 in
        plain) ;;
        details)
            press i
            expect_ui "$1" '.details'
            ;;
        field)
            press i slash
            enter "i"
            expect_ui "$1" '.details and .searching and .search == "i"'
            ;;
        empty)
            press slash
            expect_ui "$1" '.searching and .search == ""'
            ;;
        results)
            press slash
            enter "i"
            press Return
            expect_ui "$1" '(.searching | not) and .search == "i"'
            ;;
    esac
}
states="plain details field empty results"

for from in $states; do
    enter_state "$from"
    expect 0 "" nav off
    closed command
    types "off-$from"
done

# Escape, one thing at a time.
declare -A escapes=([plain]=1 [details]=2 [field]=3 [empty]=2 [results]=2)
for from in $states; do
    enter_state "$from"
    for ((i = 1; i < escapes[$from]; i++)); do
        press Escape
        expect_ui "Escape $i from $from" '.nav'
    done
    press Escape
    closed escape
done
types e

# A launch: with Enter, or by the pointer's way.
declare -A enters=([plain]=1 [details]=1 [field]=2 [empty]=2 [results]=1)
for from in $states; do
    seen=$(lines "$log" "gamesnack: activate ")
    enter_state "$from"
    for ((i = 0; i < enters[$from]; i++)); do
        press Return
    done
    nav_ended activated
    (($(lines "$log" "gamesnack: activate ") == seen + 1)) || die "$from: not activated once"
    expect_ui "after a launch from $from" '(.searching | not) and (.details | not)'
    # The results stay as they are while the game is on its way.
    case $from in
        field | results) expect_ui "results kept" '.search == "i" and .launching != ""' ;;
    esac
    launch_over
done
types g

# A window opens.
stop_probe
for from in $states; do
    enter_state "$from"
    start_probe
    closed "focus lost"
    types "window-$from"
    stop_probe
done
start_probe

# Another workspace.
for from in $states; do
    enter_state "$from"
    niri msg action focus-workspace-down
    closed "focus lost"
    niri msg action focus-workspace-up
    wait_for "the window to have the focus" probe_focused
done
types h

# The configured output goes, or is changed in the settings.
for from in $states; do
    enter_state "$from"
    printf '{"output":"NOPE-1","autoNavigation":false}\n' >"$settings"
    nav_ended "output gone"
    # The debug interface goes with the surface.
    wait_for "the search to end" status_is '.search == ""'
    printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
    wait_for "the surface" surface_up
    expect_ui "after the output came back" '(.searching | not) and (.details | not)'
done
types j
no_windows "after all ways out"

# Favorites outlive a restart, and so does what is hidden.
debug setHidden steam:moss true >/dev/null
sleep 0.5
stop
start
wait_for "the surface" surface_up
expect_view "kept" '.favorites == ["steam:fish","steam:uber","lutris:cafe"] and .hidden == ["steam:moss"]'
expect_ui "nothing to undo after a restart" '.undoable == [] and (.details | not)'
debug setHidden steam:moss false >/dev/null
stop_probe
log_clean
stop

# Automatic mode, on an empty desktop: the field works there too.
printf '{"output":"winit"}\n' >"$settings"
start
wait_for "the surface" surface_up
wait_for "automatic mode" status_is '.nav'
wait_for "its keyboard" logged "nav has the keyboard"
press slash
enter "über"
expect_view "typing in automatic mode" '.search == "über"'
# A window ends it from the field.
start_probe
closed "desktop left"
types k
stop_probe
wait_for "automatic mode again" status_is '.nav'
expect_ui "nothing left over" '(.searching | not) and .search == ""'
press slash
expect_ui "the field" '.searching'
press Escape Escape
closed escape
log_clean
stop

# Another output gets the focus, as told by a fake niri.
mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
if [[ $* == "msg --json event-stream" ]]; then
    exec tail -n +1 -s 0.05 -f "$FAKE_DIR/events"
fi
[[ $* != "msg --json focused-output" ]] || echo '{"name":"winit"}'
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake
events=$work/fake/events
initial() {
    printf '{"WorkspacesChanged":{"workspaces":[{"id":1,"output":"winit","is_active":true,"is_focused":true},{"id":2,"output":"OTHER-1","is_active":true,"is_focused":false}]}}\n' >"$events"
    echo '{"WindowsChanged":{"windows":[]}}' >>"$events"
}
initial
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
app_path=$work/fake:$PATH
start
wait_for "the surface" surface_up
for from in $states; do
    enter_state "$from"
    echo '{"WorkspaceActivated":{"id":2,"focused":true}}' >>"$events"
    closed "focus lost"
    echo '{"WorkspaceActivated":{"id":1,"focused":true}}' >>"$events"
done
log_clean
stop

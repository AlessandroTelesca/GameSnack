#!/usr/bin/env bash
# The settings page, inside a nested niri: every way to it and out of it, every
# setting changed by keys, pointer and pad, hidden games, the key for
# SteamGridDB, a file which cannot be written, another monitor on trial, and that
# nothing happens on the shelf meanwhile. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype wl-copy gcc wayland-scanner pkg-config"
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
key=SeCrEtKeY0123456789abcdef
pasted=PaStEd-Key_9876543210.abcdefghijklmnopqrstuvwxyz

# Two more monitors to choose from: one drawn on the only output of the nested
# niri, and one which shows nothing.
export GAMESNACK_TEST_OUTPUTS="TWIN-1=winit,GONE-1="
export GAMESNACK_MONITOR_TRIAL_MS=5000

# Stands in for settings.sh: notes how it was called, then does what the mode
# says.
export FAKE_DIR=$work/fake REAL_SETTINGS=$root/backend/settings.sh
export GAMESNACK_SETTINGS_SCRIPT=$work/settings.sh
mkdir "$FAKE_DIR"
cat >"$GAMESNACK_SETTINGS_SCRIPT" <<'EOF'
printf '%s\n' "${@: -1}" >>"$FAKE_DIR/calls"
{ tr '\0' ' ' <"/proc/$$/cmdline"; echo; } >>"$FAKE_DIR/cmdlines"
mode=$(<"$FAKE_DIR/mode")
[[ ${@: -1} == set ]] || mode=real
case $mode in
    real) exec bash "$REAL_SETTINGS" "$@" ;;
    refuse)
        cat >/dev/null
        echo '{"ok":false,"warnings":[],"error":{"status":1,"message":"the disk is made of cheese","key":""}}'
        exit 1
        ;;
esac
EOF
echo real >"$FAKE_DIR/mode"
: >"$FAKE_DIR/calls"

# niri as it is, but for the focus, which the stand-in keeps track of.
export REAL_NIRI
REAL_NIRI=$(command -v niri)
cat >"$FAKE_DIR/niri" <<'EOF'
#!/usr/bin/env bash
case $* in
    "msg --json focused-output")
        printf '{"name":"%s"}\n' "$(cat "$FAKE_DIR/focused")"
        ;;
    "msg action focus-monitor "*)
        printf '%s\n' "${@: -1}" >"$FAKE_DIR/focused"
        printf '%s\n' "${@: -1}" >>"$FAKE_DIR/moves"
        ;;
    *) exec "$REAL_NIRI" "$@" ;;
esac
EOF
chmod +x "$FAKE_DIR/niri"
echo winit >"$FAKE_DIR/focused"
: >"$FAKE_DIR/moves"
app_path=$FAKE_DIR:$PATH

# A pad which presses what is written into a fifo.
mkfifo "$FAKE_DIR/pad.fifo"
exec 8<>"$FAKE_DIR/pad.fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'EOF'
#!/usr/bin/env bash
exec 3<>"$FAKE_DIR/pad.fifo"
while IFS= read -r -t 0.05 -u 3 _; do :; done
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do printf '%s\n' "$line"; done
EOF
chmod +x "$GAMESNACK_PAD"

library=$XDG_CACHE_HOME/gamesnack/library.json
# game ID TITLE LAST
game() {
    jq -nc --arg id "$1" --arg title "$2" --argjson last "$3" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $last, playtimeMin: 0,
          cover: "", hero: "", logo: "", launch: ["true"]}'
}
{
    game steam:one "Anchor Point" 900
    game steam:two "Boulder" 800
    game heroic:three "Cobalt Road" 700
    game lutris:four "Dune Orchard" 600
    game manual:five "Echo Gate" 500
    game manual:six "Fjord" 400
    for n in {10..39}; do
        game "steam:$n" "Hidden Game $n" 0
    done
} | jq -cs . >"$library"
mkdir -p "${state%/*}"
jq -nc '{hidden: ([range(10; 40) | "steam:\(.)"])}' >"$state"

# ------------------------------------------------------------------ helpers

output_size() {
    niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"'
}

# The size is asked for each time: the parent compositor may resize the nested
# window while the test runs.
pointer() {
    local width height
    read -r width height < <(output_size)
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
        ((SECONDS < deadline)) || die "$1: $(page) $(debug ui)"
        sleep 0.02
    done
}

opened() {
    expect_page "${1:-the page}" '$p != null'
    status_is '.nav and .settings' || die "the page without navigation mode: $("$cli" status)"
}

closed() {
    expect_page "${1:-no page}" '$p == null'
    status_is '.settings | not' || die "still said to be open"
}

# The page is up and the keys are GameSnack's.
keys_there() {
    wait_for "the keyboard" keyboard_there
}
keyboard_there() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.keyboard' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

open_page() {
    "$cli" settings || die "gamesnack settings failed"
    opened
    keys_there
}

close_page() {
    press Escape
    closed
}

row() {
    printf '(.rows[] | select(.id == "%s"))' "$1"
}

focused() {
    page | jq -r .focus
}

# at ID: the focus is there.
at() {
    expect_page "the focus on $1" ".focus == \"$1\""
}

# to ID: by the keys, from the top of the section. Each key is waited for, or a
# late one would move the focus on again.
to() {
    local try now
    press Home
    expect_page "Home" '.focus == ([.rows[] | select(.kind != "note")][0].id)'
    for try in {1..45}; do
        now=$(focused)
        [[ $now != "$1" ]] || return 0
        press Down
        expect_page "a row down" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

# tabs_to SECTION: by the keys, from the list.
tabs_to() {
    local try now
    press Home
    press Up
    at @tabs
    for try in {1..6}; do
        now=$(page | jq -r .section)
        [[ $now != "$1" ]] || break
        press Right
        expect_page "a section on" ".section != \"$now\""
    done
    expect_page "section $1" ".section == \"$1\""
}

# The settings file once it says so.
filed() {
    local deadline=$((SECONDS + 10))
    until jq -e "$1" "$settings" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || die "not in the file: $1: $(cat "$settings") $(page)"
        sleep 0.02
    done
}

got() {
    local reply
    reply=$(qs ipc --path "$root/shell" call gamesnack-settings get 2>/dev/null) &&
        jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

expect_got() {
    local deadline=$((SECONDS + 10))
    until got "$2"; do
        ((SECONDS < deadline)) || die "$1: $(qs ipc --path "$root/shell" call gamesnack-settings get)"
        sleep 0.02
    done
}

report() {
    debug report | grep -m1 '^{'
}

shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.02
    done
}

# rect JQ-PATH: of the page; sets x, y, w, h.
rect() {
    read -r x y w h < <(page | jq -r "$1 | \"\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)\"")
    [[ $h == [0-9]* ]] || die "no $1: $(page)"
}

click() {
    click_at "$1" 0.5
}

# click_at JQ-PATH FRACTION: that far along it. Measured again if the output is
# resized, or the thing still moves, meanwhile.
click_at() {
    local size first try
    for try in {1..20}; do
        size=$(output_size)
        rect "$1"
        first="$x $y $w $h"
        rect "$1"
        [[ "$x $y $w $h" != "$first" || $(output_size) != "$size" ]] || break
    done
    pointer move "$(jq -n "$x + $w * $2 | floor")" $((y + h / 2)) click
}

# The gear of the shelf, measured each time.
click_gear() {
    local gx gy
    read -r gx gy < <(report | jq -r '.settings | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
    pointer move "$gx" "$gy" click
}

seen() {
    debug pad | grep -m1 '^{' | jq .seen
}

# deliver LINE...: pad lines, and waits until GameSnack has read them.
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

# Everything of the shelf that a key or a button could change.
shelf() {
    printf '%s %s %s\n' \
        "$(debug view | grep -m1 '^{' | jq -c '{category, search, selectedId, favorites, hidden}')" \
        "$(debug ui | grep -m1 '^{' | jq -c '{searching, details, undoable, launching}')" \
        "$(lines "$log" "gamesnack: activate ")"
}

writes() {
    grep -cx set "$FAKE_DIR/calls" || true
}

# ------------------------------------------------------------------ ways in and out

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up
start
wait_for "the surface" surface_up
expect_shown "the games" '.count == 6 and .settings != null'
closed "closed at the start"

# The command, at rest: navigation mode comes with it.
open_page
key_surface_up || die "no key surface"
expect_page "the first section" '.section == "display" and .focus == "monitor" and .sub == ""'
close_page
status_is '.nav' || die "closing the page ended navigation mode"
press Escape
nav_ended escape

# Keys.
nav_on
press s
opened "S"
close_page
chord ctrl comma
opened "Ctrl+,"
chord ctrl comma
closed "Ctrl+, again"
status_is '.nav' || die "Ctrl+, ended navigation mode"

# The pad: Start opens and closes, B closes.
wait_for "the pad" keyboard_there
tap start
opened "Start"
tap start
closed "Start again"
tap start
opened
tap b
closed "B"
status_is '.nav' || die "B on the page ended navigation mode"
press Escape
nav_ended escape
# Outside navigation mode Start brings both.
deliver "press start" "release start"
opened "Start at rest"
keys_there
tap b
closed
press Escape
nav_ended escape

# The gear, at rest and in navigation mode; the sign which closes.
click_gear
opened "the gear"
keys_there
click .close
closed "the sign"
status_is '.nav' || die "the sign ended navigation mode"
click_gear
opened "the gear in navigation mode"
keys_there
close_page

# What was open on the shelf is there again, and the selection with it.
debug select 2 >/dev/null
press i
expect_ui "the facts" '.details'
before=$(shelf)
press s
opened
expect_shown "the facts and the hints give way" '.details == null and .hints == null and (.cards | all(.ring == null))'
close_page
[[ $(shelf) == "$before" ]] || die "not as before: $(shelf), was $before"
expect_shown "the facts again" '.details != null and .hints != null'
press Escape
press slash
enter "o"
expect_ui "the field" '.searching and .search == "o"'
chord ctrl comma
opened "from the field"
before=$(shelf)
close_page
[[ $(shelf) == "$before" ]] || die "not as before: $(shelf), was $before"
enter "a"
expect_ui "typing goes on" '.searching and .search == "oa"'
press Escape Escape
nav_ended escape

# Losing the keyboard leaves the page (more of that in stay.test.sh); "nav off"
# closes it.
open_page
start_probe
nav_ended "focus lost"
expect_page "a window" '$p != null and .hints.text == "Click to continue"'
types a
stop_probe
open_page
pointer move 40 40 click
nav_ended "focus lost"
expect_page "a click elsewhere" '$p != null'
open_page
expect 0 "" nav off
nav_ended command
closed "nav off"

# ------------------------------------------------------------------ nothing on the shelf

debug select 1 >/dev/null
nav_on
press i
expect_ui "the facts" '.details'
before=$(shelf)
press s
opened
press Up
at @tabs
press f i h u slash x q space
chord ctrl z
# Neither is Ctrl+F, which opens the search on the shelf.
chord ctrl f
press Home End Prior Next Left Right Left Right
spare
wtype -k "$spare_key" -M shift -k Right -k Left -m shift
# On a row, too, where Enter has nothing to do.
tabs_to display
to cardSize
press Return f h slash u
tap x y y
press Up Up
tap lb rb lb rb y x
sleep 0.5
opened "still open"
[[ $(shelf) == "$before" ]] || die "something happened on the shelf: $(shelf), was $before"
(($(lines "$log" "gamesnack: activate ") == 0)) || die "a game was started"
close_page
press Escape Escape
nav_ended escape

# ------------------------------------------------------------------ each setting, by keys

open_page
# The design, a choice, "DMS" first and the default: the arrows step it and the
# ends hold, Enter goes round.
expect_look() {
    local deadline=$((SECONDS + 10)) reply
    until reply=$(qs ipc --path "$root/shell" call gamesnack-settings look 2>/dev/null) &&
        jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null; do
        ((SECONDS < deadline)) || die "the look: $reply"
        sleep 0.02
    done
}
dms_drawn() {
    expect_got "in effect" '.design == "dms" and .theme.design == "dms"'
    expect_look '.design == "dms" and .accent == "#d0bcff"'
}
classic_drawn() {
    expect_got "in effect" '.design == "classic" and .theme.design == "classic"'
    expect_look '.design == "classic" and .accent == "#f2b25c"'
}
to design
expect_page "the choices" "$(row design).value == \"dms\" and $(row design).reset == null
    and [$(row design).choices[] | .label] == [\"DMS\", \"Classic\", \"Modern\"]"
dms_drawn
press Right
filed '.design == "classic"'
classic_drawn
expect_page "marked" "[$(row design).choices[] | .marked] == [false, true, false]"
press Right
filed '.design == "modern"'
expect_got "modern in effect" '.theme.design == "modern"'
expect_page "modern marked" "[$(row design).choices[] | .marked] == [false, false, true]"
# The end holds.
press Right
press Left
filed '.design == "classic"'
press Left
filed '(.design // "dms") == "dms"'
dms_drawn
press Return
filed '.design == "classic"'
press Return
filed '.design == "modern"'
press Return
filed '(.design // "dms") == "dms"'
press Return
filed '.design == "classic"'
press Delete
filed 'has("design") | not'
dms_drawn
# And by the mouse, on the choices themselves.
click "$(row design).choices[1].rect"
filed '.design == "classic"'
classic_drawn
click "$(row design).choices[0].rect"
filed '(.design // "dms") == "dms"'
dms_drawn
click "$(row design).choices[1].rect"
filed '.design == "classic"'
expect_page "the Reset chip" "$(row design).reset != null"
click "$(row design).reset"
filed 'has("design") | not'
dms_drawn
keys_there

# To classic and back to dms by the page, each kept over a restart, and drawn so
# from the first frame.
for step in 'Right classic #f2b25c' 'Left dms #d0bcff'; do
    read -r arrow design_name accent <<<"$step"
    press "$arrow"
    filed ".design == \"$design_name\""
    "${design_name}_drawn"
    close_page
    stop
    start
    wait_for "the surface" surface_up
    expect_shown "the games" '.count == 6 and .settings != null'
    [[ $(debug looks | grep -m1 '^\[') == "[\"$design_name $accent\"]" ]] ||
        die "after a restart drawn with $(debug looks), not $design_name alone"
    open_page
    to design
    expect_page "kept" "$(row design).value == \"$design_name\""
done
press Right
filed '.design == "classic"'
press Delete
filed 'has("design") | not'

plain=$(report | jq '.cards[-1].hit.w')
to cardSize
press Right
filed '.cardSize == 1.05'
press Right
filed '.cardSize == 1.1'
expect_shown "larger covers" ".cards[-1].hit.w > $plain"
expect_page "it says so" "$(row cardSize).value == \"110%\" and $(row cardSize).reset != null and .status == \"Saved\""
press Left Left Left
filed '.cardSize == 0.95'
press Delete
filed 'has("cardSize") | not'
expect_shown "as before" ".cards[-1].hit.w == $plain"
expect_page "no way back to where it is" "$(row cardSize).reset == null"
# The ends hold.
for _ in {1..12}; do press Right; done
filed '.cardSize == 1.5'
press BackSpace
filed 'has("cardSize") | not'
expect_page "the message goes" '.status == ""'

# The light is for "modern" alone, and says so otherwise.
to light
expect_page "not in this design" "($(row light).enabled | not) and ($(row light).detail | test(\"Modern\"))
    and [$(row light).choices[] | .label] == [\"Circle\", \"Pulse\", \"Breathe\", \"Still\"]"
press Right Return
to design
press Right Right
filed '.design == "modern"'
at design
press Down
at light
expect_page "in modern" "$(row light).enabled and $(row light).value == \"circle\" and $(row light).reset == null"
press Right
filed '.light == "pulse"'
press Right
filed '.light == "breathe"'
press Return
filed '.light == "still"'
press Right
expect_page "the end holds" "$(row light).value == \"still\""
press Return
filed '(.light // "circle") == "circle"'
press Right
filed '.light == "pulse"'
press Delete
filed 'has("light") | not'
press Up
at design
press Delete
filed 'has("design") | not'

# The selected cover follows the others until it has a size of its own, which
# Reset takes away again.
to cardSize
press Right
filed '.cardSize == 1.05 and (has("selectedSize") | not)'
expect_page "it follows" "$(row selectedSize).value == \"105%\" and $(row selectedSize).reset == null"
press Down
at selectedSize
press Right
filed '.cardSize == 1.05 and .selectedSize == 1.1'
expect_page "its own" "$(row selectedSize).value == \"110%\" and $(row cardSize).value == \"105%\"
    and $(row selectedSize).reset != null"
press Delete
filed 'has("selectedSize") | not'
expect_page "it follows again" "$(row selectedSize).value == \"105%\" and $(row selectedSize).reset == null"
press Up
at cardSize
press Delete
filed 'has("cardSize") | not'

# The ring round the selected cover, down to none.
to outline
expect_page "as the design has it" "$(row outline).value == \"100%\" and $(row outline).reset == null"
press Left
filed '.outline == 0.9'
press Left Left Left Left Left Left Left Left Left Left
filed '.outline == 0'
expect_page "none, in words" "$(row outline).value == \"None\" and $(row outline).reset != null"
press Delete
filed 'has("outline") | not'
expect_page "as before" "$(row outline).value == \"100%\""

# Where the covers are.
to cardPosition
expect_page "at the bottom" "$(row cardPosition).value == \"bottom\" and $(row cardPosition).reset == null
    and [$(row cardPosition).choices[] | .label] == [\"Top\", \"Bottom\"]"
height=$(report | jq '[.cards[].hit.y] | min')
press Left
filed '.cardPosition == "top"'
expect_shown "the covers on top" "([.cards[].hit.y] | min) < $height / 2"
press Right
filed '.cardPosition == "bottom"'
expect_shown "below again" "([.cards[].hit.y] | min) == $height"
press Left
filed '.cardPosition == "top"'
press Delete
filed 'has("cardPosition") | not'
expect_shown "as it was" "([.cards[].hit.y] | min) == $height"

# Tab goes down as Down does, Shift+Tab up.
to cardSize
press Tab
at selectedSize
spare
wtype -k "$spare_key" -M shift -k Tab -m shift
at cardSize
press Down Down Down Down
at backdrop
expect_page "the default in words" "$(row backdrop).value == \"50%\""
press Left
filed '.backdrop == 0.6'
expect_page "in words" "$(row backdrop).value == \"40%\""
press Right Right
filed '.backdrop == 0.4'
expect_got "in effect" '.theme.backdrop == 0.4'
expect_page "in words" "$(row backdrop).value == \"60%\""
for _ in {1..10}; do press Right; done
filed '.backdrop == 0'
expect_page "in words" "$(row backdrop).value == \"100%\""
expect_shown "no art" '.art == ""'
press Delete
filed 'has("backdrop") | not'
expect_page "in words" "$(row backdrop).value == \"50%\""

to animations
press Return
filed '.animations == false'
expect_got "no animations" '.theme.animations | not'
press Right
filed '.animations'
press Left
filed '.animations == false'
press Delete
filed 'has("animations") | not'
expect_got "animations" '.theme.animations'

# Behaviour, by way of the tabs.
tabs_to behaviour
press Down
at autoNavigation
press Return
filed '.autoNavigation == true'
expect_got "automatic" '.autoNavigation'
press Return
filed '.autoNavigation == false'
press Right
filed '.autoNavigation'
press Left
filed '.autoNavigation == false'
press Delete
filed 'has("autoNavigation") | not'
press Left
filed '.autoNavigation == false'

# Launchers. The page does not scan in the tests; the setting is what counts.
tabs_to launchers
press Down
at source:steam
expect_page "the counts" "$(row source:steam).detail == \"2 games, 30 hidden\" and $(row source:heroic).detail == \"1 game\"
    and $(row source:shortcuts).detail == \"No games found\""
press Down Return
filed '.sources == {heroic: false}'
expect_page "off" "$(row source:heroic).on == false and ($(row source:heroic).detail | test(\"not listed\"))"
press Down Left
filed '.sources == {heroic: false, lutris: false}'
press Right Up Return
filed 'has("sources") | not'

tabs_to artwork
press Down
at onlineArtwork
press Return
filed '.onlineArtwork == false'
press Return
filed '.onlineArtwork'
press Return
press Delete
filed 'has("onlineArtwork") | not'

# Sections go round, both ways.
tabs_to display
press Home Up Left
expect_page "round to the last" '.section == "controller"'
expect_page "what Left and Right do on the tabs" '.focus == "@tabs" and (.hints.text | test("←→ Section"))'
press Right
expect_page "and on" '.section == "display"'
press Return
at monitor
close_page
press Escape
nav_ended escape

# ------------------------------------------------------------------ hidden games, a long list

# hidden_is COUNT
hidden_is() {
    view_is ".hidden | length == $1"
}
# The focused row is in sight.
in_sight() {
    expect_page "$1: in sight" '(.rows[] | select(.focused) | .rect) as $r
        | $r.y >= .view.y - 1 and $r.y + $r.h <= .view.y + .view.h + 1'
}

open_page
tabs_to hidden
expect_page "thirty of them" '(.rows | length) == 30 and ([.tabs[] | select(.key == "hidden") | .note] == ["30"])
    and .contentHeight > .view.h and .rows[0].action == "Show again" and .rows[0].detail == "Steam"'
expect_page "the current tab is filled" '[.tabs[] | select(.filled) | .key] == ["hidden"]'
press Down
in_sight "the first"
expect_page "marked, not filled, without the focus" '([.tabs[] | select(.filled)] == [])
    and ([.tabs[] | select(.marked) | .key] == ["hidden"])'
# While more follows, the end of the view fades out, below the focused row, and
# a sign in the middle of it points down.
expect_page "a fade" '.fade != null and .fade.y + .fade.h == .view.y + .view.h'
expect_page "a sign that more follows" '.more != null and .more.y >= .fade.y
    and .more.y + .more.h <= .fade.y + .fade.h and ((.more.x + .more.w / 2) - (.view.x + .view.w / 2) | fabs) <= 1'
press End
at game:steam:39
in_sight "End"
expect_page "no fade and no sign at the end" '.fade == null and .more == null'
press Home
at game:steam:10
in_sight "Home"
press Next
expect_page "a page on" '.focus != "game:steam:10" and .focus != "game:steam:39" and .contentY >= 0'
in_sight "Page Down"
press Next Next
in_sight "further on"
press Prior
in_sight "Page Up"
for _ in {1..14}; do press Down; done
in_sight "step by step"
expect_page "above the fade" '(.rows[] | select(.focused) | .rect) as $r | .fade == null or $r.y + $r.h <= .fade.y + 1'
# The next one takes the place of one shown again.
to game:steam:25
at=$(focused)
number=${at##*:}
press Return
wait_for "one less" hidden_is 29
at "game:steam:$((number + 1))"
in_sight "after showing one"
view_is ".hidden | index(\"${at#game:}\") == null" || die "still hidden: $at"
jq -e ".hidden | index(\"${at#game:}\") == null" "$state" >/dev/null || die "still hidden in the file"
# The wheel moves the list, and the focus stays. The pointer comes first: moved,
# it takes the focus to the row under it.
rect .view
pointer move $((x + w / 2)) $((y + h / 2))
sleep 0.3
kept=$(focused)
top=$(page | jq .contentY)
pointer scroll -1
expect_page "scrolled back" ".contentY < $top and .focus == \"$kept\""
pointer scroll 1
expect_page "and on" ".contentY > $top - 1 and .focus == \"$kept\""
# By pointer: the button of a row.
press Home
at game:steam:10
first=$(focused)
click "$(row "$first").chip"
wait_for "shown again by the pointer" hidden_is 28
at "game:steam:11"
# By pad.
tap a
wait_for "shown again by the pad" hidden_is 27
tap down down up
at game:steam:13
press End
for id in $(debug view | grep -m1 '^{' | jq -r '.hidden[1:][]'); do
    debug setHidden "$id" false >/dev/null
done
wait_for "one left" hidden_is 1
press Home Return
wait_for "none" hidden_is 0
expect_page "nothing hidden" '.focus == "@tabs" and .rows[0].kind == "note" and (.rows[0].detail | test("No hidden"))
    and .contentY == 0 and ([.tabs[] | select(.key == "hidden") | .note] == [""])'
close_page
press Escape
nav_ended escape

# The message about a hidden game leads there.
nav_on
debug select 0 >/dev/null
press i h
wait_for "hidden" hidden_is 1
expect_shown "the offer" '.toast.list != null'
read -r x y < <(report | jq -r '.toast.list | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y" click
opened "All hidden"
keys_there
expect_page "on the list" '.section == "hidden" and (.rows | length) == 1'
expect_shown "no offer beside it" '.toast == null'
press Down Return
wait_for "none" hidden_is 0
close_page
press Escape Escape
nav_ended escape

# ------------------------------------------------------------------ by pointer

open_page
# The last row may be below what is in sight: the keys scroll there, and leave.
press End Up
at backdrop
# The first move after it has opened only says where the pointer is.
rect "$(row animations).rect"
pointer move $((x + 20)) $((y + h / 2))
pointer move $((x + 30)) $((y + h / 2))
at animations
click "$(row animations).rect"
filed '.animations == false'
keys_there
press Return
filed '.animations'

click_at "$(row cardSize).track" 0.999
filed '.cardSize == 1.5'
keys_there
status_is '.nav and .settings' || die "a click on a slider ended navigation mode"
click_at "$(row cardSize).track" 0.001
filed '.cardSize == 0.7'
keys_there
# Dragged.
rect "$(row cardSize).track"
pointer move $((x + 2)) $((y + h / 2)) press
sleep 0.4
for part in 2 4 6 8; do
    pointer move $((x + w * part / 10)) $((y + h / 2))
    sleep 0.1
done
pointer move $((x + w - 2)) $((y + h / 2))
pointer release
filed '.cardSize == 1.5'
keys_there

# A press read together with the motion before it, which Qt holds back for a
# moment: the keyboard has gone before the press is there to take it back. Most
# such presses were lost, and the page with them.
rect "$(row cardSize).track"
for _ in {1..8}; do
    pointer move $((x + w / 2)) $((y + h / 2))
    pointer movepress $((x + w - 2)) $((y + h / 2))
    pointer release
    keys_there
    sleep 0.3
    status_is '.nav and .settings' || die "a press right after the motion ended navigation mode"
done
press Left
filed '.cardSize == 1.45'
expect_page "the Reset chip" "$(row cardSize).reset != null"
click "$(row cardSize).reset"
filed 'has("cardSize") | not'
keys_there
click_at "$(row backdrop).track" 0.3
filed '.backdrop == 0.7'
keys_there
click_at "$(row backdrop).track" 0.001
filed '.backdrop == 1'
keys_there

click '(.tabs[] | select(.key == "behaviour") | .rect)'
expect_page "the tab" '.section == "behaviour"'
keys_there
click "$(row autoNavigation).rect"
filed '.autoNavigation'
keys_there
click "$(row autoNavigation).rect"
filed '.autoNavigation == false'
keys_there
click '(.tabs[] | select(.key == "launchers") | .rect)'
expect_page "launchers" '.section == "launchers"'
keys_there
click "$(row source:manual).rect"
filed '.sources == {manual: false}'
keys_there
click "$(row source:manual).rect"
filed 'has("sources") | not'
keys_there
# The wheel over the sections steps through them.
rect '(.tabs[0].rect)'
pointer move $((x + w / 2)) $((y + h / 2)) scroll 1
expect_page "a section on" '.section == "games"'
pointer scroll -1
expect_page "and back" '.section == "launchers"'
click '(.tabs[] | select(.key == "artwork") | .rect)'
keys_there
click "$(row onlineArtwork).rect"
filed '.onlineArtwork == false'
keys_there
click "$(row onlineArtwork).rect"
filed '.onlineArtwork'
keys_there
close_page
press Escape
nav_ended escape

# ------------------------------------------------------------------ by pad

nav_on
wait_for "the pad" keyboard_there
tap start
opened
expect_page "the pad'\''s buttons after Start" '.hints.text | test("B Close")'
press Down
expect_page "keys in the hints" '.hints.text | test("Esc")'
press Up
at monitor
tap down
at design
tap right
filed '.design == "classic"'
tap x
filed 'has("design") | not'
tap down
at light
tap down
at cardSize
expect_page "the pad's buttons in the hints" '(.hints.text | test("B Close")) and (.hints.text | test("LB/RB Section"))
    and (.hints.text | test("Esc") | not)'
tap up up up up
at @tabs
expect_page "said once on the tabs" '(.hints.text | test("←→ Section")) and (.hints.text | test("LB/RB|Change") | not)'
tap down down down down
at cardSize
tap right
filed '.cardSize == 1.05'
expect_page "X in the hints" '.hints.text | test("X Reset")'
tap x
filed 'has("cardSize") | not'
# Held, a direction goes on.
deliver "press right" "repeat right" "repeat right" "release right"
filed '.cardSize == 1.15'
tap x y
filed 'has("cardSize") | not'
tap down down down down right
filed '.backdrop == 0.9'
tap left
filed '.backdrop == 1'
tap down a
filed '.animations == false'
tap a
filed '.animations'
tap rb a
filed '.autoNavigation'
tap a
filed '.autoNavigation == false'
tap rb a
filed '.sources == {steam: false}'
tap a
filed 'has("sources") | not'
tap rb rb rb a
filed '.onlineArtwork == false'
tap a
filed '.onlineArtwork'
tap lb lb lb lb lb
expect_page "back at the first" '.section == "display" and .focus == "monitor"'
tap a
expect_page "the monitors" '.sub == "monitors" and .focus == "output:winit" and .title == "Monitor"'
tap b
expect_page "B goes back first" '.sub == "" and .focus == "monitor"'
tap b
closed "then closes"

# A change of the map of buttons is what the hints name.
change() {
    qs ipc --path "$root/shell" call gamesnack-settings change "$1" >/dev/null
}
change '{"buttons": {"a": "back", "b": "accept"}}'
expect_got "swapped" '.pad.a == "back"'
tap right
expect_shown "on the shelf" '.hints.text | test("B Play") and test("Start Settings")'
tap start
opened
expect_page "on the page" '.hints.text | test("A Close") and test("B Change")'
tap a
closed "A is back now"
change '{"buttons": null}'
expect_got "the defaults" '.pad.a == "accept"'
press Left
expect_shown "keys again" '.hints.text | test("S Settings") and (test("Start") | not)'
press Escape
nav_ended escape

# ------------------------------------------------------------------ the key

# Nothing of it anywhere but in the file.
unheard() {
    local what=$1
    shift
    local secret=$1 reply
    for reply in "$(page)" "$("$cli" status)" "$(debug ui)" "$(debug view)" "$(debug report)" \
        "$(qs ipc --path "$root/shell" call gamesnack-settings get)"; do
        [[ $reply != *"$secret"* ]] || die "$what: the key is given out: $reply"
    done
    ! grep -qF -- "$secret" "$log" || die "$what: the key in the log"
    ! grep -qF -- "$secret" "$FAKE_DIR/cmdlines" "$FAKE_DIR/calls" || die "$what: the key in a command line"
    ! pgrep -f -- "$secret" >/dev/null || die "$what: the key in the process list"
}

# typed COUNT: that many characters are in the field.
typed() {
    expect_page "$1 characters" "$(row field).field.length == $1"
}

entry() {
    to key
    press Return
    expect_page "the field" '.sub == "key" and .focus == "field"'
    typed 0
}

open_page
tabs_to artwork
press Down
expect_page "no key" "$(row key).mark == \"None\" and $(row key).action == \"Add\""
entry
enter "$key"
typed ${#key}
expect_page "dots" "$(row field).field | (.shown | test(\"^•+\$\")) and (.revealed | not) and .caret"
unheard "typing" "$key"
press Down Return
expect_page "shown" "$(row field).field.revealed"
unheard "shown" "$key"
press Return
expect_page "dots again" "$(row field).field.revealed | not"
press Up Return
expect_page "saved" '.sub == "" and .focus == "key" and .status == "Saved"'
filed ".steamGridDbKey == \"$key\""
expect_page "there is one" "$(row key).mark == \"Saved\" and $(row key).action == \"Replace\""
expect_got "known" '.hasArtworkKey'
unheard "saved" "$key"

# Cancelled, left and closed: nothing typed stays.
entry
enter "abcdef"
typed 6
press Escape
expect_page "cancelled" '.sub == "" and .focus == "key"'
entry
enter "abcdef"
press Down Down Down Return
expect_page "cancelled by the row" '.sub == ""'
entry
enter "abcdef"
chord ctrl comma
closed "closed while typing"
keys_there
# The keys are commands again, not text.
press s
opened
tabs_to artwork
press Down
entry
# Editing as in any field.
enter "abcdef"
# Ctrl+F types nothing there.
chord ctrl f
press Left Left BackSpace
typed 5
press Home Delete
typed 4
chord ctrl a
press BackSpace
typed 0

# Not a key.
enter "no key this"
press Return
expect_page "refused" '.sub == "key" and ([.rows[] | select(.id == "note:paste") | .detail] | .[0] | test("not a key"))'
chord ctrl a
press BackSpace Return
expect_page "nothing" '[.rows[] | select(.id == "note:paste") | .detail] | .[0] | test("Nothing")'
enter "$(printf 'a%.0s' {1..201})"
press Return
expect_page "too long" '.sub == "key" and ([.rows[] | select(.id == "note:paste") | .detail] | .[0] | test("up to 200"))'
filed ".steamGridDbKey == \"$key\""
chord ctrl a

# Pasted, with the clipboard of the nested session.
printf '%s\n' "$pasted" | wl-copy --foreground >/dev/null 2>&1 &
pids+=("$!")
sleep 0.5
press BackSpace
typed 0
chord ctrl v
# With the line break which came along; it is taken off on saving.
typed $((${#pasted} + 1))
unheard "pasted" "$pasted"
press Return
filed ".steamGridDbKey == \"$pasted\""
unheard "pasted and saved" "$pasted"

# With a pad: nothing can be typed, and it says so.
entry
tap down
expect_page "said" '[.rows[] | select(.id == "note:paste") | .detail] | .[0] | test("gamepad cannot")'
tap down down a
expect_page "cancel by the pad" '.sub == ""'
# By pointer.
click "$(row key).chip"
expect_page "the field" '.sub == "key"'
keys_there
enter "xy"
typed 2
click "$(row field).rect"
keys_there
enter "z"
typed 3
click .back
expect_page "back" '.sub == ""'
keys_there
to remove
press Return
filed 'has("steamGridDbKey") | not'
expect_page "removed" "$(row key).mark == \"None\" and ([.rows[].id] | index(\"remove\")) == null"
# And by pointer and pad.
change '{"steamGridDbKey": "abc"}'
expect_page "a key again" "$(row remove) != null"
click "$(row remove).rect"
filed 'has("steamGridDbKey") | not'
keys_there
change '{"steamGridDbKey": "abc"}'
expect_page "a key again" "$(row remove) != null"
to remove
tap a
filed 'has("steamGridDbKey") | not'
close_page
press Escape
nav_ended escape
unheard "at the end" "$key"
unheard "at the end" "$pasted"

# ------------------------------------------------------------------ a file which cannot be written

open_page
tabs_to display
to cardSize
echo refuse >"$FAKE_DIR/mode"
press Right
expect_page "not saved" '.failed and .status == "Not saved: the disk is made of cheese"'
expect_page "as it was" "$(row cardSize).value == \"100%\""
echo real >"$FAKE_DIR/mode"
press Right
expect_page "saved" '.status == "Saved" and (.failed | not)'
press Delete
filed 'has("cardSize") | not'
close_page
chmod 400 "$settings"
open_page
expect_page "read-only" '(.banner.text | test("Nothing can be saved: .* is read-only")) and (.banner.cut | not)
    and ([.rows[] | .enabled] | all(. == false))'
before=$(writes)
tabs_to display
press Down Return Right Left Delete
to cardSize
press Right
to animations
press Return
click "$(row animations).rect"
keys_there
tabs_to launchers
press Down Return
tap a
sleep 0.5
(($(writes) == before)) || die "something was written to a read-only file"
close_page
chmod 600 "$settings"
open_page
# All but the light, which is for another design.
expect_page "writable again" '.banner == null and ([.rows[] | select(.id != "light") | .enabled] | all)'
# A value which is not understood.
printf '{"output":"winit","autoNavigation":false,"cardSize":"huge"}\n' >"$settings"
expect_page "said in words" '.banner.text | test("default is used: Size of the other covers")'
to cardSize
press Right
filed '.cardSize == 1.05'
expect_page "no banner" '.banner == null'
press Delete
filed 'has("cardSize") | not'
close_page
press Escape
nav_ended escape

# ------------------------------------------------------------------ another monitor

# choose OUTPUT: in the list of monitors.
choose() {
    tabs_to display
    to monitor
    press Return
    expect_page "the monitors" '.sub == "monitors" and ([.rows[].label] | sort) == (["GONE-1","TWIN-1","winit"] | sort)'
    to "output:$1"
    press Return
    # In effect, and not only asked for.
    wait_for "GameSnack on $1" status_is ".output == \"$1\""
}
asked() {
    expect_page "asked about it" '.sub == "confirm" and .focus == "back" and .title == "Keep this monitor?"
        and ([.rows[] | select(.kind == "button") | .label] | (.[0] | startswith("Go back to ")) and (.[1] | startswith("Stay on ")))'
    keys_there
}
returned() {
    filed '.output == "winit"'
    wait_for "the surface" surface_up
    opened "back again"
    keys_there
    expect_page "on the monitor row" '.sub == "" and .focus == "monitor"'
}

: >"$FAKE_DIR/moves"
open_page
choose TWIN-1
filed '.output == "TWIN-1"'
asked
expect_page "the choices" '([.rows[] | select(.kind == "button") | .label] == ["Go back to winit", "Stay on TWIN-1"])'
expect_page "it counts" '.rows[0].detail | test("now on TWIN-1. Without an answer it goes back to winit in [1-5] s")'
grep -qx TWIN-1 "$FAKE_DIR/moves" || die "the focus did not go along: $(cat "$FAKE_DIR/moves")"
# Enter goes back: twice on the old monitor must not keep the new one.
press Return
returned
[[ $(tail -n 1 "$FAKE_DIR/moves") == winit ]] || die "the focus did not come back: $(cat "$FAKE_DIR/moves")"
# Nor when the second press comes before GameSnack has moved.
tabs_to display
to monitor
press Return
to output:TWIN-1
press Return Return
wait_for "nothing left on its way" got '.output == "winit" and (.busy | not)'
returned

choose TWIN-1
asked
press Escape
returned
choose TWIN-1
asked
tap b
returned
choose TWIN-1
asked
tap start
returned
choose TWIN-1
asked
click .close
returned
# Not answered.
choose TWIN-1
asked
sleep 3
filed '.output == "TWIN-1"'
returned
# A monitor which shows nothing: it comes back by itself.
choose GONE-1
wait_for "no surface" no_surface
filed '.output == "GONE-1"'
status_is '(.settings | not) and (.nav | not)' || die "a page with nowhere to be: $("$cli" status)"
returned
# Left otherwise: it goes back all the same, and nothing opens.
choose TWIN-1
asked
expect 0 "" nav off
filed '.output == "winit"'
wait_for "the surface" surface_up
sleep 0.5
closed "not reopened"
status_is '.nav | not' || die "navigation mode came back"
# Kept, by pad.
open_page
choose TWIN-1
asked
tap down a
expect_page "kept" '.sub == "" and .focus == "monitor"'
sleep 6
filed '.output == "TWIN-1"'
opened "still open"
expect_page "it says where it is" "$(row monitor).mark == \"TWIN-1\""
choose winit
asked
press Down Return
filed '.output == "winit"'
expect_page "kept" '.sub == ""'
# Chosen and kept by pointer.
click "$(row monitor).chip"
expect_page "the monitors" '.sub == "monitors"'
keys_there
click "$(row output:TWIN-1).rect"
wait_for "GameSnack on TWIN-1" status_is '.output == "TWIN-1"'
asked
click "$(row keep).rect"
filed '.output == "TWIN-1"'
expect_page "kept by the pointer" '.sub == ""'
keys_there
# And back, by pad.
tap a
expect_page "the monitors" '.sub == "monitors" and .focus == "output:TWIN-1"'
tap up
expect_page "the other one" '.focus != "output:TWIN-1"'
while [[ $(focused) != output:winit ]]; do
    before=$(focused)
    tap up
    expect_page "a monitor up" ".focus != \"$before\""
done
tap a
wait_for "GameSnack on winit" status_is '.output == "winit"'
asked
tap down a
filed '.output == "winit"'
expect_page "kept by the pad" '.sub == ""'
close_page
press Escape
nav_ended escape

# The configured monitor is missing from the list once it is gone.
printf '{"output":"NOPE-1","autoNavigation":false}\n' >"$settings"
wait_for "no surface" no_surface
expect 1 "*nothing is shown*" settings
status_is '.settings | not' || die "a page with nowhere to be: $("$cli" status)"
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
wait_for "the surface" surface_up

# ------------------------------------------------------------------ automatic mode

printf '{"output":"winit"}\n' >"$settings"
wait_for "automatic mode" status_is '.nav'
keys_there
press s
opened
# A drag goes on when Qt takes the grab of the area away, which it does when it
# leaves the shell without an active window. Here another surface takes the
# keyboard while the button is down, which automatic mode lasts through.
mkdir "$work/taker"
cat >"$work/taker/shell.qml" <<'QML'
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        implicitWidth: 1
        implicitHeight: 1
        color: "transparent"
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-taker"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    }
}
QML
keyboard_gone() { ! keyboard_there; }
rect "$(row cardSize).track"
pointer move $((x + 2)) $((y + h / 2)) press
filed '.cardSize == 0.7'
qs --path "$work/taker" >"$work/taker.log" 2>&1 </dev/null &
taker=$!
pids+=("$taker")
wait_for "the keyboard elsewhere" keyboard_gone
pointer move $((x + w - 2)) $((y + h / 2))
pointer release
filed '.cardSize == 1.5'
kill "$taker"
wait "$taker" || true
keys_there
printf '{"output":"winit"}\n' >"$settings"
expect_page "as it was" "$(row cardSize).value == \"100%\""
# Clicks beside the page go through and change nothing.
read -r gx gy < <(report | jq -r '.cards[0].hit | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
passes() {
    local seen_before state_before
    seen_before=$(lines "$floor_log" "floor: click $1 $2")
    state_before=$(shelf)
    pointer move "$1" "$2" click
    wait_for "a click at $1,$2 to go through" more_than "$seen_before" "$floor_log" "floor: click $1 $2"
    [[ $(shelf) == "$state_before" ]] || die "a click at $1,$2 changed the shelf"
    opened "a click at $1,$2"
}
stops() {
    local seen_before
    seen_before=$(lines "$floor_log" "floor: click")
    pointer move "$1" "$2" click
    sleep 0.2
    (($(lines "$floor_log" "floor: click") == seen_before)) || die "a click at $1,$2 went through"
}
passes "$gx" "$gy"
read -r px py < <(report | jq -r '.play | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
passes "$px" "$py"
read -r cx cy < <(report | jq -r '.bar.chips[1].rect | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
passes "$cx" "$cy"
rect .rect
passes $((x - 3)) $((y + h / 2))
passes $((x + w / 2)) $((y - 3))
stops $((x + 3)) $((y + h - 3))
stops $((x + w / 2)) $((y + h / 2))
(($(lines "$log" "gamesnack: activate ") == 0)) || die "a game was started"

# Switched off while the page is open: the page stays until it is closed.
tabs_to behaviour
press Down Return
filed '.autoNavigation == false'
sleep 0.5
opened "still there"
press Left Right Left
filed '.autoNavigation == false'
close_page
nav_ended setting

# And on again from the page, in a session asked for.
open_page
tabs_to behaviour
press Down Return
filed '.autoNavigation == true'
close_page
status_is '.nav' || die "switched on: the session ended"
press Escape
nav_ended escape

# Start on an empty desktop which is held off.
wait_for "the pad" status_is true
deliver "press start" "release start"
opened "Start when held off"
keys_there
tap b
closed
start_probe
closed
status_is '.nav | not' || die "a window"
stop_probe
wait_for "automatic mode" status_is '.nav'

# Escape or B in automatic mode closes the page and leaves the mode on.
press s
opened
close_page
status_is '.nav' || die "Escape ended automatic mode"
keys_there
tap start
opened
tap b
closed
status_is '.nav' || die "B ended automatic mode"
log_clean "gamesnack: settings: "
stop

# ------------------------------------------------------------------ a file which is not valid

# The default monitor, so that the page shows without a readable file.
export GAMESNACK_TEST_OUTPUTS="DP-2=winit"
printf '{"output":"winit",\n' >"$settings"
: >"$log"
start
wait_for "the surface" surface_up
open_page
expect_page "said in words" '(.banner.text | test("is not valid JSON, so the defaults are used")) and (.banner.cut | not)
    and ([.rows[] | .enabled] | all(. == false))'
press Down Right
close_page
press Escape
log_clean "gamesnack: settings: "
stop

# ------------------------------------------------------------------ at rest

export GAMESNACK_TEST_OUTPUTS=""
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
: >"$log"
PATH=$app_path WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
ticks() {
    awk '{ sub(/.*\) /, ""); print $12 + $13 }' "/proc/$app/stat"
}
idle() {
    local frames_before ticks_before used
    # Qt draws once more, some 4 s after a surface which takes the keys was first
    # mapped, with or without the page.
    sleep 5
    frames_before=$(frames)
    ticks_before=$(ticks)
    sleep 4
    used=$((($(ticks) - ticks_before) * 1000 / $(getconf CLK_TCK)))
    printf '%s: %d frames, %d ms of CPU in 4 s\n' "$1" $(($(frames) - frames_before)) "$used"
    (($(frames) == frames_before)) || die "$1: frames were drawn"
    ((used <= 50)) || die "$1: CPU time was used"
}

idle "before the page"
(($(frames) > 0)) || die "no frames were counted at all"
open_page
idle "the page open"
tabs_to artwork
press Down
to key
press Return
enter "abc"
idle "typing a key, left alone"
press Escape
tabs_to display
to cardSize
press Right
idle "after a change"
press Delete
close_page
press Escape
nav_ended escape
idle "the page closed"
stop

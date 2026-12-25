#!/usr/bin/env bash
# The category bar, the search field, the details panel, the offer to undo and
# the starting sign with a virtual pointer: what they do at rest and in either
# kind of navigation mode, that the gaps beside them let clicks through, and
# that they fit narrow and portrait windows. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype gcc wayland-scanner pkg-config"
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
export GAMESNACK_LAUNCH_WAIT_MS=4000
library=$XDG_CACHE_HOME/gamesnack/library.json

# game NUMBER SOURCE [LAUNCH]
game() {
    jq -nc --arg id "test:$1" --arg source "$2" --argjson launch "${3:-[\"true\"]}" --argjson n "$1" \
        '{id: $id, source: $source, title: "Game \($n)", lastPlayed: (1000 - $n), playtimeMin: 90, launch: $launch}'
}

# Six sources: more categories than a narrow window holds.
write_library() {
    {
        game 0 steam
        game 1 steam
        game 2 heroic
        game 3 lutris
        game 4 shortcuts
        game 5 manual
        game 6 steam '[]'
        for n in 7 8 9 10 11; do
            game "$n" steam
        done
    } | jq -cs . >"$library"
}
write_library

# The output, and the surface of GameSnack, which bars can make smaller.
read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
width=$out_width height=$out_height

pointer() {
    "$work/vpointer" "$out_width" "$out_height" "$@"
}

report() {
    qs ipc --path "$root/shell" call gamesnack-debug report | grep -m1 '^{'
}

# shows JQ-FILTER: $r in it is the report itself.
shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e ". as \$r | $1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.03
    done
}

# rect JQ-PATH: sets x, y, w, h of something in the report.
rect() {
    read -r x y w h < <(report | jq -r "$1 | \"\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)\"")
    [[ $h == [0-9]* ]] || die "no $1: $(report)"
}

chip() {
    printf '(.bar.chips[] | select(.key == "%s") | .rect)' "$1"
}

# click JQ-PATH: in its middle.
click() {
    rect "$1"
    pointer move $((x + w / 2)) $((y + h / 2)) click
}

keyboards() {
    lines "$log" "nav has the keyboard"
}

activations() {
    lines "$log" "gamesnack: activate "
}

snapshot() {
    debug ui | grep -m1 '^{'
    debug view | grep -m1 '^{' | jq -c '{category, search, selectedId, favorites, hidden}'
}

# passes X Y: a click there goes through to what is below, and changes nothing.
passes() {
    local before seen all
    before=$(snapshot)
    all=$(activations)
    seen=$(lines "$floor_log" "floor: click $1 $2")
    pointer move "$1" "$2" click
    wait_for "a click at $1,$2 to go through" more_than "$seen" "$floor_log" "floor: click $1 $2"
    (($(activations) == all)) || die "a click at $1,$2 activated a game"
    [[ $(snapshot) == "$before" ]] || die "a click at $1,$2 changed $before to $(snapshot)"
}

# stops X Y: a click there stays with GameSnack.
stops() {
    local seen
    seen=$(lines "$floor_log" "floor: click")
    pointer move "$1" "$2" click
    sleep 0.2
    (($(lines "$floor_log" "floor: click") == seen)) || die "a click at $1,$2 went through"
}

# around JQ-PATH [SIDES]: beside each side of it, clicks go through.
around() {
    local side
    rect "$1"
    local left=$x top=$y wide=$w high=$h
    for side in ${2:-left right above below}; do
        case $side in
            left) passes $((left - 2)) $((top + high / 2)) ;;
            right) passes $((left + wide + 2)) $((top + high / 2)) ;;
            above) passes $((left + wide / 2)) $((top - 3)) ;;
            below) passes $((left + wide / 2)) $((top + high + 2)) ;;
        esac
    done
}

# Everything that is shown is within the window and nothing in the bar overlaps.
fits() {
    expect_shown "$1: fits" "
        ([(.bar | .chips[].rect, .earlier, .later, .search, .field.rect), .details.rect, .toast.rect,
          .hints.rect, .play, .more] | map(select(. != null))
            | all(.x >= 0 and .y >= 0 and .x + .w <= $width and .y + .h <= $height))
        and ([.bar.search, .bar.earlier, .bar.chips[].rect, .bar.later] | map(select(. != null))
            | . as \$c | [range(1; length) | \$c[.].x >= \$c[. - 1].x + \$c[. - 1].w + 2] | all)
        and (.cards | length > 0) and ([.cards[].hit.y] | min) > ((.bar.chips[0].rect // .bar.field.rect
            // .bar.search) | .y + .h)
        and ((.bar.chips[0].rect // .bar.field.rect // .bar.search) | .y) > .play.y + .play.h"
}

# In navigation mode: the categories, or the field, keep clear of the play
# button and of the focus ring, and the hints of the scroll line and the edge.
# A low window has room for no more than a gap.
spaced() {
    local unit=$((width < height ? width : height)) line=1 edge=2
    if ((height >= 700)); then
        line=$((height * 8 / 1000)) edge=$((height * 9 / 1000))
    fi
    expect_shown "$1: spaced" "
        (.bar.chips[0].rect // .bar.field.rect) as \$bar | (.cards[] | select(.ring != null)) as \$card
        | \$bar.y - .play.y - .play.h >= $((unit * 20 / 1000 - 1))
          and \$card.drawn.y - \$card.ring.reach - \$bar.y - \$bar.h >= $((unit * 12 / 1000))
          and (.scroll == null or .hints.rect.y - .scroll.y - .scroll.h >= $line)
          and $height - .hints.rect.y - .hints.rect.h >= $edge"
}

# The message keeps clear of the facts above it, or is wholly above them or to
# their left, and its text of the button to undo. Both close with the same sign.
offered() {
    local unit=$((width < height ? width : height)) apart=2
    ((height < 700)) || apart=$((unit * 12 / 1000))
    expect_shown "$1: the offer keeps clear" "
        (.details.rect.x - .toast.rect.x - .toast.rect.w >= 0
            or (if .toast.rect.y >= .details.rect.y then .toast.rect.y - .details.rect.y - .details.rect.h >= $apart
                else .details.rect.y - .toast.rect.y - .toast.rect.h >= 0 end))
        and .toast.undo.x - .toast.message.x - .toast.message.w >= (.toast.undo.h * 0.35 | floor)
        and .details.sign > 0 and .toast.sign == .details.sign"
}

# What the hints name that needs a game.
needs_games='Choose|Play|Favorite|Details|Category|Hide|Move'
# without_games WHAT LABEL: the hints show LABEL and nothing that needs one.
without_games() {
    expect_shown "$1" ".count == 0 and (.hints.text | test(\"$2\") and (test(\"$needs_games\") | not))"
}

# choose KEY: the category, by its chip, stepping with the arrow until it shows.
choose() {
    local try
    for try in {1..20}; do
        shows ".bar.chips | any(.key == \"$1\")" && break
        click .bar.later
        sleep 0.05
    done
    click "$(chip "$1")"
    expect_view "choose $1" ".category == \"$1\""
}

qs --path "$root/tests/shell/floor" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the floor" floor_up
start
wait_for "the surface" surface_up
expect_shown "the games" '.count == 12 and .bar.search != null and .bar.field == null and .details == null
    and .toast == null and .hints == null'
start_probe
# Small, floating in a corner, so that it covers nothing of GameSnack.
niri msg action move-window-to-floating
niri msg action set-window-width 160
niri msg action set-window-height 90
niri msg action move-floating-window -x $((width - 200)) -y 0

# At rest: the categories, which take no keyboard.
expect_shown "All is marked" '[.bar.chips[] | select(.marked) | .key] == ["all"]'
fits "at rest"
for key in recent source:steam source:heroic all; do
    choose "$key"
    expect_shown "$key is marked" "[.bar.chips[] | select(.marked) | .key] == [\"$key\"]"
done
status_is '.nav | not' || die "a category at rest turned navigation mode on"
probe_focused || die "a category at rest took the focus"
types a

# The wheel over the bar steps; beside it goes through.
rect "$(chip all)"
pointer move $((x + w / 2)) $((y + h / 2)) scroll 1
expect_view "the wheel on" '.category == "recent"'
pointer scroll -1
expect_view "the wheel back" '.category == "all"'
seen=$(lines "$floor_log" "floor: wheel")
pointer move $((x + w / 2)) $((y - 3)) scroll 1
wait_for "scrolling above the bar to go through" more_than "$seen" "$floor_log" "floor: wheel"
expect_view "no step above the bar" '.category == "all"'

# The gaps beside the bar and the button for the facts.
around .bar.search "left above below right"
around "$(chip all)"
around "$(chip recent)" "left above below"
around .more "above right below"

# A category with fewer games: the covers that went take no clicks any more.
expect_shown "five places or fewer" '.places >= 1'
rect '.cards[-1].hit'
last=("$((x + w / 2))" "$((y + h / 2))")
many=$(report | jq '.cards | length')
choose source:heroic
expect_shown "one cover" '(.cards | length) == 1'
((many == 1)) || passes "${last[@]}"
choose all
expect_shown "covers again" "(.cards | length) == $many"
rect '.cards[-1].hit'
stops "$x" "$y"
status_is '.nav | not' || die "navigation mode at rest"
# That click was a launch, which changes the order: without it again.
stop
rm -f -- "$state"
start
wait_for "the surface" surface_up
expect_shown "the games again" '.count == 12'

# The facts, at rest.
debug select 0 >/dev/null
click .more
expect_shown "the panel" '.details != null and .details.title == "Game 0" and .details.lines[0] == ["Source", "Steam"]
    and .details.lines[2] == ["Playtime", "1 h 30 min"] and .details.buttons == ["Favorite", "Hide"]
    and .details.icon == "star-outline"'
status_is '.nav | not' || die "the facts turned navigation mode on"
probe_focused || die "the facts took the focus"
fits "with the facts"
# The panel takes its clicks, buttons or not; beside it they go through.
rect .details.rect
stops $((x + w / 2)) $((y + 3))
stops $((x + 3)) $((y + h - 3))
around .details.rect "above left right"
click .details.favorite
expect_view "a favorite" '.favorites == ["test:0"]'
expect_shown "marked" '.details.buttons[0] == "Unfavorite" and .details.icon == "star" and .favorite and (.cards[0].favorite)
    and (.bar.chips | any(.key == "favorites"))'
click .details.favorite
expect_view "no favorite" '.favorites == []'
click .details.hide
expect_view "hidden" '.hidden == ["test:0"] and .selectedId == "test:1"'
expect_shown "the offer" '.toast.text == "Hidden: Game 0" and .details.title == "Game 1"'
fits "with the offer"
offered "with the offer"
sign=$(report | jq .toast.sign)
rect .toast.rect
stops $((x + 4)) $((y + h / 2))
around .toast.rect "above below left right"
click .toast.undo
expect_view "undone" '.hidden == [] and .selectedId == "test:0"'
expect_shown "no offer" '.toast == null'
rect .details.rect
click .details.hide
expect_shown "the offer again" '.toast != null'
click .toast.close
expect_shown "dismissed" '.toast == null'
expect_view "stays hidden" '.hidden == ["test:0"]'
debug setHidden test:0 false >/dev/null
debug select 0 >/dev/null
click .details.close
expect_shown "closed" '.details == null'
click .more
expect_shown "open" '.details != null'
click .more
expect_shown "closed by the same button" '.details == null'
probe_focused || die "the facts took the focus"
types b

# The search button turns navigation mode on, and the field works.
click .bar.search
expect_ui "searching" '.nav and .searching'
wait_for "the keyboard" more_than 0 "$log" "nav has the keyboard"
expect_shown "the field" '.bar.field.typing and .bar.field.caret and .bar.search == null and .bar.chips == []
    and (.hints.text | test("Done"))'
expect_shown "the same close sign" ".bar.field.sign == $sign"
# Thinner than the gap it leaves, not to drown the outline of the field.
expect_shown "a thin ring" '.cards | any(.ring != null and .ring.stroke < .ring.reach - .ring.stroke)'
enter "game 1"
expect_view "typed" '.ids == ["test:1","test:10","test:11"]'
fits "searching"
spaced "searching"
# Clicking the field or in vain leaves it at that, and the keys where they were.
seen=$(keyboards)
click .bar.field.rect
wait_for "the keyboard back" more_than "$seen" "$log" "nav has the keyboard"
expect_ui "still searching" '.nav and .searching and .search == "game 1"'
enter "0"
expect_view "and typing on" '.ids == ["test:10"]'
seen=$(keyboards)
click .bar.field.clear
expect_ui "cleared" '.nav and (.searching | not) and .search == ""'
wait_for "the keyboard back" more_than "$seen" "$log" "nav has the keyboard"
selected_is() {
    expect_view "$1" ".selectedId == \"$2\""
}
selected_is "the same game" test:10
press Left
selected_is "keys still work" test:9
press Escape
nav_ended escape
types c

# A search without results, in the field and after it.
nav_on
press slash
enter "zzz"
expect_view "no results" '.ids == []'
without_games "nothing to choose in the field" Done
press Return
expect_ui "the results" '(.searching | not) and .search == "zzz"'
without_games "nor after it" "Ctrl F Edit search"
press Escape
expect_ui "cleared" '.search == ""'
press Escape
nav_ended escape

# Navigation mode asked for, with a window: a click on a control keeps it.
nav_on
spaced "in navigation mode"
expect_shown "the key to search by" '.hints.text | test("Ctrl F Search")'
expect_shown "a full ring" '.cards | any(.ring != null and .ring.stroke == .ring.reach - .ring.stroke)'
keeps() {
    local seen=$1
    wait_for "the keyboard back after $2" more_than "$seen" "$log" "nav has the keyboard"
    status_is '.nav' || die "$2 ended navigation mode"
    press Home Right
    expect_view "keys after $2" '.selected == ([.ids | length, 2] | min) - 1'
    press Home
}
seen=$(keyboards)
choose source:steam
keeps "$seen" "a category"
seen=$(keyboards)
choose all
keeps "$seen" "All"
seen=$(keyboards)
click .more
expect_shown "the panel" '.details != null and (.hints.text | test("F Favorite"))'
keeps "$seen" "the button for the facts"
seen=$(keyboards)
click .details.favorite
expect_view "a favorite" '.favorites == ["test:0"]'
expect_shown "the hint says the same" '.hints.text | test("F Unfavorite")'
keeps "$seen" "Favorite"
seen=$(keyboards)
rect .details.rect
pointer move $((x + w / 2)) $((y + 3)) click
keeps "$seen" "the panel"
seen=$(keyboards)
click .details.hide
expect_view "hidden" '.hidden == ["test:0"]'
spaced "with the offer"
offered "in navigation mode"
keeps "$seen" "Hide"
seen=$(keyboards)
click .toast.undo
expect_view "undone" '.hidden == []'
keeps "$seen" "Undo"
seen=$(keyboards)
click .details.close
expect_shown "closed" '.details == null'
keeps "$seen" "closing the panel"
# Held down as by a hand, and released late.
seen=$(keyboards)
rect "$(chip recent)"
pointer move $((x + w / 2)) $((y + h / 2)) press
expect_view "on the press" '.category == "recent"'
sleep 0.3
pointer release
keeps "$seen" "a held click"
choose all
# A cover without a command starts nothing and takes the keys no more than that.
debug select 6 >/dev/null
expect_shown "it is there" '.cards | any(.id == "test:6")'
seen=$(keyboards)
click '(.cards[] | select(.id == "test:6") | .hit)'
wait_for "the complaint" logged "cannot launch test:6: no command"
wait_for "the keyboard back" more_than "$seen" "$log" "nav has the keyboard"
status_is '.nav' || die "a cover without a command ended navigation mode"
press Escape
nav_ended escape
probe_focused || die "no focus back"
types d

# Clicking elsewhere ends it from every state, and closes what was open.
for from in plain details field empty results; do
    debug select 0 >/dev/null
    nav_on
    case $from in
        details) press i ;;
        field)
            press i slash
            enter "game"
            ;;
        empty) press slash ;;
        results)
            press slash
            enter "game"
            press Return
            ;;
    esac
    case $from in
        details) expect_ui "$from" '.details' ;;
        field) expect_ui "$from" '.details and .searching and .search == "game"' ;;
        empty) expect_ui "$from" '.searching' ;;
        results) expect_ui "$from" '(.searching | not) and .search == "game"' ;;
    esac
    pointer move 100 100 click
    nav_ended "focus lost"
    expect_ui "clicked away from $from" '(.searching | not) and (.details | not) and .search == ""'
    expect_shown "$from closed" '.bar.field == null and .details == null and .hints == null'
done
wait_for "a window to have the focus" probe_focused
types e
stop_probe

# The starting sign.
debug select 0 >/dev/null
expect_shown "nothing starting" '.playText == "Play" and (.cards | all(.starting | not))'
click .play
expect_shown "starting" '.playText == "Starting…" and ([.cards[] | select(.starting) | .id] == ["test:0"])'
fits "starting"
debug select 1 >/dev/null
expect_shown "another one selected" '.playText == "Play" and ([.cards[] | select(.starting) | .id] == ["test:0"])'
expect_shown "over after the wait" '.playText == "Play" and (.cards | all(.starting | not))'
# A window ends it: now with a wait which would not.
stop
GAMESNACK_LAUNCH_WAIT_MS=600000 start
wait_for "the surface" surface_up
expect_shown "the games once more" '.count == 12'
debug select 2 >/dev/null
nav_on
press Return
nav_ended activated
expect_shown "starting by Enter" '.playText == "Starting…"'
start_probe
expect_shown "gone with a window" '.playText == "Play" and (.cards | all(.starting | not))'
stop_probe

# Automatic mode keeps the keys whatever is clicked.
printf '{"output":"winit"%s}\n' "${GAMESNACK_TEST_SETTINGS:+,$GAMESNACK_TEST_SETTINGS}" >"$settings"
wait_for "automatic mode" status_is '.nav'
auto_surface() {
    [[ $(layers gamesnack-keys) == *'"keyboard_interactivity":"Exclusive"'* ]]
}
wait_for "its surface" auto_surface
# Nothing is remapped there.
seen=$(keyboards)
choose source:steam
choose all
click .more
expect_shown "the panel" '.details != null'
click .details.close
expect_shown "closed" '.details == null'
rect "$(chip all)"
passes $((x + w / 2)) $((y - 3))
click .bar.search
expect_ui "searching" '.searching'
enter "game 2"
expect_view "typed" '.ids == ["test:2"]'
click .bar.field.clear
expect_ui "cleared" '(.searching | not) and .search == ""'
passes 100 100
status_is '.nav' || die "a click ended automatic mode"
(($(keyboards) == seen)) || die "automatic mode was remapped"
press Right
expect_view "keys work" '.selected == 1'
printf '{"output":"winit","autoNavigation":false%s}\n' "${GAMESNACK_TEST_SETTINGS:+,$GAMESNACK_TEST_SETTINGS}" >"$settings"
nav_ended setting

# One source which holds everything is no choice: no categories, the search stays.
# (Without favorites or anything ever played, which would be categories.)
stop
rm -f -- "$state"
jq -c 'map(.source = "solo" | .lastPlayed = 0)' "$library" >"$library.tmp"
mv "$library.tmp" "$library"
start
wait_for "the surface" surface_up
expect_shown "no categories to choose from" '.bar.chips == [] and .bar.search != null and .bar.later == null'
around .bar.search "left right above below"
write_library
expect_shown "categories again" '.bar.chips != []'

# Narrow, portrait and small windows. The nested output cannot be resized, so a
# bar of the test reserves what GameSnack shall not have.
mkdir "$work/bar"
cat >"$work/bar/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    component Bar: PanelWindow {
        required property int size
        visible: size > 0
        color: "#202020"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
        exclusiveZone: size
    }

    Bar {
        size: Number(Quickshell.env("BAR_RIGHT"))
        anchors { top: true; bottom: true; right: true }
        implicitWidth: size
    }

    Bar {
        size: Number(Quickshell.env("BAR_BOTTOM"))
        anchors { left: true; right: true; bottom: true }
        implicitHeight: size
    }
}
QML

bar_pid=""
# window WIDTH HEIGHT: what is left for GameSnack.
window() {
    width=$(($1 < out_width ? $1 : out_width))
    height=$(($2 < out_height ? $2 : out_height))
    BAR_RIGHT=$((out_width - width)) BAR_BOTTOM=$((out_height - height)) \
        qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    expect_shown "a window of $width x $height" ".window == {w: $width, h: $height}"
}

# Portrait, very narrow, and low.
for shape in "portrait $((out_height * 9 / 16)) $out_height" "narrow 360 $out_height" "low 800 450"; do
    read -r mode w h <<<"$shape"
    window "$w" "$h"
    sleep 0.3
    debug setCategory all >/dev/null
    debug select 0 >/dev/null
    expect_shown "$mode: laid out" "([.cards[].hit | .x + .w] | max) <= $width and .bar.search != null"
    fits "$mode"
    # What does not fit is reached by the arrows.
    if shows '.bar.later != null'; then
        for _ in {1..5}; do
            click .bar.later
            sleep 0.05
        done
        expect_view "$mode: five steps on" '.category == "source:shortcuts"'
        expect_shown "$mode: the current one in sight" '[.bar.chips[] | select(.marked) | .key] == ["source:shortcuts"]'
        fits "$mode, scrolled"
        around .bar.later "above below right"
        click .bar.earlier
        expect_view "$mode: a step back" '.category == "source:lutris"'
        fits "$mode, a step back"
    elif [[ $mode == narrow ]]; then
        die "$mode: all categories fit"
    fi
    for key in source:steam source:manual all; do
        choose "$key"
        fits "$mode, $key"
    done
    around .bar.search "left above below"
    rect '(.bar.chips[0].rect)'
    passes $((x + w / 2)) $((y - 3))
    passes $((x + w / 2)) $((y + h + 2))
    click .more
    expect_shown "$mode: the panel" '.details != null'
    fits "$mode, with the facts"
    around .details.rect "above"
    click .details.hide
    expect_shown "$mode: the offer" '.toast != null'
    fits "$mode, with the offer"
    offered "$mode"
    around .toast.rect "below"
    click .toast.undo
    expect_shown "$mode: undone" '.toast == null'
    click .details.close
    expect_shown "$mode: closed" '.details == null'
    click .bar.search
    wait_for "$mode: navigation mode" status_is '.nav'
    expect_ui "$mode: the field" '.searching'
    enter "game"
    expect_view "$mode: typed" '.search == "game"'
    fits "$mode, searching"
    expect_shown "$mode: hints" '.hints != null and (.hints.text | test("Esc"))'
    spaced "$mode, searching"
    click .bar.field.clear
    expect_ui "$mode: cleared" '(.searching | not) and .search == ""'
    spaced "$mode"
    press Escape
    nav_ended escape
    kill "$bar_pid"
    wait "$bar_pid" || true
    expect_shown "the whole output again" ".window == {w: $out_width, h: $out_height}"
    width=$out_width height=$out_height
done

stop
log_clean "gamesnack: cannot launch test:6"

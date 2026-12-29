#!/usr/bin/env bash
# The design "modern", inside a nested niri: the shapes of its row in lists of
# several lengths and in windows of several shapes, that empty wallpaper lets
# clicks through while the row moves, the colour taken from the art, when the
# light runs round a button and when it does not, that nothing is drawn once it
# has run, and on screenshots that the text can be read over white, black and
# busy wallpapers. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="grim magick wtype gcc wayland-scanner pkg-config"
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

# Nothing opens a window here, so a launch is given up soon.
export GAMESNACK_DEBUG=1 GAMESNACK_LAUNCH_WAIT_MS=1500
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
art=$XDG_CACHE_HOME/gamesnack/art
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 40

# The first game has the brightest art there is, the second the darkest, the
# third no large picture, the fourth none at all, the fifth only grey. None has
# a logo, so that the titles are text of the design.
magick -size 1920x620 xc:white -quality 100 "$art/0-hero.jpg"
magick -size 1920x620 xc:black -quality 100 "$art/1-hero.jpg"
magick -size 1920x620 gradient:gray80-gray20 -quality 95 "$art/4-hero.jpg"
jq -c 'map(.logo = "") | .[2].hero = "" | .[3].hero = "" | .[3].cover = ""' "$library" >"$work/all.json"

# games COUNT: the first COUNT of them are the library.
games() {
    jq -c ".[0:$1]" "$work/all.json" >"$library.tmp"
    mv "$library.tmp" "$library"
}
games 5

# A pad whose buttons the test presses.
mkfifo "$work/buttons"
exec 8<>"$work/buttons"
export GAMESNACK_PAD=$work/pad
printf '#!/bin/sh\necho "connected 1"\necho ready\nexec cat "%s"\n' "$work/buttons" >"$GAMESNACK_PAD"
chmod +x "$GAMESNACK_PAD"

printf '{"output":"winit","autoNavigation":false,"design":"modern"}\n' >"$settings"

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
width=$out_width height=$out_height

pointer() {
    "$work/vpointer" "$out_width" "$out_height" "$@"
}

s() {
    qs ipc --path "$root/shell" call gamesnack-settings "$@"
}

answer_is() {
    local reply
    reply=$(s "$1" 2>/dev/null) && jq -e "$2" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

# expect_look DESCRIPTION JQ-FILTER: of what is drawn with.
expect_look() {
    local deadline=$((SECONDS + 15))
    until answer_is look "$2"; do
        ((SECONDS < deadline)) || die "$1: $(s look)"
        sleep 0.03
    done
}

# change PATCH JQ-FILTER: and waits until it is saved and in effect.
change() {
    s change "$1" >/dev/null
    local deadline=$((SECONDS + 15))
    until answer_is get "(.busy | not) and .error == \"\" and ($2)"; do
        ((SECONDS < deadline)) || die "setting $1: $(s get)"
        sleep 0.03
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
    local deadline=$((SECONDS + 15))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.03
    done
}

lights() {
    debug lights | grep -m1 '^{'
}

laps() {
    lights | jq .count
}

# dark DESCRIPTION: no light is running.
dark() {
    local deadline=$((SECONDS + 10))
    until [[ $(lights | jq .running) == 0 ]]; do
        ((SECONDS < deadline)) || die "$1: a light does not end: $(lights)"
        sleep 0.05
    done
}

# lit BEFORE QUICK RECT DESCRIPTION: since there were BEFORE laps, one of that
# kind has run round the rectangle {x,y,w,h}.
lit() {
    local deadline=$((SECONDS + 10)) found
    found=".count > $1 and (.started[-(.count - $1):] | any(.quick == $2
        and ((.x - $3.x) | fabs) <= 2 and ((.y - $3.y) | fabs) <= 2
        and ((.w - $3.w) | fabs) <= 2 and ((.h - $3.h) | fabs) <= 2))"
    until lights | jq -e "$found" >/dev/null; do
        ((SECONDS < deadline)) || die "$4: no light round $3: $(lights)"
        sleep 0.03
    done
}

# rect JQ-PATH: of the report.
rect() {
    report | jq -c "$1"
}

# A wallpaper whose colour or picture the test sets.
mkdir "$work/wall"
cat >"$work/wall/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    property color shade: "#304050"
    property string picture: ""

    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-floor"
        color: root.shade

        Image {
            anchors.fill: parent
            source: root.picture
            fillMode: Image.Tile
        }

        MouseArea {
            anchors.fill: parent
            onClicked: mouse => console.info("floor: click " + Math.round(mouse.x) + " " + Math.round(mouse.y))
        }
    }

    IpcHandler {
        target: "wall"

        function color(value: string): void {
            root.picture = "";
            root.shade = value;
        }

        function tiles(path: string): void {
            root.picture = "file://" + path;
        }
    }
}
QML
qs --path "$work/wall" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")
floor_up() { [[ $(layers test-floor) != '[]' ]]; }
wait_for "the wallpaper" floor_up

WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
expect_shown "the games" '.count == 5 and .art == "hero"'
expect_look "the design" '.design == "modern"'

# ------------------------------------------------------------------ the shapes

# The selected card is wide, the largest and in the window; the others are
# upright, never larger the farther they are, and none covers another. The one
# which waits after them is cut by the window's edge.
shape() {
    expect_shown "$1" "
        .selectedId as \$id | (.cards | map(select(.id == \$id))[0]) as \$s
        | \$s != null and \$s.hit.w > \$s.hit.h and \$s.wide.ready
        and (.cards | all(.id == \$id or (.hit.h < \$s.hit.h and .hit.w < .hit.h and .hit.w < \$s.hit.w and .wide == null)))
        and (.cards | all(.hit.x >= 0 and .hit.y >= 0 and .hit.x + .hit.w <= $width and .hit.y + .hit.h <= $height
            and ((.drawn.x - .hit.x) | fabs) < 1 and ((.drawn.w - .hit.w) | fabs) < 1))
        and ([.cards[].hit] | sort_by(.x) | . as \$h | [range(1; length) | \$h[.].x >= \$h[. - 1].x + \$h[. - 1].w] | all)
        and (.selected as \$sel | [.cards[] | {d: (.index - \$sel | fabs), h: .hit.h}] | sort_by(.d)
            | . as \$c | [range(1; length) | \$c[.].h <= \$c[. - 1].h + 1] | all)
        and (.peek == null or .peek.drawn.x + .peek.drawn.w > $width)
        and .play != null and .play.x + .play.w <= $width and .info.y >= 0"
}

# walk WHAT COUNT: at the first game, one in the middle and the last.
walk() {
    local i
    for i in 0 $(($2 / 2)) $(($2 - 1)); do
        debug select "$i" >/dev/null
        expect_shown "$1: game $i" ".selected == $i and .count == $2"
        shape "$1: game $i"
    done
}

for count in 1 2 5 40; do
    games "$count"
    expect_shown "$count games" ".count == $count"
    walk "$count games" "$count"
done
for size in 0.7 1.5; do
    change "{\"cardSize\": $size}" ".cardSize == $size"
    walk "cardSize $size" 40
done
change '{"cardSize": null}' '.cardSize == 1'

games 5
expect_shown "five games" '.count == 5'
# What the wide card shows where pictures are missing.
for pair in "0 hero" "2 cover" "3 generated"; do
    read -r i kind <<<"$pair"
    debug select "$i" >/dev/null
    expect_shown "game $i: $kind" ".selected == $i and (.cards | map(select(.index == $i))[0].wide) == {art: \"$kind\", logo: false, ready: true}"
done

# ------------------------------------------------------------------ windows of other shapes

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

games 40
for window in "portrait $((out_height * 9 / 16)) $out_height" "tiny 640 360" "low 800 450"; do
    read -r mode w h <<<"$window"
    width=$((w < out_width ? w : out_width))
    height=$((h < out_height ? h : out_height))
    BAR_RIGHT=$((out_width - width)) BAR_BOTTOM=$((out_height - height)) \
        qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    expect_shown "$mode: the window" ".window == {w: $width, h: $height}"
    walk "$mode" 40
    # In a low window too there is air around the focus ring.
    if ((height < 450)); then
        expect_shown "$mode: room for the ring" "
            .gap >= 9 and (.selectedId as \$id | (.cards | map(select(.id == \$id))[0].hit) as \$s
            | .bar.chips[0].rect | .y + .h + 8 <= \$s.y)"
    fi
    kill "$bar_pid"
    wait "$bar_pid" || true
    width=$out_width height=$out_height
    expect_shown "$mode: the whole output again" ".window == {w: $width, h: $height}"
done

# ------------------------------------------------------------------ the mask while the row moves

games 5
debug select 0 >/dev/null
expect_shown "the first of five" '.count == 5 and .selected == 0'
shape "the first of five"
nav_on
# Along the top of the wide card, which shrinks at the step: where it is still
# drawn for a moment the mask is already that of the smaller card.
read -r px py < <(report | jq -r '.cards[0].hit | "\(.x + 24 | floor) \(.y + 6 | floor)"')
seen=$(lines "$floor_log" "floor: click $px $py")
press Right
# The mask is committed with the next frame.
wait_for "the step" status_is ".selected == 1"
sleep 0.05
pointer move "$px" "$py" click
wait_for "a click beside the moving row" more_than "$seen" "$floor_log" "floor: click $px $py"

# ------------------------------------------------------------------ the colour of the art

accent() {
    s look | grep -m1 '^{' | jq -r .accent
}
debug select 1 >/dev/null
expect_look "black art has no colour" '.accent == "#9db8ff"'
debug select 4 >/dev/null
expect_look "nor has grey art" '.accent == "#9db8ff"'
debug select 3 >/dev/null
# Without a picture the colour of the card which is drawn for the game.
expect_look "the colour of a drawn card" '.accent != "#9db8ff"'
debug select 2 >/dev/null
expect_shown "game 2" '.selected == 2'
sleep 1
second=$(accent)
[[ $second != "#9db8ff" ]] || die "no colour from a coloured picture"
games 40
debug select 9 >/dev/null
expect_look "the colour of another picture" ".accent != \"#9db8ff\" and .accent != \"$second\""
debug select 2 >/dev/null
expect_look "the same colour again" ".accent == \"$second\""
games 5
expect_shown "five again" '.count == 5'

# ------------------------------------------------------------------ the light

debug select 0 >/dev/null
dark "at rest"
# Navigation mode gives Play the focus, which is no arrival of anything.
expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
before=$(laps)
nav_on
sleep 0.3
(($(laps) == before)) || die "a lap as navigation mode turns on: $(lights)"

before=$(laps)
press Return
lit "$before" true "$(rect .play)" "Enter"
dark "Enter"
expect_ui "the end of the launch" '.launching == ""'

nav_on
dark "Play again"
before=$(laps)
printf 'press a\nrelease a\n' >&8
lit "$before" true "$(rect .play)" "A of the pad"
dark "A of the pad"
expect_ui "the end of the launch" '.launching == ""'

# Without the keys the pointer alone lights what it is on.
pointer move 3 3
before=$(laps)
read -r x y < <(report | jq -r '.more | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
lit "$before" false "$(rect .more)" "the pointer on the facts button"
dark "the pointer on the facts button"
before=$(laps)
pointer move "$x" "$y" click
lit "$before" true "$(rect .more)" "a click on the facts button"
expect_shown "the facts" '.details != null'
dark "the facts"

before=$(laps)
read -r x y < <(report | jq -r '.details.favorite | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
lit "$before" false "$(rect .details.favorite)" "the pointer on Favorite"
before=$(laps)
# Its width changes with what it says.
favorite=$(rect .details.favorite)
pointer move "$x" "$y" click
lit "$before" true "$favorite" "a click on Favorite"
dark "Favorite"
before=$(laps)
read -r x y < <(report | jq -r '.details.close | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
lit "$before" false "$(rect .details.close)" "the pointer on the close button"
pointer move "$x" "$y" click
expect_shown "the facts closed" '.details == null'
dark "closed"

pointer move 3 3
nav_on
before=$(laps)
press Down
lit "$before" true "$(rect '.bar.chips[] | select(.marked) | .rect')" "the next category"
dark "the next category"
before=$(laps)
printf 'press lb\nrelease lb\n' >&8
expect_view "a category back" '.category == "all"'
lit "$before" true "$(rect '.bar.chips[] | select(.marked) | .rect')" "LB of the pad"
dark "LB of the pad"

# The settings button, the page and its rows.
before=$(laps)
read -r x y < <(report | jq -r '.settings | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
lit "$before" false "$(rect .settings)" "the pointer on the settings button"
pointer move 3 3
dark "the settings button"
page() {
    debug page | grep -m1 '^{'
}
page_is() {
    local reply
    reply=$(page 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}
press s
wait_for "the page" page_is '.section == "display"'
press Down
wait_for "a row in focus" page_is '.rows | any(.focused and .id == "design")'
dark "the page"
before=$(laps)
press Down Down Down Down Down
wait_for "a row further down in focus" page_is '.rows | any(.focused and .id == "cardPosition")'
lit "$before" false "$(page | jq -c '.rows[] | select(.id == "cardPosition") | .rect')" "a row in focus"
dark "a row in focus"

# Many steps at once: the lights do not pile up.
press Up Up Up Down Down Down Up Up Up Down Down Down
(($(lights | jq .running) <= 2)) || die "the lights pile up: $(lights)"
dark "after many steps"

# To the last row, which the page has to scroll to: the pointer finds it below.
press Down Down
wait_for "the last row in sight" page_is '.view as $view | .rows
    | any(.focused and .id == "animations" and .rect.y + .rect.h <= $view.y + $view.h)'
dark "the last row"

# ------------------------------------------------------------------ arrivals

# since BEFORE RECT: of the laps round the rectangle since there were BEFORE,
# whether each was quick, in their order: "false", "false true" or nothing.
since() {
    lights | jq -r --argjson at "$2" "(.count - $1) as \$n
        | [(if \$n > 0 then .started[-\$n:][] else empty end)
           | select(((.x - \$at.x) | fabs) <= 2 and ((.y - \$at.y) | fabs) <= 2
                and ((.w - \$at.w) | fabs) <= 2 and ((.h - \$at.h) | fabs) <= 2)
           | .quick | tostring] | join(\" \")"
}

middle() {
    jq -r '"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"' <<<"$1"
}

# arrives RECT WHAT: the pointer coming onto it from the wallpaper runs one lap
# there, and none as it leaves again.
arrives() {
    local x y before
    read -r x y < <(middle "$1")
    pointer move 3 3
    dark "$2: the pointer away"
    before=$(laps)
    pointer move "$x" "$y"
    lit "$before" false "$1" "the pointer on $2"
    sleep 0.3
    [[ $(since "$before" "$1") == false ]] || die "$2: not one lap for one arrival: $(lights)"
    dark "$2"
    before=$(laps)
    pointer move 3 3
    sleep 0.3
    (($(laps) == before)) || die "$2: a lap as the pointer leaves: $(lights)"
}

# rests RECT WHAT: the pointer comes onto it and stays, and its lap has run.
rests() {
    local x y
    read -r x y < <(middle "$1")
    pointer move 3 3
    pointer move "$x" "$y"
    sleep 0.3
    dark "$2"
}

of_page() {
    page | jq -c "$1"
}

# On the settings page, which is open.
arrives "$(of_page .close)" "the close button of the page"
arrives "$(of_page '.tabs[0].rect')" "the current tab"
arrives "$(of_page '.tabs[1].rect')" "another tab"
arrives "$(of_page '.rows[] | select(.id == "animations") | .rect')" "the row animations"
# And back to the top, with the focus on neither of the two rows there.
press Home Down Down
wait_for "the first rows in sight" page_is '.contentY == 0 and (.rows | any(.focused and .id == "light"))'
dark "the top of the page"
for row in monitor design; do
    arrives "$(of_page ".rows[] | select(.id == \"$row\") | .rect")" "the row $row"
done
# The last rows again, for what follows.
press End Up Up
wait_for "the last rows in sight" page_is '.contentY > 0 and (.rows | any(.focused and .id == "cardPosition"))'
dark "the end of the page"
# A button in a row has the lap, not the row which takes the focus with it.
design=$(of_page '.rows[] | select(.id == "design") | .rect')
rests "$(of_page '.rows[] | select(.id == "animations") | .rect')" "the row animations"
before=$(laps)
read -r x y < <(middle "$(of_page '.rows[] | select(.id == "design") | .choices[1].rect')")
pointer move "$x" "$y"
wait_for "the row of the choice in focus" page_is '.rows | any(.focused and .id == "design")'
sleep 0.3
(($(laps) == before + 1)) || die "a choice under the pointer: $(lights)"
[[ -z $(since "$before" "$design") ]] || die "the row has the lap of its choice: $(lights)"
dark "a choice"

# The keys and the pad bring the focus back to the row under a resting pointer.
row=$(of_page '.rows[] | select(.id == "animations") | .rect')
rests "$row" "the row under the pointer"
for way in keys pad; do
    before=$(laps)
    if [[ $way == keys ]]; then press Up; else printf 'press up\nrelease up\n' >&8; fi
    wait_for "$way: the focus away" page_is '.rows | any(.focused and .id == "animations") | not'
    dark "$way: the focus away"
    if [[ $way == keys ]]; then press Down; else printf 'press down\nrelease down\n' >&8; fi
    wait_for "$way: the focus back" page_is '.rows | any(.focused and .id == "animations")'
    lit "$before" false "$row" "$way: the focus on the row under the pointer"
    sleep 0.3
    [[ $(since "$before" "$row") == false ]] || die "$way: not one lap on the row: $(lights)"
    dark "$way: the row"
done
pointer move 3 3
# Up from the last row to the first and on to the tabs, where the keys are on
# the current one.
press Up Up Up Up Up Up Up Up
wait_for "the first row" page_is '.rows | any(.focused and .id == "monitor")'
dark "the first row"
tab=$(of_page '.tabs[0].rect')
before=$(laps)
press Up
wait_for "the tabs" page_is '.focus == "@tabs"'
lit "$before" false "$tab" "the keys on the tabs"
dark "the tabs"
press Escape
wait_for "the page closed" status_is '.settings | not'

# On the shelf, in navigation mode and out of it.
for mode in out in; do
    if [[ $mode == in ]]; then
        nav_on
    else
        expect 0 "" nav off
        wait_for "navigation mode to end" status_is '.nav | not'
    fi
    for path in .play .more .bar.search '.bar.chips[0].rect' '.bar.chips[1].rect' .settings .stow \
        .bar.earlier .bar.later; do
        found=$(rect "$path")
        # No arrows where all categories are in sight.
        [[ $found != null || ($path != .bar.earlier && $path != .bar.later) ]] || continue
        arrives "$found" "$path, navigation mode $mode"
    done
done

# Neither navigation mode nor another game is an arrival at Play under a resting
# pointer.
play=$(rect .play)
rests "$play" "Play under the pointer"
before=$(laps)
expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
nav_on
sleep 0.3
(($(laps) == before)) || die "a lap as navigation mode goes and comes: $(lights)"
press Right
wait_for "the next game" status_is '.selected == 1'
sleep 0.5
[[ -z $(since "$before" "$play") ]] || die "a lap on Play as the game changes under the pointer: $(lights)"
press Left
wait_for "the first game again" status_is '.selected == 0'
pointer move 3 3
dark "the first game again"

# A press which follows at once is the only lap which is left.
more=$(rect .more)
read -r x y < <(middle "$more")
before=$(laps)
pointer move "$x" "$y" click
expect_shown "the facts" '.details != null'
sleep 0.3
[[ $(since "$before" "$more") =~ ^(false\ )?true$ ]] || die "arriving and pressing: $(lights)"
dark "arriving and pressing"

for button in favorite hide close; do
    arrives "$(rect ".details.$button")" "$button in the facts"
done

# A button which comes under a resting pointer: the pointer at the right end of
# "Unfavorite", which as "Favorite" is narrower, so that "Hide" moves there.
game_id=$(report | jq -r .selectedId)
shows '.details.icon == "star"' || debug toggleFavorite "$game_id" >/dev/null
expect_shown "a favorite" '.details.icon == "star"'
read -r x y < <(report | jq -r '.details.favorite | "\(.x + .w - 3 | floor) \(.y + .h / 2 | floor)"')
pointer move 3 3
pointer move "$x" "$y"
sleep 0.3
dark "the end of Unfavorite"
before=$(laps)
debug toggleFavorite "$game_id" >/dev/null
expect_shown "no favorite" '.details.icon == "star-outline"'
hide=$(rect .details.hide)
jq -e --argjson x "$x" '.x <= $x and .x + .w > $x' <<<"$hide" >/dev/null || die "Hide is not under the pointer: $(report)"
sleep 0.5
[[ -z $(since "$before" "$hide") ]] || die "a lap on what came under a resting pointer: $(lights)"
press Escape
expect_shown "the facts closed" '.details == null'

# A cover which the pointer selects has its lap round it.
read -r x y < <(report | jq -r '.cards[] | select(.index == 1) | .hit | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move 3 3
dark "before a cover"
before=$(laps)
pointer move "$x" "$y" wait 100 move $((x + 2)) "$y"
wait_for "the cover selected" status_is '.selected == 1'
sleep 0.3
(($(laps) == before + 1)) || die "a cover selected by the pointer: $(lights)"
pointer move 3 3
debug select 0 >/dev/null
dark "the first game"
press s
wait_for "the page" page_is '.section == "display"'

# ------------------------------------------------------------------ at rest

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
(($(frames) > 0)) || die "no frames were counted at all"
press Escape
wait_for "the page closed" status_is '.settings | not'
expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
pointer move 3 3
nav_on
dark "before the rest"
sleep 2
drew=$(frames)
sleep 4
printf 'modern at rest with Play lit: %d frames in 4 s\n' $(($(frames) - drew))
(($(frames) == drew)) || die "frames were drawn at rest"

# ------------------------------------------------------------------ without animations

change '{"animations": false}' '.animations == false'
dark "animations off"
before=$(laps)
press Right Left Down Up
pointer move 3 3
read -r x y < <(report | jq -r '.more | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
pointer move "$x" "$y" click
expect_shown "the facts" '.details != null'
press Escape
press Return
expect_ui "the end of the launch" '.launching == ""'
printf 'press a\nrelease a\n' >&8
sleep 1
(($(laps) == before)) || die "a light ran without animations: $(lights)"

change '{"animations": null}' '.animations == true'

# ------------------------------------------------------------------ where the glow stays

# Over the wallpaper alone, so that nothing else changes beside a button.
change '{"backdrop": 0}' '.backdrop == 0'
qs ipc --path "$work/wall" call wall color '#304050' >/dev/null 2>&1

settled() {
    local deadline=$((SECONDS + 20))
    grim "$work/before.png"
    while :; do
        sleep 0.4
        grim "$work/after.png"
        ! cmp -s "$work/before.png" "$work/after.png" || return 0
        ((SECONDS < deadline)) || die "the surface keeps changing"
        mv "$work/after.png" "$work/before.png"
    done
}

# beside RECT FILE: a few pixels just left of the rectangle {x,y,w,h}.
beside() {
    local x y h
    read -r x y h < <(jq -r '"\(.x | floor) \(.y | floor) \(.h | floor)"' <<<"$1")
    grim -g "$((x - 5)),$((y + h / 2 - 4)) 3x8" "$2"
}

# differ ONE OTHER: how many pixels of two pictures do.
differ() {
    magick compare -metric AE "$1" "$2" null: 2>&1 | awk '{ print int($1) }' || true
}

debug select 0 >/dev/null
expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
pointer move 3 3
dark "the pointer away"
settled
play=$(rect .play)
beside "$play" "$work/without.png"
nav_on
dark "the keys on the row"
settled
beside "$play" "$work/keys.png"
(($(differ "$work/without.png" "$work/keys.png") == 0)) || die "Play glows although the keys are on the row"
read -r x y < <(report | jq -r '.play | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
pointer move "$x" "$y"
dark "the pointer on Play"
settled
beside "$play" "$work/hover.png"
(($(differ "$work/without.png" "$work/hover.png") > 0)) || die "no glow around Play under the pointer"
pointer move 3 3
# The current category is tinted, not glowing: beside it the same as when
# another one is.
dark "the pointer away again"
settled
all=$(rect '.bar.chips[0].rect')
beside "$all" "$work/current.png"
press Down
expect_view "the next category" '.category != "all"'
dark "the next category"
settled
beside "$all" "$work/other.png"
(($(differ "$work/current.png" "$work/other.png") == 0)) || die "the current category glows"
press Up
expect_view "all again" '.category == "all"'

# ------------------------------------------------------------------ text which can be read

# Of each pixel of a picture, sorted.
luminance() {
    magick png:- -depth 8 txt:- | LC_ALL=C awk '
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        NR > 1 { split($2, v, /[(),]/); print 0.2126 * lin(v[2]) + 0.7152 * lin(v[3]) + 0.0722 * lin(v[4]) }' |
        LC_ALL=C sort -g
}

# readable DESCRIPTION COLOUR X Y W H RANK: text of that colour against the
# background there, as WCAG has it, is at least 4.5:1. RANK picks the pixel of
# the background which is taken: near 1 the brightest, near 0 the darkest.
readable() {
    local ink ground ratio
    ink=$(magick -size 1x1 "xc:$2" png:- | luminance)
    ground=$(grim -g "$3,$4 $5x$6" - | luminance |
        awk -v rank="$7" '{ a[NR] = $1 } END { n = int(NR * rank); print a[n < 1 ? 1 : n] }')
    ratio=$(awk -v a="$ink" -v b="$ground" 'BEGIN { if (a < b) { t = a; a = b; b = t } printf "%.2f", (a + 0.05) / (b + 0.05) }')
    printf '%s: contrast %s:1\n' "$1" "$ratio"
    awk -v r="$ratio" 'BEGIN { exit !(r >= 4.5) }' || die "$1: contrast $ratio"
}

expect 0 "" nav off
wait_for "navigation mode to end" status_is '.nav | not'
pointer move 3 3
magick -size 40x40 xc:white -fill black -draw "rectangle 0,0 19,19" -draw "rectangle 20,20 39,39" "$work/busy.png"
# The two dim colour and the bright one of the design's text.
text='#f7f7fb' dim='#dcdce8' accent_text='#0b0b12'

for wall in white black busy; do
    case $wall in
        white) qs ipc --path "$work/wall" call wall color '#ffffff' >/dev/null 2>&1 ;;
        black) qs ipc --path "$work/wall" call wall color '#000000' >/dev/null 2>&1 ;;
        busy) qs ipc --path "$work/wall" call wall tiles "$work/busy.png" >/dev/null 2>&1 ;;
    esac
    # White art, black art and coloured art.
    for game in 0 1 2; do
        debug select "$game" >/dev/null
        expect_shown "game $game" ".shown == \"sample:$game\""
        for backdrop in 0 0.25 0.5 0.75 1; do
            change "{\"backdrop\": $backdrop}" ".backdrop == $backdrop"
            settled
            what="wallpaper $wall, game $game, backdrop $backdrop"
            # The pane of the facts, along its top, above the words.
            read -r x y w < <(report | jq -r '.info | "\(.x | floor) \(.y | floor) \(.w | floor)"')
            readable "$what, facts" "$dim" $((x + 16)) $((y + 3)) 80 3 0.99
            # A category which is not the current one, inside its chip.
            read -r x y h < <(report | jq -r '.bar.chips[1].rect | "\(.x | floor) \(.y | floor) \(.h | floor)"')
            readable "$what, a chip" "$dim" $((x + 7)) $((y + h / 2)) 4 2 0.99
            # The current one, tinted.
            read -r x y h < <(report | jq -r '.bar.chips[0].rect | "\(.x | floor) \(.y | floor) \(.h | floor)"')
            readable "$what, the current chip" "$text" $((x + 7)) $((y + h / 2)) 4 2 0.99
        done
        read -r x y h < <(report | jq -r '.play | "\(.x | floor) \(.y | floor) \(.h | floor)"')
        readable "wallpaper $wall, game $game, Play" "$accent_text" $((x + 8)) $((y + h / 2)) 4 2 0.01
        # The wide card beside its title, which is large text on the art.
        read -r x y h < <(report | jq -r '.selected as $i | .cards[] | select(.index == $i)
            | "\(.hit.x | floor) \(.hit.y | floor) \(.hit.h | floor)"')
        readable "wallpaper $wall, game $game, the card" "$text" $((x + 6)) $((y + h * 3 / 4)) 6 6 0.99
    done
done
change '{"backdrop": null}' '.backdrop == 0.5'

# The panels, over white.
qs ipc --path "$work/wall" call wall color '#ffffff' >/dev/null 2>&1
debug select 0 >/dev/null
nav_on
press i
expect_shown "the facts" '.details != null'
settled
read -r x y < <(report | jq -r '.details.rect | "\(.x | floor) \(.y | floor)"')
readable "the facts panel" "$dim" $((x + 4)) $((y + 40)) 4 30 0.99
press Escape
expect_shown "the facts closed" '.details == null'
press s
wait_for "the page" page_is '.section == "display"'
settled
read -r x y h < <(page | jq -r '.rows[] | select(.id == "design") | .rect | "\(.x | floor) \(.y | floor) \(.h | floor)"')
readable "the settings page" "$dim" $((x + 8)) $((y + h / 2)) 4 4 0.99
page_is '.tabs | map(.rect.y) | unique | length == 1' || die "the sections take several lines: $(page)"

# ------------------------------------------------------------------ panels nothing shows through

# unchanged DESCRIPTION RECT: a panel looks the same over white and over black.
unchanged() {
    local x y w h
    read -r x y w h < <(jq -r '"\(.x + .w / 8 | floor) \(.y + .h / 8 | floor) \(.w * 3 / 4 | floor) \(.h * 3 / 4 | floor)"' <<<"$2")
    qs ipc --path "$work/wall" call wall color '#ffffff' >/dev/null 2>&1
    settled
    grim -g "$x,$y ${w}x$h" "$work/white.png"
    qs ipc --path "$work/wall" call wall color '#000000' >/dev/null 2>&1
    settled
    grim -g "$x,$y ${w}x$h" "$work/black.png"
    (($(differ "$work/white.png" "$work/black.png") == 0)) || die "$1: what is under it shows through"
}

change '{"backdrop": 0}' '.backdrop == 0'
unchanged "the settings page" "$(page | jq -c .rect)"
press Escape
wait_for "the page closed" status_is '.settings | not'
press i
expect_shown "the facts" '.details != null'
unchanged "the facts panel" "$(rect .details.rect)"
press h
expect_shown "the message" '.toast != null'
press Escape
expect_shown "the facts closed" '.details == null and .toast != null'
unchanged "the message" "$(rect .toast.rect)"
press u
expect_shown "nothing hidden" '.toast == null'
change '{"backdrop": null}' '.backdrop == 0.5'

log_clean "gamesnack: library: " "gamesnack: activate "
stop

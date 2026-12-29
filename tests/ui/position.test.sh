#!/usr/bin/env bash
# "cardPosition" at "top", in each design, inside a nested niri, in windows of
# 1920x1080, 1280x720 and 640x360: from the top come the categories, the line,
# the covers, the logo and the facts, the buttons and the hints, and nothing lies
# over anything else or leaves the window; at the ends of both sizes, with the
# facts and the search field open, with a hidden game and with an empty library.
# Switching works while it runs, "bottom" comes back as it was, a click on a
# category, a cover and Play lands on what is shown, and a bar at the top is kept
# clear of. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wayland-scanner gcc pkg-config wtype"
enter_nested "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

export GAMESNACK_DEBUG=1 GAMESNACK_LAUNCH_WAIT_MS=1000
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 12
cp "$library" "$work/library.json"

report() {
    debug report | grep -m1 '^{'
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
        rescale
        sleep 0.03
    done
}

# set_to PATCH: changes the settings as the page does, and waits until they are
# in effect.
set_to() {
    qs ipc --path "$root/shell" call gamesnack-settings change "$1" >/dev/null
    local deadline=$((SECONDS + 10)) reply
    until reply=$(qs ipc --path "$root/shell" call gamesnack-settings get | grep -m1 '^{') &&
        jq -e '(.busy | not) and .error == "" and .ignored == []' <<<"$reply" >/dev/null; do
        ((SECONDS < deadline)) || die "setting $1: $reply"
        sleep 0.03
    done
}

select_game() {
    debug select "$1" >/dev/null
    expect_shown "game $1" ".selected == $1 and .shown == .selectedId"
}

# The scale at which the output has 1920 x 1080 to give, whatever size the
# parent compositor gives the nested window.
rescale() {
    local scale
    scale=$(niri msg --json outputs | jq -r '
        .winit | .modes[.current_mode] as $mode
        | ([1, ($mode.width / 1920 * 20 | floor) / 20, ($mode.height / 1080 * 20 | floor) / 20] | min) as $scale
        | if .logical.scale == $scale then empty else $scale end')
    [[ -z $scale ]] || niri msg output winit scale "$scale" >/dev/null
}

mkdir "$work/bar"
cat >"$work/bar/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: whole
        color: "transparent"
        mask: Region {}
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-whole"
        anchors { top: true; bottom: true; left: true; right: true }
    }

    component Bar: PanelWindow {
        required property int size
        visible: size > 0
        color: "#202020"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-bar"
        exclusiveZone: size
    }

    // As that of DankMaterialShell.
    Bar {
        size: Number(Quickshell.env("BAR_TOP"))
        anchors { left: true; right: true; top: true }
        implicitHeight: size
    }

    Bar {
        size: Math.max(0, whole.width - Number(Quickshell.env("WINDOW_WIDTH")))
        anchors { top: true; bottom: true; right: true }
        implicitWidth: size
    }

    Bar {
        size: Math.max(0, whole.height - Number(Quickshell.env("BAR_TOP")) - Number(Quickshell.env("WINDOW_HEIGHT")))
        anchors { left: true; right: true; bottom: true }
        implicitHeight: size
    }
}
QML

app="" bar_pid=""
width=0 height=0 bar_top=0
# window WIDTH HEIGHT [TOP]: what is left for GameSnack, below a bar of TOP.
window() {
    [[ -z $bar_pid ]] || { kill "$bar_pid" && wait "$bar_pid" || true; }
    width=$1 height=$2 bar_top=${3-0}
    BAR_TOP=$bar_top WINDOW_WIDTH=$width WINDOW_HEIGHT=$height qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    # Before the start there is nothing to ask.
    [[ -z $app ]] || expect_shown "a window of $width x $height" ".window == {w: $width, h: $height}"
}

# The order from the top, and everything in sight and nothing over anything
# else. The covers have a common top line, in "modern" a common middle.
turned() {
    local line='[.cards[].hit.y] | max - min <= 1'
    [[ $design != modern ]] || line='[.cards[].hit | .y + .h / 2] | max - min <= 1'
    expect_shown "$1" "
        def inside: .x >= 0 and .y >= 0 and .x + .w <= $width and .y + .h <= $height;
        def below(\$y): . == null or .y >= \$y;
        .window == {w: $width, h: $height}
        and ([.cards[] | select(.index == \$r.selected)] | length) == 1
        and (.cards | all(.hit | inside))
        and ($line)
        and ([.cards[].hit] | sort_by(.x) | . as \$c | [range(1; length) | \$c[.].x >= \$c[. - 1].x + \$c[. - 1].w] | all)
        and ([.cards[] | select(.ring != null) | . as \$s | (.drawn.y - .ring.reach >= 1
            and (\$r.cards | all(.index == \$s.index or .hit.x + .hit.w <= \$s.drawn.x - \$s.ring.reach
                or .hit.x >= \$s.drawn.x + \$s.drawn.w + \$s.ring.reach)))] | all)
        and (([.bar.search, .bar.earlier, .bar.chips[].rect, .bar.later, .bar.field.rect, .settings, .stow]
                | map(select(. != null))) as \$bar
            | (\$bar | length) > 0 and (\$bar | all(inside))
            and ([\$bar[] | .y] | min) >= ($height * 0.025 | floor)
            and (([\$bar[] | .y + .h] | max) as \$under
                | (.scroll | below(\$under + 3))
                and ((if .scroll == null then \$under else .scroll.y + .scroll.h end) as \$line
                    | ([.cards[] | .hit.y] + [.cards[] | select(.ring != null) | .drawn.y - .ring.reach - 1]
                        | min) >= \$line)))
        and (([.cards[] | .hit.y + .hit.h] + [.cards[] | select(.ring != null) | .drawn.y + .drawn.h + .ring.reach]
                | max) as \$row
            | (.info.h == 0 or (.info.y >= \$row)) and ([.play, .more] | all(below(\$row))))
        and (.play == null or ((.play | inside) and (.more | inside) and .info.y + .info.h <= .play.y))
        and (.hints == null or ((.hints.rect | inside)
            and ([.play, .more, .info] | map(select(. != null and .h > 0) | .y + .h) | all(. <= \$r.hints.rect.y))))"
}

# The panel with the facts, below the categories and above the hints.
panel_between() {
    press i
    expect_shown "$1: the panel" "
        .details != null and .details.rect.x >= 0 and .details.rect.x + .details.rect.w <= $width
        and .details.rect.y >= ([.bar.chips[].rect | .y + .h] | max)
        and .details.rect.y + .details.rect.h <= (.hints.rect.y // $height) and (.details.rect.h > 0)
        and ([.details.favorite, .details.hide, .details.close]
            | all(.y >= \$r.details.rect.y and .y + .h <= \$r.details.rect.y + \$r.details.rect.h))
        and (.play as \$p | .details.rect
            | .x >= \$p.x + \$p.w or .y + .h <= \$p.y or .y >= \$p.y + \$p.h or \$r.more.x + \$r.more.w <= .x)"
    press Escape
    expect_shown "$1: the panel gone" '.details == null'
}

# Of the covers, the button, the line and the gear.
places() {
    report | jq -c '{cards: [.cards[] | [.index, .hit.x, .hit.y, .hit.w, .hit.h]], play: .play.y,
        scroll: .scroll.y, gear: .settings.y}'
}

window 1920 1080
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "the art" shows '.count == 12 and .art == "hero"'
expect_shown "the first window" ".window == {w: $width, h: $height}"
nav_on

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

for design in classic dms modern; do
    set_to "{\"design\": \"$design\", \"cardPosition\": null}"
    for shape in "1920 1080" "1280 720" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h"
        name="$design ${w}x$h"
        set_to '{"cardPosition": null}'
        select_game 5
        expect_shown "$name: not at the bottom" "([.cards[].hit.y] | min) > $h * 0.3"
        before=$(places)
        set_to '{"cardPosition": "top"}'
        turned "$name"
        expect_shown "$name: not at the top" "([.cards[].hit.y] | min) < $h * 0.3 and .settings.y < $h * 0.1"
        # And back as it was.
        set_to '{"cardPosition": "bottom"}'
        expect_shown "$name: not back to $before" "$before == {cards: [\$r.cards[] | [.index, .hit.x, .hit.y, .hit.w, .hit.h]],
            play: .play.y, scroll: .scroll.y, gear: .settings.y}"
        set_to '{"cardPosition": "top"}'

        for pair in "null null" "1.5 1.5" "0.7 0.7" "1.5 0.7" "0.7 1.5"; do
            read -r other chosen <<<"$pair"
            set_to "{\"cardSize\": $other, \"selectedSize\": $chosen}"
            for game in 0 5 11; do
                select_game "$game"
                turned "$name, $pair, game $game"
            done
            select_game 5
            panel_between "$name, $pair"
            turned "$name, $pair, after the panel"
        done
        set_to '{"cardSize": null, "selectedSize": null}'

        press slash
        enter "a"
        expect_shown "$name: the field" '.bar.field != null and .count > 0'
        turned "$name, searching"
        enter "zzzz"
        expect_shown "$name: nothing found" '.count == 0 and .empty'
        expect_shown "$name: what is left" "(.cards | length) == 0 and .settings != null and .bar.field != null
            and .settings.y < $h * 0.1"
        press Escape
        expect_shown "$name: all again" '.count == 12 and .bar.field == null and .hints != null'
    done
done

# A hidden game: the message is in sight and over nothing else.
window 1920 1080
for design in dms modern; do
    set_to "{\"design\": \"$design\"}"
    for shape in "1920 1080" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h"
        select_game 5
        # As the facts panel hides it, which offers the way back.
        press i h Escape
        expect_shown "$design ${w}x$h: the message" "
            def apart(\$o): \$o == null or .x + .w <= \$o.x or \$o.x + \$o.w <= .x or .y + .h <= \$o.y or \$o.y + \$o.h <= .y;
            .toast != null and (.toast.rect | .x >= 0 and .y >= 0 and .x + .w <= $w and .y + .h <= $h
                and ([\$r.cards[].hit, \$r.hints.rect, \$r.settings, \$r.stow] | all(. as \$o | \$r.toast.rect | apart(\$o))))"
        press u
        expect_shown "$design: it is back" '.count == 12'
    done
done

# Below a bar at the top the surface starts, at the ends of both sizes as well.
for design in classic dms modern; do
    set_to "{\"design\": \"$design\"}"
    for shape in "1920 1040" "1280 720" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h" 40
        for size in null 1.5 0.7; do
            set_to "{\"cardSize\": $size, \"selectedSize\": $size}"
            select_game 5
            turned "$design ${w}x$h below a bar, $size"
        done
        set_to '{"cardSize": null, "selectedSize": null}'
    done
done

# And there a click lands on what is shown.
design=dms
set_to '{"design": "dms"}'
window 1920 1040 40
nav_ended_before=$(lines "$log" "nav off")
press Escape
wait_for "navigation mode to end" more_than "$nav_ended_before" "$log" "nav off"
read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
# click JQ-PATH: in its middle, below the bar.
click() {
    local x y
    read -r x y < <(report | jq -r "$1 | \"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)\"")
    "$work/vpointer" "$out_width" "$out_height" move "$x" $((y + bar_top)) click
}
for position in bottom top; do
    set_to "{\"cardPosition\": \"$position\"}"
    select_game 0
    expect_ui "the end of a launch" '.launching == ""'
    for category in recent all; do
        click "(.bar.chips[] | select(.key == \"$category\") | .rect)"
        expect_shown "$position: the click on $category" ".bar.chips | any(.key == \"$category\" and .marked)"
    done
    select_game 0
    seen=$(lines "$log" "gamesnack: activate 2")
    click '(.cards[] | select(.index == 2) | .hit)'
    wait_for "$position: the click on a cover" more_than "$seen" "$log" "gamesnack: activate 2"
    expect_ui "the end of its launch" '.launching == ""'
    expect_shown "$position: selected" '.selected == 2 and .shown == .selectedId'
    seen=$(lines "$log" "gamesnack: activate 2")
    click .play
    wait_for "$position: the click on Play" more_than "$seen" "$log" "gamesnack: activate 2"
    expect_ui "the end of its launch" '.launching == ""'
done

# Nothing is drawn at rest.
window 1280 720
select_game 3
sleep 2
before=$(frames)
sleep 4
printf 'at the top, at rest: %d frames in 4 s\n' $(($(frames) - before))
(($(frames) == before)) || die "frames were drawn at rest"

# An empty library: the way to the settings is there.
nav_on

# The light goes with the selected cover to the top.
design=modern
window 1920 1080
set_to '{"design": "modern", "cardPosition": "top", "light": "breathe"}'
select_game 3
expect_shown "the light at the top" ".selected == 3"
breath_on_card() {
    local lit
    lit=$(qs ipc --path "$root/shell" call gamesnack-settings breath | grep -m1 '^{')
    report | jq -e --argjson lit "$lit" '.selected as $s | [.cards[] | select(.index == $s) | .hit][0] as $hit
        | $lit.cover and ($lit.rect.x - $hit.x | fabs) <= 2 and ($lit.rect.y - $hit.y | fabs) <= 2
            and ($lit.rect.w - $hit.w | fabs) <= 2 and ($lit.rect.h - $hit.h | fabs) <= 2' >/dev/null
}
wait_for "the selected cover to breathe at the top" breath_on_card
set_to '{"light": null}'

# A tall window: the settings page hangs below the row, or stands on it.
set_to '{"design": "dms"}'
window 600 1000
select_game 5
press s
# page_box JQ-FILTER: of the page's panel, with the report as $r.
page_box() {
    local page reply
    page=$(debug page 2>/dev/null | grep -m1 '^{') && reply=$(report 2>/dev/null) &&
        jq -e --argjson r "$reply" ".section == \"display\" and (.rect | $1)" <<<"$page" >/dev/null
}
wait_for "the page below the row" page_box '.y >= ([$r.cards[].hit | .y + .h] | max) and .y + .h <= 1000 and .h > 300'
set_to '{"cardPosition": "bottom"}'
wait_for "the page on the row" page_box '.y >= 0 and .y + .h <= ([$r.cards[].hit.y] | min) and .h > 300'
press Escape
expect_ui "the page gone" '.settings | not'

set_to '{"cardPosition": "top"}'
printf '[]\n' >"$library"
for design in classic dms modern; do
    set_to "{\"design\": \"$design\"}"
    for shape in "1920 1080" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h"
        expect_shown "$design ${w}x$h: empty" "
            .empty and .count == 0 and (.cards | length) == 0 and .play == null
            and .settings != null and .settings.y >= 0 and .settings.y < $h * 0.15
            and (.hints == null or .settings.y + .settings.h <= .hints.rect.y)"
    done
done

press Escape
nav_ended escape
kill "$bar_pid"
wait "$bar_pid" || true
stop
log_clean

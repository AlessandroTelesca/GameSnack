#!/usr/bin/env bash
# The sizes of the covers, in each design, inside a nested niri, in windows of
# 1920x1080, 1280x720, 640x360 and a tall one: with nothing set every cover is
# where it was before there were two sizes; "cardSize" changes the covers which
# are not selected and "selectedSize" the selected one, which without a value
# follows the other; and at the ends of these nothing lies over anything else or
# leaves the window, and the ring keeps clear of the covers beside it. Nothing is
# drawn at rest. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 12

# Of the covers, the play button, the line under the row and the gear, before
# the settings (commit 109f2fc), with the first and the sixth game selected.
# Nothing of it follows from the width of a text.
declare -A was
was["classic 1920x1080 0"]='{"cards":[[0,106,629,246,370],[1,374,696,202,303],[2,598,696,202,303],[3,822,696,202,303],[4,1046,696,202,303]],"play":475,"scroll":1023,"gear":563}'
was["classic 1920x1080 5"]='{"cards":[[2,106,696,202,303],[3,330,696,202,303],[4,554,696,202,303],[5,778,629,246,370],[6,1046,696,202,303]],"play":475,"scroll":1023,"gear":563}'
was["classic 1280x720 0"]='{"cards":[[0,70,421,163,245],[1,248,465,134,201],[2,397,465,134,201],[3,546,465,134,201],[4,695,465,134,201]],"play":319,"scroll":682,"gear":377}'
was["classic 1280x720 5"]='{"cards":[[2,70,465,134,201],[3,219,465,134,201],[4,368,465,134,201],[5,517,421,163,245],[6,695,465,134,201]],"play":319,"scroll":682,"gear":377}'
was["classic 640x360 0"]='{"cards":[[0,35,199,82,123],[1,124,221,67,101],[2,198,221,67,101],[3,272,221,67,101],[4,346,221,67,101]],"play":122,"scroll":330,"gear":166}'
was["classic 640x360 5"]='{"cards":[[2,35,221,67,101],[3,109,221,67,101],[4,183,221,67,101],[5,257,199,82,123],[6,346,221,67,101]],"play":122,"scroll":330,"gear":166}'
was["dms 1920x1080 0"]='{"cards":[[0,106,629,246,370],[1,374,696,202,303],[2,598,696,202,303],[3,822,696,202,303],[4,1046,696,202,303]],"play":487,"scroll":1023,"gear":562}'
was["dms 1920x1080 5"]='{"cards":[[2,106,696,202,303],[3,330,696,202,303],[4,554,696,202,303],[5,778,629,246,370],[6,1046,696,202,303]],"play":487,"scroll":1023,"gear":562}'
was["dms 1280x720 0"]='{"cards":[[0,70,421,163,245],[1,248,465,134,201],[2,397,465,134,201],[3,546,465,134,201],[4,695,465,134,201]],"play":317,"scroll":682,"gear":373}'
was["dms 1280x720 5"]='{"cards":[[2,70,465,134,201],[3,219,465,134,201],[4,368,465,134,201],[5,517,421,163,245],[6,695,465,134,201]],"play":317,"scroll":682,"gear":373}'
was["dms 640x360 0"]='{"cards":[[0,35,199,82,123],[1,124,221,67,101],[2,198,221,67,101],[3,272,221,67,101],[4,346,221,67,101]],"play":116,"scroll":330,"gear":160}'
was["dms 640x360 5"]='{"cards":[[2,35,221,67,101],[3,109,221,67,101],[4,183,221,67,101],[5,257,199,82,123],[6,346,221,67,101]],"play":116,"scroll":330,"gear":160}'
was["modern 1920x1080 0"]='{"cards":[[0,106,599,693,400],[1,817,647,202,303],[2,1037,665,178,267],[3,1233,681,158,236],[4,1409,693,141,212],[5,1568,702,129,194]],"play":439,"scroll":1023,"gear":531}'
was["modern 1920x1080 5"]='{"cards":[[4,106,647,202,303],[5,326,599,693,400],[6,1037,647,202,303],[7,1257,665,178,267],[8,1453,681,158,236],[9,1629,693,141,212]],"play":439,"scroll":1023,"gear":531}'
was["modern 1280x720 0"]='{"cards":[[0,70,401,460,265],[1,542,433,134,201],[2,688,445,118,177],[3,818,455,105,157],[4,935,463,94,141],[5,1041,469,86,129]],"play":296,"scroll":682,"gear":356}'
was["modern 1280x720 5"]='{"cards":[[4,70,433,134,201],[5,216,401,460,265],[6,688,433,134,201],[7,834,445,118,177],[8,964,455,105,157],[9,1081,463,94,141]],"play":296,"scroll":682,"gear":356}'
was["modern 640x360 0"]='{"cards":[[0,35,203,206,119],[1,252,212,67,101],[2,330,218,59,89],[3,400,223,52,79],[4,463,227,47,71],[5,521,230,43,65]],"play":110,"scroll":330,"gear":163}'
was["modern 640x360 5"]='{"cards":[[4,35,212,67,101],[5,113,203,206,119],[6,330,212,67,101],[7,408,218,59,89],[8,478,223,52,79],[9,541,227,47,71]],"play":110,"scroll":330,"gear":163}'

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

    Bar {
        size: Math.max(0, whole.width - Number(Quickshell.env("WINDOW_WIDTH")))
        anchors { top: true; bottom: true; right: true }
        implicitWidth: size
    }

    Bar {
        size: Math.max(0, whole.height - Number(Quickshell.env("WINDOW_HEIGHT")))
        anchors { left: true; right: true; bottom: true }
        implicitHeight: size
    }
}
QML

bar_pid=""
width=0 height=0
# window WIDTH HEIGHT: what is left for GameSnack.
window() {
    [[ -z $bar_pid ]] || { kill "$bar_pid" && wait "$bar_pid" || true; }
    width=$1 height=$2
    WINDOW_WIDTH=$width WINDOW_HEIGHT=$height qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    expect_shown "a window of $width x $height" ".window == {w: $width, h: $height}"
}

# Everything in sight and nothing over anything else: the facts, the button, the
# categories, the covers, the line under them and the hints, from the top.
sound() {
    expect_shown "$1" "
        def inside: .x >= 0 and .y >= 0 and .x + .w <= $width and .y + .h <= $height;
        .window == {w: $width, h: $height}
        and ([.cards[] | select(.index == \$r.selected)] | length) == 1
        and (.cards | all(.hit | inside))
        and ([.cards[].hit] | sort_by(.x) | . as \$c | [range(1; length) | \$c[.].x >= \$c[. - 1].x + \$c[. - 1].w] | all)
        and (.cards | all((.drawn.x - .hit.x | fabs) < 1 and (.drawn.y - .hit.y | fabs) < 1
            and (.drawn.w - .hit.w | fabs) < 1 and (.drawn.h - .hit.h | fabs) < 1))
        and .info.y >= 0 and .info.y + .info.h <= .play.y
        and ([.bar.search, .bar.earlier, .bar.chips[].rect, .bar.later, .play, .more, .settings, .stow, .hints.rect]
            | map(select(. != null)) | all(inside))
        and (.bar.chips[0].rect as \$bar | .play.y + .play.h < \$bar.y and \$bar.y + \$bar.h < ([.cards[].hit.y] | min)
            and ([.cards[] | select(.ring != null)
                | .drawn.y - .ring.reach - \$bar.y - \$bar.h >= 1
                  and .drawn.y + .drawn.h + .ring.reach <= (\$r.scroll.y // \$r.hints.rect.y)] | all))
        # The ring keeps clear of the covers beside it.
        and ([.cards[] | select(.ring != null) | . as \$s | \$r.cards[] | select(.index != \$s.index)
            | .hit.x + .hit.w <= \$s.drawn.x - \$s.ring.reach
              or .hit.x >= \$s.drawn.x + \$s.drawn.w + \$s.ring.reach] | all)
        and (.scroll == null or (.scroll.y >= ([.cards[].hit | .y + .h] | max)
            and .hints.rect.y >= .scroll.y + .scroll.h))"
}

# The facts, with their buttons within the panel.
panel_whole() {
    press i
    expect_shown "$1: the panel" "
        .details != null and .details.rect.x >= 0 and .details.rect.y >= 0
        and .details.rect.x + .details.rect.w <= $width and .details.rect.y + .details.rect.h <= $height
        and ([.details.favorite, .details.hide, .details.close]
            | all(.y >= \$r.details.rect.y and .y + .h <= \$r.details.rect.y + \$r.details.rect.h))"
    press Escape
    expect_shown "$1: the panel gone" '.details == null'
}

# Of each cover its size, by its place from the selected one.
sizes() {
    report | jq -c '.selected as $s | [.cards[] | {key: (.index - $s | tostring), value: [.hit.w, .hit.h]}]
        | from_entries'
}

# The room between the selected cover and the one before and the one after it,
# null where there is none.
beside() {
    report | jq -c '.selected as $s | [.cards[] | select(.index == $s)][0].hit as $h
        | [([.cards[] | select(.index == $s - 1) | $h.x - .hit.x - .hit.w][0]),
           ([.cards[] | select(.index == $s + 1) | .hit.x - $h.x - $h.w][0])]'
}

# true_of WHAT JQ-FILTER JSON...: of $a[0], $a[1], ...
true_of() {
    local what=$1 filter=$2
    shift 2
    printf '%s\n' "$@" | jq -es ". as \$a | $filter" >/dev/null || die "$what: $*"
}

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}

# Alike in both, at every place which both have: all of them, or the others.
# Which places there are follows from how far the row has moved.
alike='($a[0] | keys) as $k | ($a[1] | keys) as $l
    | [$k[] | select(IN($l[]))] as $both | ($both | length) > 1 and ($both | all($a[0][.] == $a[1][.]))'
others='($a[0] | del(.["0"]) | keys) as $k | ($a[1] | keys) as $l
    | [$k[] | select(IN($l[]))] as $both | ($both | length) > 0 and ($both | all($a[0][.] == $a[1][.]))'

WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "the art" shows '.count == 12 and .art == "hero"'
nav_on

for design in classic dms modern; do
    set_to "{\"design\": \"$design\"}"
    for shape in "1920 1080" "1280 720" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h"
        name="$design ${w}x$h"

        # As it has always been.
        for game in 0 5; do
            select_game "$game"
            expect_shown "$name, game $game: not where it was" "
                ${was["$name $game"]} == {cards: [\$r.cards[] | [.index, .hit.x, .hit.y, .hit.w, .hit.h]],
                    play: .play.y, scroll: .scroll.y, gear: .settings.y}"
            sound "$name, game $game"
        done

        # Each size for its own covers. Only a low window has no room for larger
        # ones than usual.
        low=$((h < 450))
        plain=$(sizes)
        set_to '{"selectedSize": 1.3}'
        sound "$name, selected larger"
        larger=$(sizes)
        true_of "$name: the others changed with the selected one" "$others" "$plain" "$larger"
        true_of "$name: the selected one" "\$a[1][\"0\"][0] $( ((low)) && echo '==' || echo '>') \$a[0][\"0\"][0]" \
            "$plain" "$larger"
        set_to '{"selectedSize": 1, "cardSize": 0.7}'
        sound "$name, others smaller"
        true_of "$name: with smaller others" '$a[1]["0"] == $a[0]["0"] and $a[1]["1"][0] < $a[0]["1"][0]
            and $a[1]["1"][1] < $a[0]["1"][1]' "$plain" "$(sizes)"
        set_to '{"selectedSize": null, "cardSize": 1.3}'
        sound "$name, both larger"
        follows=$(sizes)
        set_to '{"selectedSize": 1.3}'
        sound "$name, both larger, each set"
        true_of "$name: without a value it does not follow" "$alike" "$follows" "$(sizes)"

        # Sizes far apart, both ways round, and both large.
        for pair in "1.5 0.7" "0.7 1.5" "1.5 1.5"; do
            read -r other chosen <<<"$pair"
            set_to "{\"cardSize\": $other, \"selectedSize\": $chosen}"
            select_game 5
            sound "$name, $pair"
            if [[ $pair == "1.5 0.7" ]] && ((!low)); then
                true_of "$name: the selected one is not the smaller" '$a[0]["0"][1] < $a[0]["1"][1]' "$(sizes)"
            fi
            # A large selected cover has its room, however small the others are.
            [[ $pair != "0.7 1.5" ]] || small=$(beside)
            [[ $pair != "1.5 1.5" ]] || true_of "$name: less room beside the selected one among smaller ones" \
                '[$a[0], $a[1] | .[]] as $all | ($all | map(select(. != null)) | length) > 0
                    and ([0, 1] | all($a[0][.] == null or $a[1][.] == null or $a[0][.] >= $a[1][.]))' \
                "$small" "$(beside)"
            panel_whole "$name, $pair"
        done
        set_to '{"cardSize": null, "selectedSize": null}'
    done

    # A tall window.
    window 600 1000
    for pair in "1.5 0.7" "0.7 1.5"; do
        read -r other chosen <<<"$pair"
        set_to "{\"cardSize\": $other, \"selectedSize\": $chosen}"
        select_game 5
        sound "$design, tall, $pair"
    done
    set_to '{"cardSize": null, "selectedSize": null}'
done

# The ring round the selected cover: none at 0, at least a pixel above that, and
# room for a thick one.
ring() {
    report | jq -c '[.cards[].ring | values][0]'
}

for design in classic dms modern; do
    set_to "{\"design\": \"$design\"}"
    for shape in "1920 1080" "640 360"; do
        read -r w h <<<"$shape"
        window "$w" "$h"
        name="$design ${w}x$h"
        select_game 5
        usual=$(ring)
        room=$(beside)
        for outline in 0 0.1 2; do
            for pair in "1 1" "1.5 0.7" "1.5 1.5"; do
                read -r other chosen <<<"$pair"
                set_to "{\"outline\": $outline, \"cardSize\": $other, \"selectedSize\": $chosen}"
                select_game 5
                sound "$name, outline $outline, $pair"
                panel_whole "$name, outline $outline, $pair"
            done
            set_to '{"cardSize": null, "selectedSize": null}'
            select_game 5
            case $outline in
                0) true_of "$name: a ring at none" '$a[0] == {reach: 0, stroke: 0}' "$(ring)"
                    true_of "$name: more room beside it without a ring" \
                        '[0, 1] | all($a[0][.] == null or $a[1][.] <= $a[0][.])' "$room" "$(beside)" ;;
                0.1) true_of "$name: a thin ring has gone" \
                        '$a[1].stroke >= 1 and $a[1].reach >= 2 and $a[1].reach < $a[0].reach' "$usual" "$(ring)" ;;
                2) true_of "$name: a thick ring" '$a[1].reach >= 2 * $a[0].reach - 2' "$usual" "$(ring)" ;;
            esac
        done
        set_to '{"outline": null}'
        select_game 0
        expect_shown "$name: not as it was at the start" "
            ${was["$name 0"]} == {cards: [\$r.cards[] | [.index, .hit.x, .hit.y, .hit.w, .hit.h]],
                play: .play.y, scroll: .scroll.y, gear: .settings.y}"
        select_game 5
        expect_shown "$name: not as it was" "
            ${was["$name 5"]} == {cards: [\$r.cards[] | [.index, .hit.x, .hit.y, .hit.w, .hit.h]],
                play: .play.y, scroll: .scroll.y, gear: .settings.y}"
    done
done

# Nothing is drawn at rest.
window 1280 720
for patch in '{"cardSize": 1.5, "selectedSize": 0.7}' '{"cardSize": 0.7, "selectedSize": 1.5}'; do
    set_to "$patch"
    select_game 3
    sleep 2
    before=$(frames)
    sleep 4
    printf '%s at rest: %d frames in 4 s\n' "$patch" $(($(frames) - before))
    (($(frames) == before)) || die "$patch: frames were drawn at rest"
done

press Escape
nav_ended escape
kill "$bar_pid"
wait "$bar_pid" || true
stop
log_clean

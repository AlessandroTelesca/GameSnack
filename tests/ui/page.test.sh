#!/usr/bin/env bash
# Where everything on the settings page is, in every section and sub-page, with
# the whole output, in a portrait, a narrow and a low window, and at both ends of
# "cardSize": inside the panel, nothing over anything else, the focused row in
# sight, and no text cut but the names which may be long. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
monitor=A-MONITOR-with-a-name-which-is-longer-than-any-panel-could-hold-0123456789-in-small-type-too-0123456789
export GAMESNACK_TEST_OUTPUTS="$monitor=winit"
export GAMESNACK_MONITOR_TRIAL_MS=600000

long="The Extraordinarily Long and Winding Chronicle of the Lighthouse Keeper Who Never Slept, Complete Edition"
# game ID TITLE
game() {
    jq -nc --arg id "$1" --arg title "$2" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: 0, playtimeMin: 0,
          cover: "", hero: "", logo: "", launch: ["true"]}'
}
{
    for n in 1 2 3 4 5 6; do
        game "steam:$n" "Game $n"
    done
    game heroic:1 "Heroic One"
    game lutris:0 "$long"
    for n in {10..30}; do
        game "manual:$n" "Hidden Game $n"
    done
} | jq -cs . >"$XDG_CACHE_HOME/gamesnack/library.json"
mkdir -p "${state%/*}"
jq -nc '{hidden: (["lutris:0"] + [range(10; 31) | "manual:\(.)"])}' >"$state"

# Own games with a long name and a long command, installed apps with a long name,
# and a gamepad which is only there.
export GAMESNACK_MANUAL_SCRIPT=$root/backend/manual.sh
bash "$GAMESNACK_MANUAL_SCRIPT" add --title "$long" -- \
    /opt/a/very/long/path/to/a/launcher "--with=$(printf "x%.0s" {1..300})" "two words" >/dev/null 2>&1
bash "$GAMESNACK_MANUAL_SCRIPT" add --title "Short" -- true >/dev/null 2>&1
export XDG_DATA_DIRS=$work/share
mkdir -p "$work/share/applications"
for name in "$long" One Two Three; do
    printf "%s\n" "[Desktop Entry]" Type=Application "Name=$name" Exec=true \
        >"$work/share/applications/${name%% *}.desktop"
done
mkfifo "$work/pad.fifo"
exec 8<>"$work/pad.fifo"
export GAMESNACK_PAD=$work/pad
printf "%s\n" "#!/usr/bin/env bash" "exec 3<>\"$work/pad.fifo\"" "echo connected 1" "echo ready" \
    'while IFS= read -r -u 3 line; do printf "%s\n" "$line"; done' >"$GAMESNACK_PAD"
chmod +x "$GAMESNACK_PAD"

read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
width=$out_width height=$out_height

page() {
    debug page | grep -m1 -E '^(\{|null)'
}

report() {
    debug report | grep -m1 '^{'
}

# on JQ-FILTER WHAT: true of the report WHAT (page or report).
on() {
    local reply
    reply=$($2 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_on() {
    local deadline=$((SECONDS + 10))
    until on "$3" "$2"; do
        ((SECONDS < deadline)) || die "$1: $($2)"
        rescale
        sleep 0.03
    done
}

# While a desk size is asked for, the scale at which the output has room for it,
# whatever size the parent compositor gives the nested window, now or later.
desk_width="" desk_height=""
rescale() {
    local scale
    [[ -n $desk_width ]] || return 0
    scale=$(niri msg --json outputs | jq -r --argjson w "$desk_width" --argjson h "$desk_height" '
        .winit | .modes[.current_mode] as $mode
        | ([1, ($mode.width / $w * 20 | floor) / 20, ($mode.height / $h * 20 | floor) / 20] | min) as $scale
        | if .logical.scale == $scale then empty else $scale end')
    [[ -z $scale ]] || niri msg output winit scale "$scale" >/dev/null
}

expect_page() {
    expect_on "$1" page "$2"
}

# Everything on the page is where it may be. The rows of a list may be out of
# sight, but not the focused one.
fits() {
    expect_page "$1" "
        def inside(\$o): .x >= \$o.x - 0.5 and .y >= \$o.y - 0.5
            and .x + .w <= \$o.x + \$o.w + 0.5 and .y + .h <= \$o.y + \$o.h + 0.5;
        . as \$p
        | (.rect | inside({x: 0, y: 0, w: $width, h: $height}))
          and (.close | inside(\$p.rect))
          and (.back == null or (.back | inside(\$p.rect)))
          and ([.tabs[].rect | inside(\$p.rect)] | all)
          and ([.tabs[].rect] | . as \$t | [range(length) as \$i | range(\$i + 1; length) as \$j
              | \$t[\$i] as \$a | \$t[\$j] as \$b
              | \$a.x + \$a.w <= \$b.x or \$b.x + \$b.w <= \$a.x or \$a.y + \$a.h <= \$b.y or \$b.y + \$b.h <= \$a.y] | all)
          and (.view | inside(\$p.rect))
          and (.view.h >= \$p.textSize * 4)
          and ([.tabs[].rect | .y + .h <= \$p.view.y] | all)
          and ([.rows[] | .rect.x >= \$p.view.x - 0.5 and .rect.x + .rect.w <= \$p.view.x + \$p.view.w + 0.5] | all)
          and ([.rows[].rect] | . as \$r | [range(1; length) | \$r[.].y >= \$r[. - 1].y + \$r[. - 1].h - 0.5] | all)
          and ([.rows[] | . as \$row | (.chip, .reset, .track, .sign) | select(. != null) | inside(\$row.rect)] | all)
          and ([.rows[] | .markCut | not] | all)
          and ((.fade == null) == (.more == null))
          and (.more == null or ((.more | inside(\$p.rect))
              and .more.y >= \$p.view.y + \$p.view.h - 0.5 and .more.y + .more.h <= \$p.hints.rect.y))
          and (.more == null or ([.rows[].rect
              | {x, w, y: ([.y, \$p.view.y] | max), end: ([.y + .h, \$p.view.y + \$p.view.h] | min)}
              | select(.end > .y)
              | .x + .w <= \$p.more.x or \$p.more.x + \$p.more.w <= .x
                or .end <= \$p.more.y + 0.5 or \$p.more.y + \$p.more.h <= .y] | all))
          and ([.rows[] | select(.reset != null and .chip != null) | .reset.x + .reset.w <= .chip.x] | all)
          and ([.rows[] | . as \$row | .field.box? | select(. != null) | inside(\$row.rect)] | all)
          and ([.rows[] | select(.focused) | .rect.y >= \$p.view.y - 1
              and .rect.y + .rect.h <= \$p.view.y + \$p.view.h + 1] | all)
          and (.hints.rect | inside(\$p.rect))
          and (.hints.rect.y >= .view.y + .view.h)
          and (.hints.text | test(\"Close|[Bb]ack|Cancel\"))
          and (.banner == null or ((.banner.cut | not) and (.banner.rect | inside(\$p.rect))
              and .banner.rect.y + .banner.rect.h <= .view.y))
          and ([.rows[] | .detailCut | not] | all)
          and ([.rows[] | select(.labelCut) | .id | test(\"^(game|output|app):|^(back|keep|pictures)$\")] | all)
          and .smallSize >= 12 and .textSize >= .smallSize"
}

focused() {
    page | jq -r .focus
}

# Down to the last row, checking each.
walk() {
    local try now
    press Home
    fits "$1"
    for try in {1..30}; do
        now=$(focused)
        on '(.rows | map(select(.kind != "note")) | last.id // "") == .focus' page && break
        press Down
        expect_page "$1: a row down" ".focus != \"$now\""
        fits "$1, $(focused)"
    done
}

# Down from where the focus is to the last row, where Home would move a caret.
walk_form() {
    local try now
    fits "$1"
    for try in {1..30}; do
        now=$(focused)
        on '(.rows | map(select(.kind != "note")) | last.id // "") == .focus' page && break
        press Down
        expect_page "$1: a row down" ".focus != \"$now\""
        fits "$1, $(focused)"
    done
}

section() {
    local try now
    press Home Up
    expect_page "the tabs" '.focus == "@tabs"'
    for try in {1..7}; do
        now=$(page | jq -r .section)
        [[ $now != "$1" ]] || break
        press Right
        expect_page "a section on" ".section != \"$now\""
    done
    expect_page "section $1" ".section == \"$1\""
}

to() {
    local try now
    press Home
    for try in {1..30}; do
        now=$(focused)
        [[ $now != "$1" ]] || return 0
        press Down
        expect_page "a row down" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

# Down to ID in a form.
to_below() {
    local try now
    for try in {1..30}; do
        now=$(focused)
        [[ $now != "$1" ]] || return 0
        press Up
        expect_page "a row up" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

opened() {
    "$cli" settings || die "gamesnack settings failed"
    expect_page "the page" '. != null'
    wait_for "the keyboard" keyboard
}
keyboard() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.keyboard' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

closed() {
    press Escape
    expect_page "closed" '. == null'
}

everything() {
    local shape=$1
    # The shelf has a place for the gear, in sight and beside the bar.
    expect_on "$shape: the gear" report "
        .settings.x >= 0 and .settings.y >= 0 and .settings.x + .settings.w <= $width
        and .settings.y + .settings.h <= $height
        and (. as \$r | [.bar.chips[].rect, .bar.later, .bar.search | select(. != null) | .x + .w <= \$r.settings.x]
            | all)"
    opened
    section display
    walk "$shape, display"
    to monitor
    press Return
    expect_page "monitors" '.sub == "monitors"'
    walk "$shape, monitors"
    expect_page "$shape: the long name is cut" '.rows | any(.labelCut)'
    press Escape
    expect_page "back" '.sub == ""'
    # A change of which there is a way back, and the line which says so.
    to animations
    press Return
    expect_page "saved" '.status == "Saved" and (.rows | any(.reset != null))'
    fits "$shape, saved"
    press Return
    expect_page "as before" '.rows | map(select(.id == "animations")) | .[0].on'
    section behaviour
    walk "$shape, behaviour"
    section launchers
    walk "$shape, launchers"
    section games
    expect_page "$shape: the games" '[.rows[] | select(.id | startswith("game:"))] | length == 2'
    walk "$shape, your games"
    to add
    press Return
    expect_page "a form" '.sub == "game" and .focus == "name"'
    walk_form "$shape, add a game"
    # With something wrong.
    press Up Up Return
    expect_page "$shape: said" '.failed'
    fits "$shape, a form with an error"
    press Escape
    to add
    press Return
    to_below apps
    press Return
    expect_page "the apps" '.sub == "apps" and .focus == "filter"'
    walk_form "$shape, apps"
    press Escape Escape
    expect_page "back" '.sub == ""'
    press Home Down Down
    press Return
    expect_page "a game" '.sub == "game"'
    walk_form "$shape, edit a game"
    press Up
    expect_page "on remove" '.focus == "cancel"'
    press Down Return
    expect_page "asked" '.sub == "remove"'
    walk "$shape, remove"
    press Escape Escape
    expect_page "back" '.sub == ""'
    to pictures
    press Return
    expect_page "pictures" '.sub == "pictures"'
    walk_form "$shape, pictures"
    press Escape
    expect_page "back" '.sub == ""'
    section controller
    walk "$shape, controller"
    to action:accept
    press Return
    expect_page "waiting" '.waiting'
    fits "$shape, waiting for a button"
    press Escape
    expect_page "not waiting" '.waiting | not'
    section hidden
    walk "$shape, hidden games"
    expect_page "$shape: the long title is cut" '.rows | map(select(.id == "game:lutris:0")) | .[0].labelCut'
    section artwork
    walk "$shape, online art"
    to key
    press Return
    expect_page "the key" '.sub == "key"'
    fits "$shape, key"
    enter "$(printf 'k%.0s' {1..160})"
    expect_page "typed" '.rows[0].field.length == 160'
    fits "$shape, a long key"
    press Down Return
    fits "$shape, shown"
    press Escape
    section display
    to monitor
    press Return
    to "output:$monitor"
    press Return
    expect_page "asked" '.sub == "confirm"'
    wait_for "the new monitor" status_is ".output == \"$monitor\""
    wait_for "the keyboard" keyboard
    walk "$shape, keep it"
    press Escape
    wait_for "back again" status_is '.output == "winit"'
    wait_for "the keyboard" keyboard
    closed

    # The message about a hidden game, with its way to the list.
    # Navigation mode is still on.
    debug select 0 >/dev/null
    press i h
    expect_on "$shape: the offer" report "
        .toast != null and .toast.rect.x >= 0 and .toast.rect.x + .toast.rect.w <= $width
        and .toast.rect.y >= 0 and .toast.rect.y + .toast.rect.h <= $height
        and (.toast.list == null or (.toast.list.x >= .toast.undo.x + .toast.undo.w
            and .toast.list.x + .toast.list.w <= .toast.close.x))"
    press u Escape
    wait_for "the facts to close" status_is '.nav'
    press Escape
    nav_ended escape
}

mkdir "$work/bar"
cat >"$work/bar/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    // The size of the output as a surface gets it. At a fractional scale niri's
    // IPC rounds it down and a surface may be a pixel larger, so the bars go by
    // this, and follow when the output is resized.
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
# bars WIDTH HEIGHT: of the output, that much is left for GameSnack.
bars() {
    if [[ -n $bar_pid ]]; then
        kill "$bar_pid"
        wait "$bar_pid" || true
    fi
    width=$1 height=$2
    WINDOW_WIDTH=$width WINDOW_HEIGHT=$height qs --path "$work/bar" >>"$work/bar.log" 2>&1 </dev/null &
    bar_pid=$!
    pids+=("$bar_pid")
    expect_on "a window of $width x $height" report ".window == {w: $width, h: $height}"
}
# window WIDTH HEIGHT: the same, and no more than the output has.
window() {
    bars $(($1 < out_width ? $1 : out_width)) $(($2 < out_height ? $2 : out_height))
}

configure() {
    printf '{"output":"winit","autoNavigation":false%s%s}\n' "${1:+,$1}" \
        "${GAMESNACK_TEST_SETTINGS:+,$GAMESNACK_TEST_SETTINGS}" >"$settings"
}

configure ""
start
wait_for "the surface" surface_up
expect_on "the games" report '.count == 7'

for shape in "whole $out_width $out_height" "portrait $((out_height * 9 / 16)) $out_height" "narrow 360 $out_height" \
    "low 800 450"; do
    read -r mode w h <<<"$shape"
    window "$w" "$h"
    for size in 0.7 1.5; do
        configure "\"cardSize\":$size"
        sleep 0.3
        everything "$mode, covers $size"
    done
done

# At the sizes of a desk the whole of "Add a game" is there down to Save, clear
# of the fade: nothing has to be found by scrolling. An output which is smaller
# is scaled to have that many logical pixels.
# save_in_sight WHAT
save_in_sight() {
    # Not in a window of another size, which the output may just have passed to.
    expect_on "$1: the window" report ".window == {w: $width, h: $height}"
    fits "$1"
    expect_page "$1: Save in sight" '(.rows | map(select(.id == "save")) | .[0].rect) as $r
        | .contentY == 0 and $r.y >= .view.y
          and $r.y + $r.h <= (if .fade == null then .view.y + .view.h else .fade.y end)'
    printf '%s: Save ends %s above the end of the view\n' "$1" "$(page | jq \
        '.view.y + .view.h - (.rows[] | select(.id == "save") | .rect.y + .rect.h) | floor')"
}
configure ""
for size in "1920 1080" "2560 1440"; do
    read -r w h <<<"$size"
    desk_width=$w desk_height=$h
    rescale
    bars "$w" "$h"
    opened
    section games
    to add
    press Return
    expect_page "a form" '.sub == "game" and .focus == "name"'
    save_in_sight "$w x $h, add a game"
    press Escape
    expect_page "back" '.sub == "" and .focus == "add"'
    # Opened by the pad, with what a gamepad cannot do said.
    printf '%s\n' "press a" "release a" >&8
    expect_page "a form by the pad" '.sub == "game" and .focus == "apps"
        and ([.rows[].id] | index("note:keyboard") != null)'
    save_in_sight "$w x $h, add a game by the pad"
    press Escape Escape
    closed
done
desk_width="" desk_height=""
niri msg output winit scale 1 >/dev/null
read -r out_width out_height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')

# With no art behind: the page is the same.
window "$out_width" "$out_height"
configure '"backdrop":0'
expect_on "no art" report '.art == ""'
opened
fits "no art"
closed

# A file which cannot be written: the line which says so has room everywhere.
chmod 400 "$settings"
for shape in "narrow 360 $out_height" "low 800 450"; do
    read -r mode w h <<<"$shape"
    window "$w" "$h"
    opened
    expect_page "read-only" '.banner != null'
    fits "$mode, read-only"
    closed
done
chmod 600 "$settings"

log_clean "gamesnack: settings: "
stop

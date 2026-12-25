#!/usr/bin/env bash
# The designs, inside a nested niri: the setting and its default, what "dms"
# takes from the files of DankMaterialShell while they change, go and come, what it makes of files
# which are wrong, and on screenshots that it is drawn so, that its text can be
# read in the dark and in the light, on black and on white, and that its buttons
# and the track of its position bar can be seen. The settings page is in
# tests/shell/page.test.sh. The colours here are made up. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/../shell/lib.sh"
needs="grim magick wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
library=$XDG_CACHE_HOME/gamesnack/library.json
art=$XDG_CACHE_HOME/gamesnack/art
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 5
# The first game has the brightest art there is, the second the darkest, and
# neither has a logo: their titles are text of the design. The fourth is a busy
# one.
magick -size 1920x620 xc:white -quality 100 "$art/0-hero.jpg"
magick -size 1920x620 xc:black -quality 100 "$art/1-hero.jpg"
magick -seed 7 -size 96x31 xc:gray50 +noise Random -scale "1920x620!" -quality 100 "$art/3-hero.jpg"
jq -c 'map(.logo = "")' "$library" >"$library.tmp"
mv "$library.tmp" "$library"

colors=$XDG_CACHE_HOME/DankMaterialShell/dms-colors.json
session=$XDG_STATE_HOME/DankMaterialShell/session.json
theirs=$XDG_CONFIG_HOME/DankMaterialShell/settings.json

# put FILE TEXT: written beside its place and renamed into it, as it is done.
put() {
    mkdir -p "${1%/*}"
    printf '%s\n' "$2" >"$1.tmp"
    mv "$1.tmp" "$1"
}

# palette [PRIMARY]: a dms-colors.json.
palette() {
    jq -nc --arg primary "${1:-#80e0a0}" '{colors: {
        dark: {primary: $primary, on_primary: "#00301a", surface: "#101814", surface_container: "#1c241f",
            surface_container_high: "#262f29", surface_container_highest: "#313a34", on_surface: "#e0ece4",
            on_surface_variant: "#c0d0c6", outline: "#8a9a90", outline_variant: "#404c45", error: "#ffb0a0",
            something_else: 3},
        light: {primary: "#00603a", on_primary: "#ffffff", surface: "#f4fbf5", surface_container: "#e8f0ea",
            surface_container_high: "#e2eae4", surface_container_highest: "#dce4de", on_surface: "#161d19",
            on_surface_variant: "#404943", outline: "#707972", outline_variant: "#c0c9c1", error: "#ba1a1a"}}}'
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

expect_got() {
    local deadline=$((SECONDS + 15))
    until answer_is get "$2"; do
        ((SECONDS < deadline)) || die "$1: $(s get)"
        sleep 0.03
    done
}

# change PATCH JQ-FILTER: and waits until it is saved and in effect.
change() {
    s change "$1" >/dev/null
    expect_got "setting $1" "(.busy | not) and .error == \"\" and ($2)"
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

choose() {
    debug select "$1" >/dev/null
    expect_shown "game $1" ".shown == \"sample:$1\" and .art == \"hero\""
}

# How often the design has said something.
said() {
    lines "$log" "gamesnack: design: "
}

# drawn_with JSON: the designs and accents the surface has had since it was
# made, so since before its first frame.
drawn_with() {
    local reply
    reply=$(debug looks | grep -m1 '^\[')
    [[ $reply == "$1" ]] || die "drawn with $reply, not $1"
}

# restart: and waits for the surface.
restart() {
    stop
    start
    wait_for "the surface" surface_up
    expect_shown "the games" '.count == 5'
}

# A wallpaper whose colour the test sets.
mkdir "$work/wall"
cat >"$work/wall/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    property color shade: "#ff00ff"

    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-wall"
        color: root.shade
    }

    IpcHandler {
        target: "wall"

        function color(value: string): void {
            root.shade = value;
        }
    }
}
QML
qs --path "$work/wall" >>"$floor_log" 2>&1 </dev/null &
pids+=("$!")

# pixel X Y: of the output, "R G B".
pixel() {
    grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | awk '{ print $1, $2, $3 }'
}

# near X Y #RRGGBB: the pixel has that colour, give or take rounding.
near() {
    local r g b
    read -r r g b <<<"$(pixel "$1" "$2")"
    ((r - 16#${3:1:2} <= 3 && 16#${3:1:2} - r <= 3 && g - 16#${3:3:2} <= 3 && 16#${3:3:2} - g <= 3 &&
        b - 16#${3:5:2} <= 3 && 16#${3:5:2} - b <= 3))
}

# drawn DESCRIPTION X Y #RRGGBB
drawn() {
    local deadline=$((SECONDS + 15))
    until near "$2" "$3" "$4"; do
        ((SECONDS < deadline)) || die "$1: $(pixel "$2" "$3") at $2,$3, not $4"
        sleep 0.05
    done
}

# play_is #RRGGBB: the Play button, beside its label.
play_is() {
    local x y
    read -r x y < <(report | jq -r '.play | "\(.x + 6 | floor) \(.y + .h / 2 | floor)"')
    drawn "the Play button" "$x" "$y" "$1"
}

# Without the art nothing of GameSnack is in the upper right, where it is seen.
wallpaper() {
    local width
    width=$(niri msg --json outputs | jq -r .winit.logical.width)
    change '{"backdrop": 0}' '.backdrop == 0'
    qs ipc --path "$work/wall" call wall color "$1" >/dev/null 2>&1
    wait_for "the wallpaper $1" near $((width - 3)) 2 "$1"
}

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

# ratios POINTS: of each line "X1 Y1 X2 Y2 X3 Y3", three places on the screen,
# the contrasts between the first and the third, the second and the third, and
# the first and the second, as WCAG has them. All from one picture.
ratios() {
    local format
    format=$(awk '{ for (i = 1; i < NF; i += 2) printf "%%[hex:p{%d,%d}] ", $i, $(i + 1); printf "\\n" }' <<<"$1")
    grim "$work/shapes.png"
    magick "$work/shapes.png" -depth 8 -format "$format" info: | LC_ALL=C awk '
        function byte(h) { return (index(d, substr(h, 1, 1)) - 1) * 16 + index(d, substr(h, 2, 1)) - 1 }
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        function lum(h) { return 0.2126 * lin(byte(substr(h, 1, 2))) + 0.7152 * lin(byte(substr(h, 3, 2))) + 0.0722 * lin(byte(substr(h, 5, 2))) }
        function ratio(a, b) { return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05) }
        BEGIN { d = "0123456789ABCDEF" }
        NF == 3 { a = lum($1); b = lum($2); c = lum($3); print ratio(a, c), ratio(b, c), ratio(a, b) }'
}

# shapes DESCRIPTION: every button which is not the current one stands out from
# what is around it, at the middle of each of its four sides, by its edge or by
# its fill; and its edge stands out from its fill.
shapes() {
    local points
    points=$(report | jq -r '[.more, .settings, .stow, .bar.search, .bar.earlier, .bar.later,
        (.bar.chips[] | select(.marked | not) | .rect)] | map(values)[]
        | (.x | floor) as $x | (.y | floor) as $y | (.w | floor) as $w | (.h | floor) as $h
        | ($x + ($w / 2 | floor)) as $cx | ($y + ($h / 2 | floor)) as $cy
        # On the edge, inside it, outside.
        | [$cx, $y, $cx, $y + 3, $cx, $y - 3], [$cx, $y + $h - 1, $cx, $y + $h - 4, $cx, $y + $h + 2],
          [$x, $cy, $x + 3, $cy, $x - 3, $cy], [$x + $w - 1, $cy, $x + $w - 4, $cy, $x + $w + 2, $cy]
        | join(" ")')
    # More, settings, away, search and two categories at least.
    (($(wc -l <<<"$points") >= 24)) || die "$1: no buttons: $(report)"
    ratios "$points" | awk -v what="$1" '
        { shape = $1 > $2 ? $1 : $2; if (NR == 1 || shape < worst) worst = shape; if (NR == 1 || $3 < edge) edge = $3 }
        END { printf "%s: buttons %.2f:1, their edge %.2f:1\n", what, worst, edge; exit !(NR >= 24 && worst >= 1.7 && edge >= 2.5) }' \
        || die "$1: a button is lost in what is behind it"
}

# ------------------------------------------------------------------ dms is the default

put "$colors" "$(palette)"
jq -e 'has("design") | not' "$settings" >/dev/null || die "the test says a design: $(cat "$settings")"
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
expect_shown "the games" '.count == 5 and .art == "hero"'
expect_got "the default" '.design == "dms" and .theme.design == "dms" and .ignored == []'
# With their colours from the first frame on.
drawn_with '["dms #80e0a0"]'
play_is "#80e0a0"

# ------------------------------------------------------------------ to classic and back, live

change '{"design": "classic"}' '.design == "classic" and .theme.design == "classic"'
jq -e '.design == "classic"' "$settings" >/dev/null || die "not in the file: $(cat "$settings")"
# Nothing of DankMaterialShell is read for it.
expect_look "classic" '.design == "classic" and (.files | not) and .accent == "#f2b25c" and (.light | not)'
play_is "#f2b25c"

change '{"design": "dms"}' '.design == "dms" and .theme.design == "dms"'
expect_look "their colours" '.design == "dms" and .files and (.light | not) and .accent == "#80e0a0"
    and .accentText == "#00301a" and .text == "#e0ece4" and .textDim == "#c0d0c6" and .ground == "#101814"
    and .panel == "#1c241f" and .radius == 12 and .type == 19 and .regular == 400'
play_is "#80e0a0"
(($(said) == 0)) || die "said something although the colours are there"

# Changed while running, in place and by rename.
palette '#a0c0ff' >"$colors"
expect_look "written in place" '.accent == "#a0c0ff"'
play_is "#a0c0ff"
put "$colors" "$(palette '#f0c060')"
expect_look "replaced" '.accent == "#f0c060"'
put "$colors" "$(palette)"
expect_look "and again" '.accent == "#80e0a0"'

# Light and dark are the session's.
put "$session" '{"isLightMode": true}'
expect_look "light" '.light and .accent == "#00603a" and .text == "#161d19" and .ground == "#f4fbf5"
    and .panel == "#e8f0ea"'
play_is "#00603a"
put "$session" '{"isLightMode": false}'
expect_look "dark again" '(.light | not) and .accent == "#80e0a0"'

# Corners, weight and size are of their settings.
put "$theirs" '{"cornerRadius": 4, "fontWeight": 600, "fontScale": 1.2, "fontFamily": "No Such Font At All"}'
expect_look "their settings" '.radius == 4 and .buttonRadius == 4 and .regular == 600 and .type == 22
    and .font != "No Such Font At All" and .font != ""'
if command -v fc-list >/dev/null && [[ -n $(fc-list 'DejaVu Sans' family) ]]; then
    put "$theirs" '{"fontFamily": "DejaVu Sans"}'
    expect_look "their font" '.font == "DejaVu Sans" and .radius == 12'
    # Installed under its plain name only.
    put "$theirs" '{"fontFamily": "DejaVu Sans Variable"}'
    expect_look "the plain name" '.font == "DejaVu Sans"'
fi
# Absurd values are cut to what can be drawn, wrong ones replaced.
put "$theirs" '{"cornerRadius": 1e9, "fontScale": 100, "fontWeight": -4, "popupTransparency": -3}'
expect_look "absurd" '.radius == 32 and .type == 28 and .regular == 100'
# Panels stay as opaque as their text needs.
expect_look "no see-through panels" '.panel | length == 9 and (.[1:3] > "90")'
put "$theirs" '{"cornerRadius": "big", "fontScale": null, "fontWeight": {}, "fontFamily": 7}'
expect_look "wrong types" '.radius == 12 and .type == 19 and .regular == 400 and .panel == "#1c241f"'
put "$theirs" '[1, 2]'
expect_look "not an object" '.radius == 12 and .accent == "#80e0a0"'
rm -f -- "$theirs" "$session"
expect_look "without them" '.radius == 12 and (.light | not) and .accent == "#80e0a0"'
(($(said) == 0)) || die "said something about settings and session"
log_clean

# ------------------------------------------------------------------ colours which are not there or wrong

own='.accent == "#d0bcff" and .text == "#e6e0e9" and .ground == "#141218" and (.light | not)'
# one_line DESCRIPTION: the design has said one thing more since "before".
one_line() {
    wait_for "a line about $1" more_than "$before" "$log" "gamesnack: design: "
    sleep 0.5
    (($(said) == before + 1)) || die "$1: $(($(said) - before)) lines"
}
for bad in '{' '[]' '"text"' '{"colors": 5}' '{"colors": {"dark": {"primary": 5}}}' \
    "$(palette 'red')" \
    "$(palette | jq -c 'del(.colors.dark.on_surface)')" \
    "$(palette | jq -c '.colors.dark.on_surface = .colors.dark.surface_container')"; do
    before=$(said)
    put "$colors" "$bad"
    expect_look "of colours $bad" "$own"
    one_line "the colours $bad"
    put "$colors" "$(palette)"
    expect_look "colours again" '.accent == "#80e0a0"'
done
play_is "#80e0a0"

# The file goes, and comes back; so does its directory.
before=$(said)
rm -- "$colors"
expect_look "without the file" "$own"
one_line "no file"
logged "dms-colors.json is not there, using colours of its own" || die "not said what is missing"
play_is "#d0bcff"
put "$colors" "$(palette)"
expect_look "back" '.accent == "#80e0a0"'
rm -r -- "${colors%/*}"
expect_look "without the directory" "$own"
# Longer than it looks for it.
sleep 4
put "$colors" "$(palette '#a0c0ff')"
expect_look "made again" '.accent == "#a0c0ff"'
put "$colors" "$(palette)"
expect_look "as before" '.accent == "#80e0a0"'
log_clean "gamesnack: design: "

# ------------------------------------------------------------------ text which can be read

# Of each pixel of a picture, sorted.
luminance() {
    magick png:- -depth 8 txt:- | LC_ALL=C awk '
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        NR > 1 { split($2, v, /[(),]/); print 0.2126 * lin(v[2]) + 0.7152 * lin(v[3]) + 0.0722 * lin(v[4]) }' |
        LC_ALL=C sort -g
}

# of_colour #RRGGBB: its luminance.
of_colour() {
    magick -size 1x1 "xc:$1" png:- | luminance
}

# contrast COLOUR X Y W H RANK: of text of that colour against the background
# there, as WCAG has it. RANK picks the pixel of the background which is taken:
# near 1 the brightest, near 0 the darkest.
contrast() {
    local ink ground
    ink=$(of_colour "$1")
    ground=$(grim -g "$2,$3 $4x$5" - | luminance |
        awk -v rank="$6" '{ a[NR] = $1 } END { n = int(NR * rank); print a[n < 1 ? 1 : n] }')
    awk -v a="$ink" -v b="$ground" 'BEGIN { if (a < b) { t = a; a = b; b = t } printf "%.2f", (a + 0.05) / (b + 0.05) }'
}

# readable DESCRIPTION COLOUR X Y W H RANK
readable() {
    local ratio
    ratio=$(contrast "${@:2}")
    printf '%s: contrast %s:1\n' "$1" "$ratio"
    awk -v r="$ratio" 'BEGIN { exit !(r >= 4.5) }' || die "$1: contrast $ratio"
}

for mode in dark light; do
    # Text of the theme, and dimmed text, and the pixel which is worst for them.
    if [[ $mode == dark ]]; then
        text='#e0ece4' dim='#c0d0c6' rank=0.99 light=false
    else
        text='#161d19' dim='#404943' rank=0.01 light=true
    fi
    put "$session" "{\"isLightMode\": $light}"
    expect_look "$mode" ".light == $light"
    for wall in '#ffffff' '#000000'; do
        wallpaper "$wall"
        for backdrop in 0 0.25 0.5 1; do
            change "{\"backdrop\": $backdrop}" ".backdrop == $backdrop"
            # The art which is worst for this mode.
            if [[ $mode == dark ]]; then game=0; else game=1; fi
            debug select "$game" >/dev/null
            expect_shown "game $game" ".shown == \"sample:$game\""
            settled
            read -r x y w h < <(report | jq -r '.info | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
            what="$mode, wallpaper $wall, backdrop $backdrop"
            # Just below the line of facts, as far as it goes for certain.
            readable "$what, facts" "$text" "$x" $((y + h + 3)) 120 4 "$rank"
            shapes "$what"
        done
        # A category which is not the current one, inside its chip.
        read -r x y w h < <(report | jq -r '.bar.chips[1].rect | "\(.x | floor) \(.y | floor) \(.w | floor) \(.h | floor)"')
        readable "$mode, wallpaper $wall, a chip" "$dim" $((x + 6)) $((y + h / 2)) 4 2 "$rank"
    done
    # A wallpaper of middling brightness, and busy art.
    wallpaper "#808080"
    debug select 2 >/dev/null
    expect_shown "game 2" ".shown == \"sample:2\""
    settled
    shapes "$mode, wallpaper #808080"
    change '{"backdrop": 1}' '.backdrop == 1'
    debug select 3 >/dev/null
    expect_shown "game 3" ".shown == \"sample:3\""
    settled
    shapes "$mode, busy art"
done
change '{"backdrop": null}' '.backdrop == 0.5'

# ------------------------------------------------------------------ the track of the position bar

# More games than the row holds.
cp "$library" "$work/library.json"
jq -c '. + map(.id += "-again")' "$work/library.json" >"$library.tmp"
mv "$library.tmp" "$library"
expect_shown "more games" '.count == 10 and .scroll'
for mode in dark light; do
    if [[ $mode == dark ]]; then wall='#000000' light=false; else wall='#ffffff' light=true; fi
    put "$session" "{\"isLightMode\": $light}"
    expect_look "$mode" ".light == $light"
    wallpaper "$wall"
    settled
    # On the track, on it, and above it, near its end, where the thumb is not.
    points=$(report | jq -r '.scroll | (.x + .w - 6 | floor) as $x | (.y + .h / 2 | floor) as $y
        | [$x, $y, $x, $y, $x, $y - 5] | join(" ")')
    ratios "$points" | awk -v what="$mode, the track" '{ printf "%s: %.2f:1\n", what, $1; exit !($1 >= 1.7) }' \
        || die "$mode: the track of the position bar is lost"
done
mv "$work/library.json" "$library"
expect_shown "the games" '.count == 5'
change '{"backdrop": null}' '.backdrop == 0.5'
put "$session" '{"isLightMode": false}'
expect_look "dark again" '(.light | not)'
log_clean "gamesnack: design: "

# ------------------------------------------------------------------ a logo made for a dark background

# White letters, as most are. In the light they are drawn dark, in the dark they
# stay.
magick -size 800x240 xc:none -fill white -draw "rectangle 40,40 760,200" "$art/white-logo.png"
jq -c --arg logo "$art/white-logo.png" 'map(if .id == "sample:2" then .logo = $logo else . end)' "$library" >"$library.tmp"
mv "$library.tmp" "$library"
# logo_is #RRGGBB: the middle of the logo.
logo_is() {
    local x y
    expect_shown "the logo" '.shown == "sample:2" and .logo'
    read -r x y < <(report | jq -r '"\(.info.x + .logoBox.w / 2 | floor) \(.info.y + .logoBox.h / 2 | floor)"')
    drawn "the logo" "$x" "$y" "$1"
}
change '{"backdrop": null}' '.backdrop == 0.5'
debug select 2 >/dev/null
logo_is "#ffffff"
put "$session" '{"isLightMode": true}'
logo_is "#161d19"
put "$session" '{"isLightMode": false}'
logo_is "#ffffff"

# ------------------------------------------------------------------ at rest

frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
(($(frames) > 0)) || die "no frames were counted at all"
settled
sleep 1
drew=$(frames)
sleep 4
printf 'dms at rest: %d frames in 4 s\n' $(($(frames) - drew))
(($(frames) == drew)) || die "frames were drawn at rest"

# ------------------------------------------------------------------ a restart, and back

put "$colors" "$(palette '#a0c0ff')"
expect_look "other colours" '.accent == "#a0c0ff"'
restart
drawn_with '["dms #a0c0ff"]'
play_is "#a0c0ff"

change '{"design": "classic"}' '.design == "classic"'
expect_look "classic" '.design == "classic" and (.files | not) and .accent == "#f2b25c"'
play_is "#f2b25c"
# And its files are left alone.
before=$(said)
rm -- "$colors"
sleep 1
(($(said) == before)) || die "classic still watches"

# Kept over a restart, and nothing of "dms" at the start: not a frame in its
# colours, and no look for its files, which are not there to be found.
: >"$log"
restart
expect_got "classic kept" '.design == "classic"'
drawn_with '["classic #f2b25c"]'
play_is "#f2b25c"
(($(said) == 0)) || die "classic looked for their files"
log_clean
put "$colors" "$(palette)"
change '{"design": "dms"}' '.design == "dms"'
expect_look "dms again" '.accent == "#80e0a0"'
restart
expect_got "dms kept" '.design == "dms"'
drawn_with '["dms #80e0a0"]'

# ------------------------------------------------------------------ values which are none

for value in '"neon"' '"DMS"' '""' 'true' '1' '{}'; do
    [[ $(s change "{\"design\": $value}") == "[false]" ]] || die "design $value was taken"
done
: >"$log"
put "$settings" '{"output":"winit","autoNavigation":false,"design":"neon","cardSize":1.1}'
expect_got "by hand" '.design == "dms" and .ignored == ["design"] and .cardSize == 1.1'
expect_look "the default" '.design == "dms" and .accent == "#80e0a0"'
wait_for "the complaint" logged 'has an invalid "design"'
put "$settings" '{"output":"winit","autoNavigation":false,"design":"classic"}'
expect_look "classic by hand" '.design == "classic" and .accent == "#f2b25c"'
# Without the key it is the default.
put "$settings" '{"output":"winit","autoNavigation":false}'
expect_look "no key" '.design == "dms" and .accent == "#80e0a0"'
log_clean "gamesnack: settings: "
stop

# ------------------------------------------------------------------ DankMaterialShell is not there yet

rm -r -- "${colors%/*}"
: >"$log"
start
wait_for "the surface" surface_up
expect_look "colours of its own" "$own"
drawn_with '["dms #d0bcff"]'
(($(said) == 1)) || die "$(said) lines about the design"
log_clean
put "$session" '{"isLightMode": true}'
expect_look "their mode without their colours" '.light and .accent == "#6750a4"'
restart
expect_look "their mode at once" '.light and .accent == "#6750a4"'
drawn_with '["dms #6750a4"]'
put "$colors" "$(palette)"
expect_look "installed" '.light and .accent == "#00603a"'
log_clean
stop

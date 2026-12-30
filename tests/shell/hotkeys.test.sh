#!/usr/bin/env bash
# Hotkeys from end to end, inside a nested niri: set on the settings page by
# pressing them, written into a copy of the nested niri's config, and pressed
# again for niri to run the command. The keys come from a virtual keyboard of
# the headless sway around the niri, so that niri takes them as it does those of
# a keyboard. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="gcc wayland-scanner pkg-config awk wl-paste"
if [[ ${1-} != --* ]]; then
    [[ ${GAMESNACK_TEST_VISIBLE-} != 1 ]] || skip "needs the headless sway around the nested niri"
    command -v pkg-config >/dev/null && pkg-config --exists wayland-client xkbcommon ||
        skip "wayland-client or xkbcommon headers not found"
fi
enter_nested "$@"

# compile NAME PROTOCOL: a test helper of tests/nested.
compile() {
    local protocol=$root/tests/nested/$2.xml
    wayland-scanner client-header "$protocol" "$work/$2-client-protocol.h"
    wayland-scanner private-code "$protocol" "$work/$1-protocol.c"
    # shellcheck disable=SC2046  # several words
    gcc -Wall -Wextra -Werror -D_GNU_SOURCE -I"$work" -o "$work/$1" "$root/tests/nested/$1.c" "$work/$1-protocol.c" \
        $(pkg-config --cflags --libs wayland-client xkbcommon)
}
compile vkey virtual-keyboard-unstable-v1
compile vpointer wlr-virtual-pointer-unstable-v1

# The niri started for this test, its config, and the sway it is a window of.
niri_pid=${NIRI_SOCKET%.sock}
niri_pid=${niri_pid##*.}
niri_config=$(tr '\0' '\n' <"/proc/$niri_pid/cmdline" | grep -m1 -A1 -x -- -c | sed -n 2p)
parent=$(tr '\0' '\n' <"/proc/$niri_pid/environ" | sed -n 's/^WAYLAND_DISPLAY=//p')
# Only ever the config of a niri of the tests.
[[ $niri_config == "$XDG_RUNTIME_DIR"/gamesnack-nested.*/config.kdl && -S $parent ]] ||
    die "refusing to run: niri's config is $niri_config"
export NIRI_CONFIG=$niri_config
ours=${niri_config%/*}/gamesnack.kdl
cp "$niri_config" "$work/niri-before.kdl"

export GAMESNACK_DEBUG=1 GAMESNACK_CAPTURE_MS=5000
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
printf '{"output":"winit"}\n' >"$settings"

env WAYLAND_DISPLAY="$parent" "$work/vkey" wait </dev/null >/dev/null 2>&1 &
pids+=("$!")

# Codes of linux/input-event-codes.h.
super=125 shift=42 key_q=16 key_g=34 key_f9=67 key_f10=68 key_f11=87 comma=51 kp1=79 semicolon=39 minus=12

# hit CODE+CODE...: as on the keyboard.
hit() {
    env WAYLAND_DISPLAY="$parent" "$work/vkey" "$@" || die "vkey $*"
}
esc() {
    hit 1
}
enter_key() {
    hit 28
}
down() {
    hit 108
}

output_size() {
    niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"'
}
page() {
    debug page | grep -m1 -E '^(\{|null)'
}
on_page() {
    local reply
    reply=$(page 2>/dev/null) && jq -e ". as \$p | $1" <<<"$reply" >/dev/null
}
expect_page() {
    local deadline=$((SECONDS + 10))
    until on_page "$2"; do
        ((SECONDS < deadline)) || die "$1: $(page) $("$cli" status)"
        sleep 0.02
    done
}
row() {
    printf '(.rows[] | select(.id == "%s"))' "$1"
}
mark_is() {
    expect_page "$1 shows $2" "$(row "hotkey:$1").mark == \"$2\""
}
detail_has() {
    expect_page "$1 says $2" "$(row "hotkey:$1").detail | contains(\"$2\")"
}
keyboard_there() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.keyboard' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

# to ID: by the keys, from the tabs or a row above.
to() {
    local try now
    for try in {1..15}; do
        now=$(page | jq -r .focus)
        [[ $now != "$1" ]] || return 0
        if page | jq -e --arg to "$1" --arg now "$now" '[.rows[].id] | index($to) < index($now)' >/dev/null; then
            hit 103
        else
            down
        fi
        expect_page "a row down" ".focus != \"$now\""
    done
    die "no way to $1: $(page)"
}

open_behaviour() {
    "$cli" settings
    expect_page "the page" '$p != null'
    wait_for "the keyboard" keyboard_there
    local try now
    hit 102
    hit 103
    expect_page "the tabs" '.focus == "@tabs"'
    for try in {1..8}; do
        now=$(page | jq -r .section)
        [[ $now != behaviour ]] || break
        hit 106
        expect_page "a section on" ".section != \"$now\""
    done
    expect_page "the hotkeys" "$(row hotkey:toggle).mark != null"
}

# capture ACTION: "Set" on its row.
capture() {
    to "hotkey:$1"
    enter_key
    mark_is "$1" "Press the keys…"
    expect_page "the wait" '.waiting and .hints.text == "Esc Cancel"'
}

# gone NAME: GameSnack is put away; back: it is there again.
gone() {
    wait_for "$1: put away" status_is '.hidden'
}
back() {
    wait_for "$1: back" status_is '.hidden | not'
    wait_for "$1: the surface" surface_up
}

start
wait_for "the surface" surface_up
wait_for "automatic mode" status_is '.nav'
open_behaviour
for action in toggle nav settings; do
    mark_is "$action" None
done
expect_page "no Remove for what is not set" "([.rows[] | select(.reset != null and (.id | startswith(\"hotkey:\")))] | length) == 0"

# Escape gives up, and so does the time.
capture toggle
esc
mark_is toggle None
expect_page "still open" '.sub == "" and (.waiting | not)'
capture toggle
expect_page "the time is up" "(.waiting | not) and ($(row hotkey:toggle).detail | contains(\"taken\"))"
# What the compositor has, it keeps: Mod is Alt in a nested niri, so Super
# reaches GameSnack and the config's "Mod+Q" is found there.
capture toggle
hit "$super+$key_q"
detail_has toggle "is taken in niri's config: close-window"
mark_is toggle None
[[ ! -e $ours ]] || die "written although taken"

# The first one: asked before niri's config gets its line.
capture toggle
hit "$super+$shift+$key_g"
expect_page "the question" '.sub == "include" and .focus == "cancel"'
expect_page "what is named" '[.rows[].detail] | any(contains("gamesnack.kdl")) and any(. == "include \"gamesnack.kdl\"")
    and any(contains("gamesnack-backup"))'
# Cancel changes nothing.
enter_key
expect_page "back" '.sub == "" and .focus == "hotkey:toggle"'
cmp -s "$niri_config" "$work/niri-before.kdl" || die "Cancel changed niri's config"
[[ ! -e $ours ]] || die "Cancel wrote a file"

# A config which cannot be written: the line is left to the user, no other way.
chmod 400 "$niri_config"
capture toggle
hit "$super+$shift+$key_g"
expect_page "the question" '.sub == "include" and .focus == "cancel" and .title == "Add the line yourself?"'
expect_page "no way to add it" '[.rows[].id] == ["note:what", "cancel", "self"]'
expect_page "why" "$(row note:what).detail | contains(\"is not writable\")"
esc
expect_page "back" '.sub == "" and .focus == "hotkey:toggle"'
chmod 600 "$niri_config"

# By hand: the file is written, the config is left alone, and the page says so.
capture toggle
hit "$super+$shift+$key_g"
expect_page "the question" '.sub == "include"'
down
expect_page "on Add" '.focus == "add"'
down
expect_page "on myself" '.focus == "self"'
enter_key
expect_page "the instructions" '.sub == "manual" and .focus == "copy"'
line="include \"$ours\""
expect_page "the line" "$(row note:line).detail == $(jq -n --arg line "$line" '$line')"
expect_page "not loaded" "$(row note:state).detail | contains(\"does not load gamesnack.kdl yet\")"
expect_page "the commands" "$(row note:command:show).detail | endswith(\"/bin/gamesnack show\")"
cmp -s "$niri_config" "$work/niri-before.kdl" || die "by hand changed niri's config"
grep -q "Super+Shift+G .*\"toggle\"" "$ours" || die "not in the file: $(cat "$ours")"
enter_key
expect_page "copied" "$(row copy).detail == \"Copied.\""
[[ $(env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" timeout 5 wl-paste -n) == "$line" ]] || die "not on the clipboard"
down
expect_page "on Check again" '.focus == "check"'
enter_key
expect_page "checked" "$(row note:state).detail | startswith(\"Checked: your config does not load\")"
esc
expect_page "back" '.sub == "" and .focus == "hotkey:toggle"'
mark_is toggle "Super+Shift+G"
detail_has toggle "does not load gamesnack.kdl yet"
expect_page "the warning" "$(row manual).detail | contains(\"work once it does\")"
# A further key is not asked about.
capture hide
hit "$key_f10"
mark_is hide F10
expect_page "no question" '.sub == ""'
cmp -s "$niri_config" "$work/niri-before.kdl" || die "a further key changed niri's config"
# Later the line can still be added by GameSnack.
to manual
enter_key
expect_page "the instructions" '.sub == "manual" and .focus == "copy"'
to add
enter_key
expect_page "added" '.sub == "" and ([.rows[].id] | index("manual") == null)'
capture show
hit "$key_f11"
mark_is show F11
detail_has show "Set."
mark_is toggle "Super+Shift+G"
[[ $(head -n 1 "$niri_config") == 'include "gamesnack.kdl"' ]] || die "no include line: $(cat "$niri_config")"
cmp -s "$niri_config.gamesnack-backup" "$work/niri-before.kdl" || die "no copy of the config"
grep -q "Super+Shift+G .*\"toggle\"" "$ours" || die "not in the file: $(cat "$ours")"
expect_page "Remove is there" "$(row hotkey:toggle).reset != null"

# niri has read it: the hotkey puts GameSnack away, the page with it, and brings
# it back, where automatic mode takes over.
sleep 1
start_at=${EPOCHREALTIME/[.,]/}
hit "$super+$shift+$key_g"
gone "the hotkey"
printf 'hotkey to put away: %d ms\n' $(((${EPOCHREALTIME/[.,]/} - start_at) / 1000))
status_is '(.settings or .nav) | not' || die "the page stayed: $("$cli" status)"
hit "$super+$shift+$key_g"
back "the hotkey"
wait_for "automatic mode" status_is '.nav'
wait_for "its keyboard" keyboard_there
# One key each way, which does nothing the second time.
hit "$key_f10"
gone "the hotkey to hide"
hit "$key_f10"
sleep 0.7
status_is '.hidden' || die "hide brought it back"
hit "$key_f11"
back "the hotkey to show"
hit "$key_f11"
sleep 0.7
status_is '.hidden | not' || die "show put it away"
wait_for "automatic mode" status_is '.nav'
wait_for "its keyboard" keyboard_there

# Keys for the other two: no more questions. F9 alone, and the key with the
# comma together with Shift, which is another sign.
open_behaviour
capture nav
hit "$key_f9"
mark_is nav F9
capture settings
hit "$super+$shift+$comma"
mark_is settings "Super+Shift+,"
grep -q "Super+Shift+comma .*\"settings\"" "$ours" || die "not in the file: $(cat "$ours")"
[[ $(grep -c gamesnack "$niri_config") == 1 ]] || die "a second include line"
# A window takes the keys during the wait: given up, the page stays.
capture nav
start_probe
wait_for "navigation mode ended" status_is '.nav | not'
expect_page "given up" "(.waiting | not) and ($(row hotkey:nav).detail | contains(\"lost the keyboard\"))"
types plain
stop_probe
wait_for "automatic mode" status_is '.nav'
"$cli" nav off
wait_for "the page closed" status_is '.settings | not'
sleep 1
hit "$super+$shift+$comma"
wait_for "the hotkey for the settings" status_is '.settings'
esc
wait_for "closed" status_is '.settings | not'
"$cli" nav off
status_is '.nav | not' || die "nav off"
hit "$key_f9"
wait_for "the hotkey for navigation mode" status_is '.nav'
hit "$key_f9"
wait_for "and off" status_is '.nav | not'

# A German keyboard, the keypad, and removing.
printf 'input {\n    keyboard {\n        xkb {\n            layout "de"\n        }\n    }\n}\n' >>"$niri_config"
niri validate -c "$niri_config" >/dev/null 2>&1 || die "the German config is refused"
sleep 1
open_behaviour
capture toggle
hit "$super+$semicolon"
mark_is toggle "Super+Ö"
grep -q "Super+odiaeresis " "$ours" || die "not in the file: $(cat "$ours")"
capture nav
hit "$super+$shift+$minus"
mark_is nav "Super+Shift+ß"
capture settings
hit "$super+$kp1"
mark_is settings "Super+Num 1"
grep -q "Super+KP_End " "$ours" || die "not in the file: $(cat "$ours")"
"$cli" nav off
wait_for "the page closed" status_is '.settings | not'
sleep 1
hit "$super+$semicolon"
gone "the umlaut"
hit "$super+$semicolon"
back "the umlaut"
"$cli" nav off
hit "$super+$shift+$minus"
wait_for "the sharp s with Shift" status_is '.nav'
hit "$super+$shift+$minus"
wait_for "and off" status_is '.nav | not'
hit "$super+$kp1"
wait_for "the keypad" status_is '.settings'
wait_for "its keyboard" keyboard_there

# Removed, by the pointer: the key does nothing.
open_behaviour
to hotkey:toggle
read -r x y < <(page | jq -r "$(row hotkey:toggle).reset | \"\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)\"")
read -r width height < <(output_size)
"$work/vpointer" "$width" "$height" move "$x" "$y" click
mark_is toggle None
detail_has toggle "Removed."
[[ $(cat "$ours") != *odiaeresis* ]] || die "still in the file"
# And by Delete.
to hotkey:nav
hit 111
mark_is nav None
"$cli" nav off
sleep 1
hit "$super+$semicolon"
sleep 0.7
status_is '.hidden | not' || die "a removed hotkey still works"
# Another compositor: the page shows the commands to bind by hand. There is no
# automatic mode there; "settings" brings the keys.
stop
: >"$log"
GAMESNACK_COMPOSITOR=other start
wait_for "the surface" surface_up
"$cli" settings
expect_page "the page" '$p != null'
wait_for "the keyboard" keyboard_there
hit 102
hit 103
expect_page "the tabs" '.focus == "@tabs"'
hit 106
expect_page "the commands" "[.rows[].id] | index(\"note:unsupported\") != null and index(\"note:command:toggle\") != null"
expect_page "in full" "$(row note:command:toggle).detail | endswith(\"/bin/gamesnack toggle\")"
expect_page "nothing to set" '[.rows[].id | select(startswith("hotkey:"))] == []'
no_windows "at the end"
log_clean

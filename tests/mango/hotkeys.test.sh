#!/usr/bin/env bash
# Inside a real, headless Mango: the hotkeys set on the settings page by pressing
# them, written to GameSnack's own file and, after the question, to the end of
# Mango's config, and pressed again: they put GameSnack away and bring it back,
# turn navigation mode on and off and open the settings, with a German keyboard
# as well. Only ever the config of the Mango of this run. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="gcc wayland-scanner pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client xkbcommon || skip "wayland-client or xkbcommon headers not found"
fi
enter_mango "$@"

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

mango_config=$MANGO_CONFIG_FILE
[[ $mango_config == "$HOME"/.config/mango/config.conf && $mango_config == "${XDG_RUNTIME_DIR%/run}"/* ]] ||
    die "refusing to run: Mango's config is $mango_config"
ours=${mango_config%/*}/gamesnack.conf
cp "$mango_config" "$work/mango-before.conf"
export GAMESNACK_CAPTURE_MS=4000
configure '{"output":"HEADLESS-1","autoNavigation":true}'

"$work/vkey" wait </dev/null >/dev/null 2>&1 &
pids+=("$!")

# Codes of linux/input-event-codes.h.
super=125 shift=42 alt=56 key_q=16 key_g=34 key_f9=67 comma=51 kp1=79 semicolon=39 minus=12
# The layout of the keyboard which "hit" types on.
layout=us

hit() {
    XKB_DEFAULT_LAYOUT=$layout VKEY_MODIFIERS=1 "$work/vkey" "$@" || die "vkey $*"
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
            hit 108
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
    hit 28
    mark_is "$1" "Press the keys…"
    expect_page "the wait" '.waiting and .hints.text == "Esc Cancel"'
}

# Mango reads a changed file of its config again, and the keys are away for a
# moment while it does.
reread() {
    sleep 0.7
}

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

# What Mango has bound never arrives.
capture toggle
hit "$alt+$key_q"
expect_page "the time is up" "(.waiting | not) and ($(row hotkey:toggle).detail | contains(\"taken\"))"
[[ ! -e $ours ]] || die "written although taken"

# The first one: asked before Mango's config gets its line.
capture toggle
hit "$super+$shift+$key_g"
expect_page "the question" '.sub == "include" and .focus == "cancel"'
expect_page "whose config" '.title == "Add a line to Mango'"'"'s config?"'
expect_page "what is named" '[.rows[].detail] | any(contains("gamesnack.conf") and contains("at the end of"))
    and any(. == "source=./gamesnack.conf") and any(contains("gamesnack-backup"))'
# Cancel changes nothing.
hit 28
expect_page "back" '.sub == "" and .focus == "hotkey:toggle"'
cmp -s "$mango_config" "$work/mango-before.conf" || die "Cancel changed Mango's config"
[[ ! -e $ours ]] || die "Cancel wrote a file"
capture toggle
hit "$super+$shift+$key_g"
expect_page "the question" '.sub == "include"'
hit 108
expect_page "on Add" '.focus == "add"'
hit 28
mark_is toggle "Super+Shift+G"
detail_has toggle "Set."
reread
[[ $(tail -n 1 "$mango_config") == 'source=./gamesnack.conf' ]] || die "no source line: $(cat "$mango_config")"
cmp -s "$mango_config.gamesnack-backup" "$work/mango-before.conf" || die "no copy of the config"
grep -q "^bind=SUPER+SHIFT,G,spawn,.* toggle$" "$ours" || die "not in the file: $(cat "$ours")"

# Mango has read it by itself: the hotkey puts GameSnack away, the page with it,
# and brings it back, where automatic mode takes over.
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

# The other two: no more questions.
open_behaviour
capture nav
hit "$key_f9"
mark_is nav F9
reread
capture settings
hit "$super+$shift+$comma"
mark_is settings "Super+Shift+,"
[[ $(grep -c gamesnack "$mango_config") == 1 ]] || die "a second source line"
"$cli" nav off
wait_for "the page closed" status_is '.settings | not'
sleep 1
hit "$super+$shift+$comma"
wait_for "the hotkey for the settings" status_is '.settings'
wait_for "its keyboard" keyboard_there
hit 1
wait_for "closed" status_is '.settings | not'
"$cli" nav off
status_is '.nav | not' || die "nav off"
hit "$key_f9"
wait_for "the hotkey for navigation mode" status_is '.nav'
hit "$key_f9"
wait_for "and off" status_is '.nav | not'

# Over a window, where the desktop is not empty.
start_probe
hit "$super+$shift+$key_g"
gone "the hotkey over a window"
hit "$super+$shift+$key_g"
back "the hotkey over a window"
stays_off "a window is there"
stop_probe

# The page over a window keeps the keys over Mango reading its config again.
start_probe
open_behaviour
capture settings
hit "$super+$comma"
mark_is settings "Super+,"
reread
status_is '.settings and .nav' || die "the page over a window lost the keys: $("$cli" status)"
capture settings
hit "$super+$shift+$comma"
mark_is settings "Super+Shift+,"
reread
status_is '.settings and .nav' || die "the page over a window lost the keys again: $("$cli" status)"
"$cli" nav off
wait_for "the page closed" status_is '.settings | not'
stop_probe

# A German keyboard, the keypad, and removing.
printf 'xkb_rules_layout=de\n' >>"$mango_config"
layout=de
sleep 1
open_behaviour
capture toggle
hit "$super+$semicolon"
mark_is toggle "Super+Ö"
grep -q "^bind=SUPER,odiaeresis," "$ours" || die "not in the file: $(cat "$ours")"
reread
capture nav
hit "$super+$shift+$minus"
mark_is nav "Super+Shift+ß"
reread
capture settings
hit "$super+$kp1"
mark_is settings "Super+Num 1"
grep -q "^bind=SUPER,KP_End," "$ours" || die "not in the file: $(cat "$ours")"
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

# Removed, by Delete: the key does nothing.
open_behaviour
to hotkey:toggle
hit 111
mark_is toggle None
detail_has toggle "Removed."
[[ $(cat "$ours") != *odiaeresis* ]] || die "still in the file"
"$cli" nav off
wait_for "the page closed" status_is '.settings | not'
sleep 1
hit "$super+$semicolon"
sleep 0.7
status_is '.hidden | not' || die "a removed hotkey still works"

no_windows "at the end"
stop
log_clean

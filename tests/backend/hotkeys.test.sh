#!/usr/bin/env bash
# hotkeys.sh: the names of keys, what it refuses, what it writes to a file of its
# own and, once and only if allowed, to niri's config, whatever that config looks
# like. Only ever in a temporary XDG_CONFIG_HOME.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

command -v niri >/dev/null || {
    echo "skipped: niri not found"
    exit 77
}
command -v awk >/dev/null || {
    echo "skipped: awk not found"
    exit 77
}

hotkeys=$root/backend/hotkeys.sh
unset NIRI_CONFIG NIRI_SOCKET XDG_CURRENT_DESKTOP
export XDG_CONFIG_HOME=$tmp/config
export GAMESNACK_COMPOSITOR=niri
# Never the config of whoever runs this.
[[ $XDG_CONFIG_HOME == "$tmp"/* && $HOME == "$tmp"/* ]] || {
    echo "refusing to run: not a temporary config directory"
    exit 1
}
dir=$XDG_CONFIG_HOME/niri
config=$dir/config.kdl
ours=$dir/gamesnack.kdl
backup=$config.gamesnack-backup
line='include "gamesnack.kdl"'

# call COMMAND [JSON]: sets status, out and err.
call() {
    status=0
    printf '%s' "${2-}" | bash "$hotkeys" --json "$1" >"$tmp/out" 2>"$tmp/err" || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
}

# get FILTER: of the answer.
get() {
    jq -r "$1" <<<"$out"
}

plain=$'binds {\n    Mod+Shift+E { quit; }\n}\n'
# fresh [CONFIG]: nothing but a niri config with this text.
fresh() {
    chmod -R u+w "$tmp" 2>/dev/null || true
    rm -rf -- "${XDG_CONFIG_HOME:?}" "${tmp:?}/elsewhere"
    mkdir -p "$dir"
    local text=$plain
    (($# == 0)) || text=$1
    printf '%s' "$text" >"$config"
}

# Everything below the config directory: names, modes, links and content.
snapshot() {
    command find "$XDG_CONFIG_HOME" -printf '%P %y %l %m\n' | sort
    command find "$XDG_CONFIG_HOME" -type f -exec sha256sum {} + | sort
}

valid() {
    niri validate -c "$config" >/dev/null 2>&1 || fail "$1: niri refuses the config: $(cat "$config")"
}

no_leftovers() {
    local left
    left=$(command find "$tmp" -name '.gamesnack-*')
    [[ -z $left ]] || fail "$1: left behind: $left"
}

# set_ ACTION KEY [INCLUDE]
set_() {
    call set "$(jq -nc --arg action "$1" --arg key "$2" --argjson include "${3-true}" \
        '{action: $action, key: $key, include: $include}')"
}

# press ACTION QTKEY EVDEV MODS: "check" of that key press. The mods: S shift, C
# ctrl, A alt, M super, K keypad.
press() {
    local mods=0
    [[ $4 != *S* ]] || mods=$((mods + 0x02000000))
    [[ $4 != *C* ]] || mods=$((mods + 0x04000000))
    [[ $4 != *A* ]] || mods=$((mods + 0x08000000))
    [[ $4 != *M* ]] || mods=$((mods + 0x10000000))
    [[ $4 != *K* ]] || mods=$((mods + 0x20000000))
    call check "{\"action\":\"$1\",\"press\":{\"key\":$(($2)),\"scan\":$(($3 + 8)),\"mods\":$mods}}"
}

# named WANT QTKEY EVDEV MODS: the combination that press is.
named() {
    press toggle "$2" "$3" "$4"
    eq "the key $2, $3, $4" "$1" "$(get 'if .ok then .key else "refused" end')"
}

# ------------------------------------------------------------------ names of keys

fresh
# Letters, by what they say: Y and Z of a German keyboard with it.
named Super+G 0x47 34 M
named Super+Z 0x5a 21 M
named Super+Shift+G 0x47 34 MS
named Super+Ctrl+Alt+Shift+Q 0x51 16 MCAS
# Umlauts and the sharp s, German.
named Super+adiaeresis 0xc4 40 M
named Super+Shift+odiaeresis 0xd6 39 MS
named Super+udiaeresis 0xdc 26 M
named Super+ssharp 0xdf 12 M
named Super+Shift+ssharp 0x3f 12 MS
# With Shift, the key without it: German, then US.
named Super+Shift+1 0x21 2 MS
named Super+Shift+2 0x22 3 MS
named Super+Shift+3 0xa7 4 MS
named Super+Shift+6 0x26 7 MS
named Super+Shift+7 0x2f 8 MS
named Super+Shift+8 0x28 9 MS
named Super+Shift+9 0x29 10 MS
named Super+Shift+0 0x3d 11 MS
named Super+Shift+2 0x40 3 MS
named Super+Shift+8 0x2a 9 MS
named Super+Shift+comma 0x3b 51 MS
named Super+Shift+period 0x3a 52 MS
named Super+Shift+minus 0x5f 53 MS
named Super+Shift+plus 0x2a 27 MS
named Super+Shift+numbersign 0x27 43 MS
named Super+Shift+less 0x3e 86 MS
named Super+Shift+comma 0x3c 51 MS
named Super+Shift+slash 0x3f 53 MS
named Super+Shift+equal 0x2b 13 MS
# And without it.
named Super+1 0x31 2 M
named Super+comma 0x2c 51 M
named Super+period 0x2e 52 M
named Super+minus 0x2d 53 M
named Super+slash 0x2f 53 M
named Super+plus 0x2b 27 M
named Super+numbersign 0x23 43 M
named Super+less 0x3c 86 M
named Super+dead_circumflex 0x01001252 41 M
named Super+Shift+dead_circumflex 0xb0 41 MS
named Super+dead_acute 0x01001251 13 M
# The keypad, by its place, with and without Num Lock.
named Super+KP_End 0x31 79 MK
named Super+KP_End 0x01000011 79 MK
named Super+KP_Home 0x37 71 MK
named Super+KP_Insert 0x30 82 MK
named Super+KP_Add 0x2b 78 MK
named Super+KP_Enter 0x01000005 96 MK
named Super+KP_Delete 0x2c 83 MK
# F keys, alone too, and the others.
named F9 0x01000038 67 ""
named F13 0x0100003c 183 ""
named Shift+F1 0x01000030 59 S
named Ctrl+F12 0x0100003b 88 C
named Super+space 0x20 57 M
named Super+Return 0x01000004 28 M
named Alt+Tab 0x01000001 15 A
named Alt+Shift+Tab 0x01000002 15 AS
named Super+Prior 0x01000016 104 M
named Super+Next 0x01000017 109 M
named Super+Print 0x01000009 99 M
named Super+Home 0x01000010 102 M
named Super+Left 0x01000012 105 M

# What is shown is what a German keyboard has on the key.
press toggle 0xc4 40 M
eq "label of an umlaut" "Super+Ä" "$(get .label)"
press toggle 0x31 79 MK
eq "label of the keypad" "Super+Num 1" "$(get .label)"

# Unknown: with Shift, a sign on a place no layout of these has it.
press toggle 0x21 30 MS
eq "unknown shifted sign" 65 "$status"
press toggle 0x40 16 M
eq "a sign of AltGr, as no key says it" 65 "$status"

# ------------------------------------------------------------------ what is refused

# A key of its own would be taken from everything else which is typed.
for spec in "0x47 34 S" "0x47 34 -" "0x20 57 -" "0x01000004 28 -" "0x31 2 S"; do
    read -r key code mods <<<"$spec"
    press toggle "$key" "$code" "$mods"
    eq "without Super, Ctrl or Alt: $spec" 65 "$status"
    has "why: $spec" "$(get .error.message)" "Hold Super, Ctrl or Alt"
done
# GameSnack's own.
for spec in "0x2c 51" "0x46 33" "0x5a 44" "0x43 46" "0x56 47" "0x58 45" "0x41 30"; do
    read -r key code <<<"$spec"
    press toggle "$key" "$code" C
    eq "GameSnack's own: $spec" 65 "$status"
    has "why: $spec" "$(get .error.message)" "GameSnack uses"
done
named Ctrl+Alt+F 0x46 33 CA

# Nothing but a combination and an action gets into the file.
before=$(snapshot)
for bad in 'Super+G { quit; }' 'Super+G"' $'Super+G\nF1' 'Super+Nothing' 'Shift+Super+G' 'Super+Super+G' \
    'G' 'Ctrl+comma' '' '../x' 'Super+g'; do
    set_ toggle "$bad"
    eq "set '$bad'" 65 "$status"
done
for bad in quit 'toggle"' ""; do
    set_ "$bad" Super+G
    eq "action '$bad'" 65 "$status"
done
for input in "" "[]" "1" "{}{}" '{"action":"toggle","press":{"key":"x"}}'; do
    call check "$input"
    eq "check '$input'" 65 "$status"
done
eq "nothing written by refusals" "$before" "$(snapshot)"
run bash "$hotkeys" set extra
eq "usage" 64 "$status"
run bash "$hotkeys"
eq "no command" 64 "$status"

# ------------------------------------------------------------------ a first hotkey

fresh
chmod 640 "$config"
cp -p "$config" "$tmp/before.kdl"
call status
eq "status at first" 'true true false ""' \
    "$(get '"\(.ok) \(.supported) \(.included) \(.binds.toggle.key | tojson)"')"
eq "where" "$config $ours" "$(get '"\(.config) \(.file)"')"
press toggle 0x47 34 MS
eq "check says what will be needed" "true Super+Shift+G true $line $backup" \
    "$(get '"\(.ok) \(.key) \(.needsInclude) \(.line) \(.backup)"')"
before=$(snapshot)
set_ toggle Super+Shift+G false
eq "not without being allowed" 73 "$status"
eq "then nothing is written" "$before" "$(snapshot)"
set_ toggle Super+Shift+G
eq "set ($err)" 0 "$status"
eq "the answer" "true Super+Shift+G" "$(get '"\(.included) \(.binds.toggle.key)"')"
eq "the line, at the top" "$line" "$(head -n 1 "$config")"
cmp -s <(tail -n +2 "$config") "$tmp/before.kdl" || fail "the rest of the config changed"
cmp -s "$backup" "$tmp/before.kdl" || fail "the backup is not the config as it was"
eq "modes" "640 640 644" "$(stat -c %a "$config" "$backup" "$ours" | paste -sd' ')"
has "the file says whose it is" "$(cat "$ours")" "Generated by GameSnack"
has "the command in full" "$(cat "$ours")" "Super+Shift+G hotkey-overlay-title=\"Show or hide GameSnack\" { spawn \"$root/bin/gamesnack\" \"toggle\"; }"
valid "first hotkey"
no_leftovers "first hotkey"

# Further ones change the file alone.
config_before=$(stat -c '%i %y' "$config")
set_ nav Super+Shift+N false
eq "a second ($err)" 0 "$status"
set_ settings F9 false
eq "a third ($err)" 0 "$status"
eq "the config is not written again" "$config_before" "$(stat -c '%i %y' "$config")"
eq "one include" 1 "$(grep -c gamesnack "$config")"
call status
eq "all three" "Super+Shift+G Super+Shift+N F9" "$(get '[.binds.toggle, .binds.nav, .binds.settings | .key] | join(" ")')"
valid "three hotkeys"
set_ nav Super+Shift+M false
eq "changed" "Super+Shift+M" "$(get .binds.nav.key)"
[[ $(cat "$ours") != *Super+Shift+N* ]] || fail "the old one stayed"
set_ toggle Super+Shift+G false
eq "the same again" 0 "$status"

# One action each.
set_ nav Super+Shift+G
eq "the same for another" 65 "$status"
has "which has it" "$(get .error.message)" "Show or hide GameSnack"

# Removing.
call remove '{"action":"nav"}'
eq "removed ($err)" "0 " "$status $(get .binds.nav.key)"
[[ $(cat "$ours") != *Super+Shift+M* ]] || fail "still in the file"
valid "removed"
call remove '{"action":"toggle"}'
call remove '{"action":"settings"}'
eq "all removed" "0 false" "$status $(grep -q binds "$ours" && echo true || echo false)"
eq "the include stays" 1 "$(grep -c gamesnack "$config")"
valid "none left"
call remove '{"action":"settings"}'
eq "removing what is not there" 0 "$status"
no_leftovers "removing"

# ------------------------------------------------------------------ taken

fresh 'input {
    keyboard {
    }
}
binds {
    Mod+Shift+G { close-window; }
    Super+Alt+t hotkey-overlay-title="Terminal" { spawn "kitty"; }
    Ctrl+Mod+Page_Down { focus-workspace-down; }
    // Mod+Shift+A { quit; }
    /* Mod+Shift+B { quit; } */
    /-Mod+Shift+C { quit; }
    XF86AudioRaiseVolume allow-when-locked=true { spawn-sh "a } b // c"; }
}
include "more.kdl"
'
printf 'include "deeper/keys.kdl"\n' >"$dir/more.kdl"
mkdir "$dir/deeper"
printf 'binds {\n    Mod+Shift+D repeat=false { spawn "dolphin"; }\n}\n' >"$dir/deeper/keys.kdl"
valid "a config to look through"
taken() {
    set_ toggle "$1" false
    eq "taken $1: status" 65 "$status"
    has "taken $1" "$(get .error.message)" "is taken in niri's config: $2"
}
taken Super+Shift+G close-window
taken Super+Alt+T Terminal
taken Super+Ctrl+Next focus-workspace-down
taken Super+Shift+D 'spawn "dolphin"'
for free in Super+Shift+A Super+Shift+B Super+Shift+C Super+Ctrl+G; do
    set_ toggle "$free"
    eq "$free is free ($err)" 0 "$status"
done
# A later bind of the user's own wins, and the page is told.
printf 'binds {\n    Mod+Shift+D repeat=false { spawn "dolphin"; }\n    Mod+Ctrl+G { toggle-overview; }\n}\n' \
    >"$dir/deeper/keys.kdl"
call status
eq "taken since" "toggle-overview" "$(get .binds.toggle.taken)"
# "Mod" may be another key.
fresh 'input {
    mod-key "Alt"
}
binds {
    Mod+G { close-window; }
}
'
set_ toggle Alt+G
eq "Mod is Alt" 65 "$status"
set_ toggle Super+G
eq "and then not Super" 0 "$status"

# ------------------------------------------------------------------ the config's shape

# The line is there already, in any form: no other one.
for form in 'include "gamesnack.kdl"' 'include   "./gamesnack.kdl" // mine' "include \"$ours\"" \
    'include optional=true "gamesnack.kdl"' 'include r#"gamesnack.kdl"#'; do
    fresh $'binds {\n    Mod+Shift+E { quit; }\n}\n'"$form"$'\n'
    : >"$ours"
    cp "$config" "$tmp/before.kdl"
    set_ toggle Super+G false
    eq "'$form' ($err)" 0 "$status"
    cmp -s "$config" "$tmp/before.kdl" || fail "'$form': the config changed"
    [[ ! -e $backup ]] || fail "'$form': a backup of nothing"
    valid "$form"
done
# Also from a file which is included.
fresh $'include "more.kdl"\n'
printf 'include "gamesnack.kdl"\n' >"$dir/more.kdl"
: >"$ours"
set_ toggle Super+G false
eq "included further down ($err)" 0 "$status"
# Commented out is not there.
for form in '// include "gamesnack.kdl"' '/- include "gamesnack.kdl"' '/* include "gamesnack.kdl" */'; do
    fresh "$form"$'\n'
    set_ toggle Super+G
    eq "'$form' ($err)" 0 "$status"
    eq "'$form': added" "$line" "$(head -n 1 "$config")"
    valid "$form"
done
# Included and gone, which niri refuses: mended.
fresh $'include "gamesnack.kdl"\n'
set_ toggle Super+G false
eq "a missing file ($err)" 0 "$status"
valid "mended"

# Line ends of another system, and none at the end.
fresh $'binds {\r\n    Mod+Shift+E { quit; }\r\n}'
cp "$config" "$tmp/before.kdl"
set_ toggle Super+G
eq "CRLF ($err)" 0 "$status"
cmp -s "$config" <(printf 'include "gamesnack.kdl"\r\n'; cat "$tmp/before.kdl") || fail "CRLF: $(cat -A "$config")"
valid CRLF
fresh 'binds { Mod+Shift+E { quit; }; }'
set_ toggle Super+G
eq "no newline at the end" "$line"$'\n''binds { Mod+Shift+E { quit; }; }' "$(cat "$config"; echo x | tr -d 'x\n')"
[[ $(tail -c 1 "$config") == "}" ]] || fail "a newline was added at the end"
valid "no newline"
# A byte order mark stays first.
fresh $'\xef\xbb\xbfbinds { }\n'
set_ toggle Super+G
eq "BOM ($err)" 0 "$status"
cmp -s "$config" <(printf '\xef\xbb\xbf%s\nbinds { }\n' "$line") || fail "BOM: $(cat -A "$config")"
valid BOM
# An empty config.
fresh ""
set_ toggle Super+G
eq "empty ($err)" 0 "$status"
valid empty

# An older copy stays.
fresh
printf 'older\n' >"$backup"
set_ toggle Super+G
eq "with an older copy ($err)" 0 "$status"
eq "the older copy" older "$(cat "$backup")"
eq "another copy beside it" 1 "$(command find "$dir" -name 'config.kdl.gamesnack-backup-*' | wc -l)"

# A link: written through to what it names, and beside the link the new file.
fresh
mkdir "$tmp/elsewhere"
mv "$config" "$tmp/elsewhere/real.kdl"
ln -s "$tmp/elsewhere/real.kdl" "$config"
set_ toggle Super+G
eq "a link ($err)" 0 "$status"
[[ -L $config ]] || fail "the link was replaced"
eq "written through" "$line" "$(head -n 1 "$tmp/elsewhere/real.kdl")"
[[ -e $ours && ! -e $tmp/elsewhere/gamesnack.kdl ]] || fail "the file is not beside the link"
valid "a link"
no_leftovers "a link"

# Read-only, as a config which something else generates: refused, with why.
refused_as_is() {
    local before
    before=$(snapshot; [[ ! -d $tmp/elsewhere ]] || sha256sum "$tmp"/elsewhere/*)
    set_ toggle Super+G
    eq "$1: status" 1 "$status"
    has "$1: why" "$(get .error.message)" "$2"
    eq "$1: untouched" "$before" "$(snapshot; [[ ! -d $tmp/elsewhere ]] || sha256sum "$tmp"/elsewhere/*)"
}
if ((EUID != 0)); then
    fresh
    mkdir "$tmp/elsewhere"
    mv "$config" "$tmp/elsewhere/real.kdl"
    ln -s "$tmp/elsewhere/real.kdl" "$config"
    chmod 400 "$tmp/elsewhere/real.kdl"
    refused_as_is "a link to a read-only file" "is not writable"
    fresh
    chmod 400 "$config"
    refused_as_is "a read-only config" "is not writable"
    press toggle 0x47 34 M
    eq "said before the user is asked" "0 true" "$status $(get '.blocked | test("is not writable")')"
fi
fresh
ln -sfn "$tmp/nowhere" "$config"
refused_as_is "a link to nothing" "leads nowhere"

# A config which niri refuses already: left alone.
fresh $'no-such-setting {\n}\n'
refused_as_is "a config with an error" "has an error already"
[[ ! -e $ours ]] || fail "a file despite the error"

# niri refusing what would come of it: left alone, with what niri says.
fresh
mkdir -p "$tmp/fake"
real_niri=$(command -v niri)
cat >"$tmp/fake/niri" <<FAKE
#!/usr/bin/env bash
# Refuses any config which includes something.
if [[ \$1 == validate ]] && grep -q '^include' "\${@: -1}"; then
    echo '  × this niri will not have it' >&2
    exit 1
fi
exec "$real_niri" "\$@"
FAKE
chmod +x "$tmp/fake/niri"
PATH=$tmp/fake:$PATH refused_as_is "a change which niri refuses" "this niri will not have it"
[[ ! -e $ours && ! -e $backup ]] || fail "something was written all the same"
no_leftovers "refused by niri"

# No config at all.
rm -rf -- "${XDG_CONFIG_HOME:?}"
call status
eq "no config: status" "0 true" "$status $(get '.blocked | test("is not there")')"
set_ toggle Super+G
eq "no config: set" 1 "$status"
[[ ! -e $XDG_CONFIG_HOME ]] || fail "a config was made"

# NIRI_CONFIG says where niri's config is.
fresh
mv "$config" "$dir/mine.kdl"
NIRI_CONFIG=$dir/mine.kdl set_ toggle Super+G
eq "NIRI_CONFIG ($err)" 0 "$status"
eq "that one got the line" "$line" "$(head -n 1 "$dir/mine.kdl")"
[[ ! -e $config && -e $ours ]] || fail "NIRI_CONFIG: the wrong files"

# Another compositor: nothing is written, the page shows the command.
fresh
before=$(snapshot)
GAMESNACK_COMPOSITOR=hyprland call status
eq "unsupported" "false $root/bin/gamesnack" "$(get '"\(.supported) \(.command)"')"
GAMESNACK_COMPOSITOR=hyprland set_ toggle Super+G
eq "unsupported: set" 69 "$status"
eq "unsupported: untouched" "$before" "$(snapshot)"

# The command where install.sh links it, if it is this checkout's.
mkdir -p "$HOME/.local/bin"
ln -sfn "$root/bin/gamesnack" "$HOME/.local/bin/gamesnack"
call status
eq "the linked command" "$HOME/.local/bin/gamesnack" "$(get .command)"
rm "$HOME/.local/bin/gamesnack"

# Another change at work.
fresh
exec 8<"$dir"
flock 8
GAMESNACK_LOCK_WAIT=1 set_ toggle Super+G
eq "while locked" 75 "$status"
exec 8<&-

# ------------------------------------------------------------------ the line added by hand

# own ACTION KEY: "set", leaving the line to the user.
own() {
    call set "{\"action\":\"$1\",\"key\":\"$2\",\"manual\":true}"
}

fresh
cp "$config" "$tmp/before.kdl"
call status
eq "before" "false false top  include \"$ours\"" \
    "$(get '"\(.manual) \(.included) \(.where) \(.blocked) \(.manualLine)"')"
own toggle Super+G
eq "by hand ($err)" "0 true false" "$status $(get '"\(.manual) \(.included)"')"
cmp -s "$config" "$tmp/before.kdl" || fail "by hand: the config changed"
[[ ! -e $backup ]] || fail "by hand: a copy of the config"
has "by hand: the file" "$(cat "$ours")" '"toggle"'
# Further keys go the same way, unasked, and the page is not told to ask.
press show 0x47 34 MS
eq "check while by hand" "true false" "$(get '"\(.ok) \(.needsInclude)"')"
set_ show Super+Shift+G false
eq "a second ($err)" "0 true" "$status $(get .manual)"
set_ hide Super+Shift+H false
eq "a third ($err)" 0 "$status"
has "show" "$(cat "$ours")" "Super+Shift+G hotkey-overlay-title=\"Show GameSnack\" { spawn \"$root/bin/gamesnack\" \"show\"; }"
has "hide" "$(cat "$ours")" "\"Hide GameSnack\" { spawn \"$root/bin/gamesnack\" \"hide\"; }"
call status
eq "read back" "Super+G Super+Shift+G Super+Shift+H" "$(get '[.binds.toggle, .binds.show, .binds.hide | .key] | join(" ")')"
set_ hide Super+Shift+G false
eq "show's for hide" 65 "$status"
call remove '{"action":"hide"}'
eq "removed by hand ($err)" "0 " "$status $(get .binds.hide.key)"
[[ $(cat "$ours") != *Hide* ]] || fail "hide stayed"
cmp -s "$config" "$tmp/before.kdl" || fail "by hand: the config changed after all"
no_leftovers "by hand"
# The line in a file which a file of the config includes.
mkdir "$dir/deeper"
printf 'include "deeper/a.kdl"\n' >>"$config"
printf 'include "%s"\n' "$ours" >"$dir/deeper/a.kdl"
valid "the line by hand"
call reload
eq "found further down ($err)" "0 true false" "$status $(get '"\(.included) \(.manual)"')"
# A bind of the user's own before the line loses, one after it wins.
printf 'binds {\n    Mod+G { close-window; }\n}\n' >"$dir/deeper/first.kdl"
printf 'include "deeper/first.kdl"\ninclude "deeper/a.kdl"\n' >"$config"
call status
eq "theirs first" "close-window false" "$(get '"\(.binds.toggle.taken) \(.binds.toggle.theirsWin)"')"
printf 'include "deeper/a.kdl"\ninclude "deeper/first.kdl"\n' >"$config"
call status
eq "theirs last" "close-window true" "$(get '"\(.binds.toggle.taken) \(.binds.toggle.theirsWin)"')"

# The automatic way can be chosen later.
fresh
own toggle Super+G
set_ toggle Super+G true
eq "then automatic ($err)" "0 true false" "$status $(get '"\(.included) \(.manual)"')"
eq "the line now" "$line" "$(head -n 1 "$config")"

# A config niri refuses already, a read-only one, a link to nothing, none at all.
fresh $'no-such-setting {\n}\n'
own toggle Super+G
eq "beside a broken config ($err)" 0 "$status"
niri validate -c "$ours" >/dev/null 2>&1 || fail "the file alone is refused"
if ((EUID != 0)); then
    fresh
    chmod 400 "$config"
    press toggle 0x47 34 M
    eq "read-only: check" "true true" "$(get '"\(.needsInclude) \(.blocked | test("is not writable"))"')"
    own toggle Super+G
    eq "read-only: by hand ($err)" 0 "$status"
    cmp -s "$config" <(printf '%s' "$plain") || fail "read-only: the config changed"
fi
fresh
ln -sfn "$tmp/nowhere" "$config"
own toggle Super+G
eq "a link to nothing: by hand ($err)" 0 "$status"
rm -rf -- "${XDG_CONFIG_HOME:?}"
own toggle Super+G
eq "no config: by hand ($err)" 0 "$status"
[[ -e $ours && ! -e $config ]] || fail "no config: the wrong files"

finish

#!/usr/bin/env bash
# add --desktop, with entries of its own in invented data directories.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

export XDG_DATA_DIRS="$tmp/share one:$tmp/share two"
apps=$XDG_DATA_HOME/applications
one="$tmp/share one/applications"
two="$tmp/share two/applications"
mkdir -p "$apps" "$one" "$two" "$tmp/bin" "$tmp/icons"
export PATH=$tmp/bin:$PATH

# A program that says how it was started.
cat >"$tmp/bin/kettle-run" <<FAKE
#!/bin/sh
{ pwd; printf '[%s]' "\$@"; } >"$tmp/started"
FAKE
chmod +x "$tmp/bin/kettle-run"

# entry FILE [LINE...]
entry() {
    local file=$1
    shift
    mkdir -p "${file%/*}"
    printf '%s\n' "[Desktop Entry]" "Type=Application" "$@" >"$file"
}
png "$tmp/icons/big.png" 512 512
png "$tmp/icons/small.png" 64 64

entry "$one/org.example.Kettle.desktop" "# Name=Comment" "Name=Copper Kettle" \
    "Name[de]=Kupferkessel" "Name[de_AT]=Kupferkandl" "Name[sr@latin]=Bakarni" \
    'Exec=kettle-run "two words" %f %U --name=%c %% "a \\$HOME"' \
    "Path=$tmp/icons" "Icon=$tmp/icons/big.png" "[Desktop Action other]" "Name=Other" "Exec=false"

added --desktop org.example.Kettle
eq "by id" "Copper Kettle|gio launch $one/org.example.Kettle.desktop" \
    "$(stored "$id" '"\(.title)|\(.command | join(" "))"')"
eq "no warnings" "" "$err"
cover=$(stored "$id" .cover)
cmp -s -- "$cover" "$tmp/icons/big.png" || fail "the icon is not the cover: $cover"
eq "no other art" "|" "$(stored "$id" '"\(.hero)|\(.logo)"')"
game=$id

# The command starts what the entry says, without a shell.
if command -v gio >/dev/null; then
    mapfile -d '' -t command < <(jq -j '.games[0].command[] | ., "\u0000"' "$store")
    env -u DBUS_SESSION_BUS_ADDRESS "${command[@]}" >/dev/null 2>&1 || fail "gio launch failed"
    for _ in {1..100}; do
        [[ ! -s $tmp/started ]] || break
        sleep 0.05
    done
    sleep 0.1
    eq "started" "$tmp/icons"$'\n''[two words][--name=Copper Kettle][%][a $HOME]' "$(<"$tmp/started")"
fi

# The name follows the language of the messages.
for case in "de_DE.UTF-8|Kupferkessel" "de_AT.UTF-8|Kupferkandl" "de|Kupferkessel" \
    "sr_RS@latin|Bakarni" "sr_RS|Copper Kettle" "fr_FR.UTF-8|Copper Kettle" "C|Copper Kettle"; do
    LC_ALL=${case%|*} manual --json add --desktop org.example.Kettle
    eq "name for ${case%|*}" "${case#*|}" "$(jq -r .game.title <<<"$out")"
done
LC_ALL="" LC_MESSAGES=de_DE.UTF-8 LANG=C manual --json add --desktop org.example.Kettle
eq "LC_MESSAGES" Kupferkessel "$(jq -r .game.title <<<"$out")"

# Overrides.
jpg "$tmp/own.jpg"
added --desktop org.example.Kettle.desktop --title "My Kettle" --cover "$tmp/own.jpg" --logo "$tmp/own.jpg"
eq "overrides" "My Kettle|jpg|jpg" "$(stored "$id" '"\(.title)|\(.cover[-3:])|\(.logo[-3:])"')"
added --desktop org.example.Kettle --cover ""
eq "no cover wanted" "" "$(stored "$id" .cover)"
added --desktop org.example.Kettle -- true -x
eq "own command" "true -x|Copper Kettle" "$(stored "$id" '"\(.command | join(" "))|\(.title)"')"

# Icons: only a file that is large enough serves as a cover.
printf '<svg/>' >"$tmp/icons/vector.svg"
jpg "$tmp/icons/big.jpg" 256 256
jpg "$tmp/icons/narrow.jpg" 512 255
webp "$tmp/icons/x.webp" VP8X 300 300
webp "$tmp/icons/l.webp" VP8 300 300
webp "$tmp/icons/s.webp" VP8L 300 300
webp "$tmp/icons/x-small.webp" VP8X 300 100
webp "$tmp/icons/l-small.webp" VP8 100 300
webp "$tmp/icons/s-small.webp" VP8L 255 300
printf '\x89PNG\r\n\x1a\n' >"$tmp/icons/cut.png"
printf '\xff\xd8\xff\xe0\0\x02' >"$tmp/icons/cut.jpg"
for case in big.jpg:yes x.webp:yes l.webp:yes s.webp:yes small.png:no narrow.jpg:no \
    x-small.webp:no l-small.webp:no s-small.webp:no vector.svg:no absent.png:no cut.png:no cut.jpg:no; do
    entry "$apps/icon.desktop" "Name=Icon" "Exec=true" "Icon=$tmp/icons/${case%:*}"
    added --desktop icon
    got=no
    [[ -z $(stored "$id" .cover) ]] || got=yes
    eq "icon ${case%:*}" "${case#*:}" "$got"
done
# A name of a theme icon is not looked up.
entry "$apps/icon.desktop" "Name=Icon" "Exec=true" "Icon=big.png"
cd "$tmp/icons"
added --desktop icon
cd "$root"
eq "icon by name" "" "$(stored "$id" .cover)"

# Where ids are found: the user's directory first, then XDG_DATA_DIRS in order,
# then what Flatpak exports.
entry "$two/dup.desktop" "Name=Two" "Exec=true"
entry "$one/dup.desktop" "Name=One" "Exec=true"
added --desktop dup
eq "order of XDG_DATA_DIRS" One "$(stored "$id" .title)"
entry "$apps/dup.desktop" "Name=Mine" "Exec=true"
added --desktop dup
eq "the user's own first" Mine "$(stored "$id" .title)"
entry "$XDG_DATA_HOME/flatpak/exports/share/applications/org.example.User.desktop" "Name=User flatpak" "Exec=true"
entry "$GAMESNACK_FLATPAK_DIR/exports/share/applications/org.example.System.desktop" "Name=System flatpak" "Exec=true"
added --desktop org.example.User
eq "Flatpak, user" "User flatpak" "$(stored "$id" .title)"
added --desktop org.example.System
eq "Flatpak, system" "System flatpak" "$(stored "$id" .title)"
entry "$one/sub dir/tool.desktop" "Name=In a subdirectory" "Exec=true"
added --desktop "sub dir-tool"
eq "subdirectory" "In a subdirectory" "$(stored "$id" .title)"
entry "$one/org.example.desktop.desktop" "Name=Ends in desktop" "Exec=true"
added --desktop org.example.desktop
eq "an id that ends in .desktop" "Ends in desktop" "$(stored "$id" .title)"

# By file, anywhere and by any path; CRLF, spaces around "=", escapes.
mkdir -p "$tmp/a dir"
printf '[Desktop Entry]\r\nType = Application\r\nName = Tab\\there\\\\ and\\sspace \r\nExec=true\r\n' >"$tmp/a dir/-odd name.desktop"
added --desktop "$tmp/a dir/-odd name.desktop"
eq "escapes" $'Tab\there\\ and space ' "$(stored "$id" .title)"
cd "$tmp/a dir"
added --desktop "./-odd name.desktop"
eq "relative file" "$tmp/a dir/-odd name.desktop" "$(stored "$id" '.command[2]')"
added --desktop "-odd name.desktop"
eq "file without a slash" "$tmp/a dir/-odd name.desktop" "$(stored "$id" '.command[2]')"
cd "$root"

# Programs that are missing are warnings.
entry "$apps/missing.desktop" "Name=Missing" 'Exec="no such program" --x' "TryExec=also-missing"
added --desktop missing
has "missing Exec" "$err" "the program of the desktop entry is not found: no such program"
has "missing TryExec" "$err" "TryExec of the desktop entry is not found, it will not start: also-missing"
entry "$apps/bus.desktop" "Name=Bus" "DBusActivatable=true"
added --desktop bus

before=$(content)
# refused STATUS MESSAGE ENTRY
refused() {
    manual add --desktop "$3"
    eq "$3: status" "$1" "$status"
    has "$3: message" "$err" "$2"
    eq "$3: nothing changed" "$before" "$(content)"
}
entry "$apps/hidden.desktop" "Name=Hidden" "Exec=true" "Hidden=true"
entry "$one/hidden.desktop" "Name=Not hidden further down" "Exec=true"
refused 65 "marked as removed (Hidden=true)" hidden
entry "$apps/noexec.desktop" "Name=Nothing"
refused 65 "nothing to run (no Exec)" noexec
printf '[Desktop Entry]\nType=Link\nName=Link\nURL=x\n' >"$apps/link.desktop"
refused 65 "not a desktop entry of an application" link
printf 'nonsense\n' >"$apps/nonsense.desktop"
refused 65 "not a desktop entry of an application" nonsense
entry "$apps/noname.desktop" "Exec=true"
refused 65 "has no Name" noname
entry "$apps/latin1.desktop" $'Name=Bad \xff' "Exec=true"
refused 65 "not valid UTF-8" latin1
refused 66 "no desktop entry: absent" absent
refused 66 "no such desktop file" "$tmp/absent.desktop"
refused 64 "needs a file or an id" ""
# A title of one's own makes an entry without Name usable.
added --desktop noname --title Named
eq "named" Named "$(stored "$id" .title)"

no_leftovers
[[ -n $game ]]
finish

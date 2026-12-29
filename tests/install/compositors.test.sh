#!/usr/bin/env bash
# The installer and the unit on several desktops, niri not needed: what
# install.sh says by the compositor, and under which environments systemd would
# start the unit (systemd-analyze judges its conditions by its own environment,
# so none of the user's units are touched).
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

sock=/run/user/1000/niri.wayland-1.42.sock
binding="Mod+G { spawn \"$link\" \"nav\"; }"

# under VARIABLE=VALUE... -- [ARGS...]: install.sh with these set.
under() {
    local variables=()
    while [[ $1 != -- ]]; do
        variables+=("$1")
        shift
    done
    shift
    status=0
    out=$(env "${variables[@]}" PATH="$tmp/bin" bash "$co/install.sh" "$@" 2>&1) || status=$?
}

under XDG_CURRENT_DESKTOP=niri WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET="$sock" --
check "niri: install" [ "$status" = 0 ]
check "niri: binding" has "$binding"
check "niri: login" has "next niri login"
check "niri: no warning" [ "${out/no compositor GameSnack knows}" = "$out" ]

# niri installed, the script run outside any session.
under GAMESNACK_UNUSED=1 --
check "outside a session: niri's words" has "$binding"

# niri installed, another compositor running.
under XDG_CURRENT_DESKTOP=sway WAYLAND_DISPLAY=wayland-1 --
check "sway: install" [ "$status" = 0 ]
check "sway: says it is unknown" has "does not know this compositor"
check "sway: how to start it" has "$link run"
check "sway: the command to bind" has "$link nav"
check "sway: nothing of niri" [ "${out/niri}" = "$out" ]

# ------------------------------------------------------------------ without niri

rm "$tmp/bin/niri"
: >"$LOG"
under XDG_CURRENT_DESKTOP=river WAYLAND_DISPLAY=wayland-1 --
check "no niri: install" [ "$status" = 0 ]
check "no niri: unit written" [ -f "$unit" ]
check "no niri: enabled" logged "systemctl --user enable gamesnack.service"
check "no niri: warned" has "no compositor GameSnack knows"
check "no niri: nothing of niri's login" [ "${out/next niri login}" = "$out" ]

fake mango
under XDG_CURRENT_DESKTOP=mango WAYLAND_DISPLAY=wayland-0 MANGO_INSTANCE_SIGNATURE=/x --
check "mango: install" [ "$status" = 0 ]
check "mango: no warning" [ "${out/no compositor GameSnack knows}" = "$out" ]
check "mango: login" has "next Mango login"
check "mango: the line to bind" has "bind=SUPER,g,spawn,'$link' nav"
check "mango: hotkeys on the page" has "set on its settings page"
check "mango: nothing of niri" [ "${out/niri}" = "$out" ]
under GAMESNACK_UNUSED=1 --
check "mango installed, outside a session" has "next Mango login"

fake systemctl '[[ $2 != is-active ]]'
under XDG_CURRENT_DESKTOP=mango -- --now
check "mango: not running is told" has "is not running"
fake systemctl

# Uninstall needs no niri, and empties or removes the file of hotkeys all the same.
config=$XDG_CONFIG_HOME/niri/config.kdl
ours=$XDG_CONFIG_HOME/niri/gamesnack.kdl
mkdir -p "${config%/*}"
printf 'binds { }\n' >"$config"
printf 'binds {\n}\n' >"$ours"
under XDG_CURRENT_DESKTOP=mango -- --uninstall
check "uninstall without niri" [ "$status" = 0 ]
check "unit gone" absent "$unit"
check "link gone" absent "$link"
check "hotkey file gone" absent "$ours"
check "speaks of Mango's config" has "to Mango's config by hand"

# The same for Mango's: left empty while its config includes it.
mango=$HOME/.config/mango
installer
mkdir -p "$mango"
printf 'source=./gamesnack.conf\n' >"$mango/config.conf"
printf "key_mode=common\nbind=SUPER,g,spawn,'%s' toggle\n" "$link" >"$mango/gamesnack.conf"
under XDG_CURRENT_DESKTOP=mango -- --uninstall
check "mango: uninstall with hotkeys" [ "$status" = 0 ]
check "mango: the file is left, empty of binds" [ -f "$mango/gamesnack.conf" ]
check "mango: no binds" [ -z "$(grep '^bind=' "$mango/gamesnack.conf")" ]
check "mango: the config is as it was" [ "$(cat "$mango/config.conf")" = "source=./gamesnack.conf" ]

# ------------------------------------------------------------------ the unit

analyze=$(command -v systemd-analyze) || analyze=""
if [[ -z $analyze ]]; then
    echo "systemd-analyze not found: the unit's conditions are not judged"
    exit "$fails"
fi
installer
mapfile -t conditions < <(grep '^Condition' "$unit")
check "the unit has conditions" [ "${#conditions[@]}" -gt 1 ]

# starts yes|no WHAT VARIABLE=VALUE...: whether the conditions hold with those
# variables alone.
starts() {
    local want=$1 what=$2 got=yes
    shift 2
    out=$(env -i "$@" "$analyze" condition "${conditions[@]}" 2>&1) || got=no
    status=$got
    check "unit: $what" [ "$got" = "$want" ]
}
starts yes "niri" WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET="$sock"
starts yes "mango" WAYLAND_DISPLAY=wayland-0 MANGO_INSTANCE_SIGNATURE=/x
starts no "GNOME" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=GNOME
starts no "KDE" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=KDE
starts no "Hyprland" WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=abc
starts no "sway" WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=sway SWAYSOCK=/x
starts no "no display" NIRI_SOCKET="$sock"

exit "$fails"

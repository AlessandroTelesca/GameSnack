#!/usr/bin/env bash
# Which compositor this is taken to run under, by the environment: the shell's
# rule (shell/compositor/Choice.js) and the backend's
# (backend/lib/compositor.sh) give the same answer, the expected one. The
# shell's is run by a Quickshell without a screen. Exit code 77: skipped.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"

command -v qs >/dev/null || {
    echo "skipped: qs not found"
    exit 77
}

# Each row: the expected compositor, what the row stands for, and the variables.
sock() {
    printf '/run/user/1000/niri.%s.4242.sock' "$1"
}
mango=/run/user/1000/mango.sock
rows=()
# row EXPECTED NAME [VARIABLE=VALUE...]
row() {
    local want=$1 name=$2 pair json='{}'
    shift 2
    for pair; do
        json=$(jq -c --arg key "${pair%%=*}" --arg value "${pair#*=}" '.[$key] = $value' <<<"$json")
    done
    rows+=("$(jq -nc --arg want "$want" --arg name "$name" --argjson env "$json" '{$want, $name, $env}')")
}

row other "nothing set"
row niri "a niri session" WAYLAND_DISPLAY=wayland-1 "NIRI_SOCKET=$(sock wayland-1)" XDG_CURRENT_DESKTOP=niri
row niri "niri started by hand" WAYLAND_DISPLAY=wayland-1 "NIRI_SOCKET=$(sock wayland-1)"
row niri "niri, the display by its path" WAYLAND_DISPLAY=/run/user/1000/wayland-1 "NIRI_SOCKET=$(sock wayland-1)" \
    XDG_CURRENT_DESKTOP=sway
row niri "niri nested in sway" WAYLAND_DISPLAY=wayland-2 "NIRI_SOCKET=$(sock wayland-2)" XDG_CURRENT_DESKTOP=sway
row niri "niri nested in mango" WAYLAND_DISPLAY=wayland-2 "NIRI_SOCKET=$(sock wayland-2)" XDG_CURRENT_DESKTOP=mango \
    "MANGO_INSTANCE_SIGNATURE=$mango"
row niri "niri by its name only" XDG_CURRENT_DESKTOP=niri
row niri "niri among several names" XDG_CURRENT_DESKTOP=niri:GNOME
row niri "a socket without a display to compare" "NIRI_SOCKET=$(sock wayland-1)"
row niri "a socket named otherwise" WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET=/run/user/1000/other.sock
row mango "a mango session" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=mango "MANGO_INSTANCE_SIGNATURE=$mango"
row mango "mango's name in another case" XDG_CURRENT_DESKTOP=Mango
row mango "mango nested in niri" WAYLAND_DISPLAY=wayland-2 "NIRI_SOCKET=$(sock wayland-1)" XDG_CURRENT_DESKTOP=mango \
    "MANGO_INSTANCE_SIGNATURE=$mango"
row mango "mango by its signature, niri's left over" WAYLAND_DISPLAY=wayland-0 "NIRI_SOCKET=$(sock wayland-1)" \
    "MANGO_INSTANCE_SIGNATURE=$mango"
row other "another desktop with niri's socket left over" WAYLAND_DISPLAY=wayland-0 "NIRI_SOCKET=$(sock wayland-1)" \
    XDG_CURRENT_DESKTOP=sway
row other "only a socket of another display" WAYLAND_DISPLAY=wayland-0 "NIRI_SOCKET=$(sock wayland-1)"
row other "GNOME" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=GNOME
row other "KDE" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=KDE
row hyprland "a Hyprland session" WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=abc
row hyprland "Hyprland by its name only" XDG_CURRENT_DESKTOP=Hyprland
row hyprland "Hyprland started by hand" WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=abc
row hyprland "Hyprland by its signature, niri's left over" WAYLAND_DISPLAY=wayland-1 "NIRI_SOCKET=$(sock wayland-0)" \
    HYPRLAND_INSTANCE_SIGNATURE=abc
row hyprland "Hyprland, mango's left over" XDG_CURRENT_DESKTOP=Hyprland "MANGO_INSTANCE_SIGNATURE=$mango" \
    HYPRLAND_INSTANCE_SIGNATURE=abc
row mango "mango, Hyprland's left over" XDG_CURRENT_DESKTOP=mango "MANGO_INSTANCE_SIGNATURE=$mango" \
    HYPRLAND_INSTANCE_SIGNATURE=abc
row niri "niri nested in Hyprland" WAYLAND_DISPLAY=wayland-2 "NIRI_SOCKET=$(sock wayland-2)" \
    XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=abc
row other "told so, under Hyprland" GAMESNACK_COMPOSITOR=other XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=abc
row hyprland "told Hyprland" GAMESNACK_COMPOSITOR=hyprland XDG_CURRENT_DESKTOP=niri
row other "told so, under niri" GAMESNACK_COMPOSITOR=other WAYLAND_DISPLAY=wayland-1 "NIRI_SOCKET=$(sock wayland-1)"
row niri "told so, under nothing" GAMESNACK_COMPOSITOR=niri
row mango "told mango" GAMESNACK_COMPOSITOR=mango XDG_CURRENT_DESKTOP=niri

# ------------------------------------------------------------------ the backend's

for entry in "${rows[@]}"; do
    mapfile -t variables < <(jq -r '.env | to_entries[] | "\(.key)=\(.value)"' <<<"$entry")
    # shellcheck disable=SC2016  # for the inner shell
    got=$(env -i "PATH=$PATH" "${variables[@]}" bash -euc '. "$1"; compositor' _ "$root/backend/lib/compositor.sh")
    eq "backend: $(jq -r .name <<<"$entry")" "$(jq -r .want <<<"$entry")" "$got"
done

# ------------------------------------------------------------------ the shell's

mkdir -p "$tmp/probe" "$tmp/qs-runtime"
chmod 700 "$tmp/qs-runtime"
cp "$root/shell/compositor/Choice.js" "$tmp/probe/"
cat >"$tmp/probe/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "Choice.js" as Choice

ShellRoot {
    Component.onCompleted: {
        const rows = JSON.parse(Quickshell.env("GAMESNACK_TEST_ROWS"));
        for (const row of rows)
            console.info("choice: " + Choice.compositor(name => row.env[name]));
        console.info("choice: end");
    }
}
QML
printf '%s\n' "${rows[@]}" | jq -sc . >"$tmp/rows"
env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$tmp/qs-runtime" QT_QPA_PLATFORM=offscreen NO_COLOR=1 \
    GAMESNACK_TEST_ROWS="$(<"$tmp/rows")" qs --path "$tmp/probe" >"$tmp/qs.log" 2>&1 </dev/null &
probe=$!
for ((i = 0; i < 200; i++)); do
    grep -q 'choice: end' "$tmp/qs.log" && break
    kill -0 "$probe" 2>/dev/null || break
    sleep 0.05
done
kill "$probe" 2>/dev/null || true
wait "$probe" 2>/dev/null || true
grep -q 'choice: end' "$tmp/qs.log" || {
    cat "$tmp/qs.log"
    fail "the shell's rule did not run"
    finish
}
mapfile -t answers < <(sed -n 's/.*choice: \([a-z]*\).*/\1/p' "$tmp/qs.log" | sed '/^end$/d')
eq "as many answers as rows" "${#rows[@]}" "${#answers[@]}"
for index in "${!rows[@]}"; do
    eq "shell: $(jq -r .name <<<"${rows[index]}")" "$(jq -r .want <<<"${rows[index]}")" "${answers[index]-}"
done

finish

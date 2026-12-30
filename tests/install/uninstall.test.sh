#!/usr/bin/env bash
# --remove takes away its own links and nothing of the user's.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

mkdir -p "$XDG_CONFIG_HOME/gamesnack" "$XDG_DATA_HOME/gamesnack" "$XDG_CACHE_HOME/gamesnack" "${unit%/*}"
echo '{}' >"$XDG_CONFIG_HOME/gamesnack/settings.json"
echo '{}' >"$XDG_DATA_HOME/gamesnack/state.json"
echo '[]' >"$XDG_CACHE_HOME/gamesnack/library.json"
echo other >"${unit%/*}/other.service"

before=$(snapshot)
installer --remove --yes
check "nothing installed" [ "$status" = 0 ]
check "nothing installed: nothing changed" [ "$(snapshot)" = "$before" ]
check "nothing installed: nothing stopped" unlogged 'disable|stop'

installer --install --yes
mkdir -p "${wants%/*}"
ln -s "$co/build/gamesnack.service" "$wants"
rm "$tmp/bin/meson" "$tmp/bin/cc" "$tmp/bin/ninja"
installer --remove --yes
check "remove needs no build tools" [ "$status" = 0 ]
check "disabled and stopped" logged "systemctl --user disable --now gamesnack.service"
check "daemon-reload" logged "systemctl --user daemon-reload"
check "unit gone" absent "$unit"
check "wants gone" absent "$wants"
check "link gone" absent "$link"
for file in "$XDG_CONFIG_HOME/gamesnack/settings.json" "$XDG_DATA_HOME/gamesnack/state.json" \
    "$XDG_CACHE_HOME/gamesnack/library.json" "${unit%/*}/other.service"; do
    check "kept $file" [ -f "$file" ]
done
check "no hotkey note without hotkeys" [ "${out/note: hotkeys}" = "$out" ]
fake meson "$meson"
fake cc
fake ninja

# Partly installed: the command link is gone.
installer --install --yes
rm "$link"
installer --remove --yes
check "partly installed" [ "$status" = 0 ]
check "partly installed: unit gone" absent "$unit"

# A manager which refuses does not keep the links.
installer --install --yes
fake systemctl '[[ $2 != disable ]]'
installer --remove --yes
check "disable failure" [ "$status" = 0 ]
check "disable failure is told" has "note: could not stop the service"
check "disable failure: unit gone" absent "$unit"
fake systemctl

# A unit disabled by hand is still stopped.
installer --install --yes
rm "$unit"
installer --remove --yes
check "disabled by hand: stopped" logged "systemctl --user stop gamesnack.service"

# The old installer's unit is a file: not deleted, but told.
printf '%s\n' "$marker" >"$unit"
installer --remove --yes
check "old unit: remove" [ "$status" = 0 ]
check "old unit: kept" [ -f "$unit" ]
check "old unit: told" has "written by an older install.sh"
rm "$unit"

# Hotkeys set on the settings page are the user's: named, not touched.
mkdir -p "$XDG_CONFIG_HOME/niri" "$HOME/.config/mango" "$XDG_CONFIG_HOME/hypr"
printf 'include "gamesnack.kdl"\n' >"$XDG_CONFIG_HOME/niri/config.kdl"
echo 'binds { }' >"$XDG_CONFIG_HOME/niri/gamesnack.kdl"
echo '# keys' >"$HOME/.config/mango/gamesnack.conf"
echo '-- keys' >"$XDG_CONFIG_HOME/hypr/gamesnack.lua"
installer --install --yes
before=$(command find "$XDG_CONFIG_HOME"/{niri,mango,hypr} -type f -exec sha256sum {} + | sort)
installer --remove --yes
check "hotkeys: remove" [ "$status" = 0 ]
for file in niri/gamesnack.kdl mango/gamesnack.conf hypr/gamesnack.lua; do
    check "hotkeys: $file named" has "note: hotkeys stay in $XDG_CONFIG_HOME/$file"
done
check "hotkeys: untouched" [ "$(command find "$XDG_CONFIG_HOME"/{niri,mango,hypr} -type f -exec sha256sum {} + | sort)" = "$before" ]

exit "$fails"

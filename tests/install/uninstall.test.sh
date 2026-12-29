#!/usr/bin/env bash
# Uninstall removes its own two files and nothing of the user's.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

mkdir -p "$XDG_CONFIG_HOME/gamesnack" "$XDG_DATA_HOME/gamesnack" "$XDG_CACHE_HOME/gamesnack" "${unit%/*}"
echo '{}' >"$XDG_CONFIG_HOME/gamesnack/settings.json"
echo '{}' >"$XDG_DATA_HOME/gamesnack/state.json"
echo '[]' >"$XDG_CACHE_HOME/gamesnack/library.json"
echo other >"${unit%/*}/other.service"

installer --uninstall
check "nothing installed" [ "$status" = 0 ]
check "nothing run then" [ ! -s "$LOG" ]

installer
: >"$LOG"
before=$(snapshot)
installer --uninstall --dry-run
check "dry run changes nothing" [ "$(snapshot)" = "$before" ]
check "dry run runs nothing" [ ! -s "$LOG" ]

fake systemctl '[[ $2 != disable ]]'
installer --uninstall
check "disable failure" [ "$status" = 1 ]
check "unit kept" [ -f "$unit" ]
check "link kept" [ -L "$link" ]

fake systemctl
: >"$LOG"
installer --uninstall
check "uninstall succeeds" [ "$status" = 0 ]
check "disabled and stopped" logged "systemctl --user disable --now gamesnack.service"
check "daemon-reload" logged "systemctl --user daemon-reload"
check "unit gone" absent "$unit"
check "link gone" absent "$link"
for file in "$XDG_CONFIG_HOME/gamesnack/settings.json" "$XDG_DATA_HOME/gamesnack/state.json" \
    "$XDG_CACHE_HOME/gamesnack/library.json" "${unit%/*}/other.service"; do
    check "kept $file" [ -f "$file" ]
done
check "paths printed" has "$XDG_DATA_HOME/gamesnack"

# Hotkeys from the settings page. niri includes the file, so it stays, empty of
# binds; the config is not touched.
config=$XDG_CONFIG_HOME/niri/config.kdl
ours=$XDG_CONFIG_HOME/niri/gamesnack.kdl
mkdir -p "${config%/*}"
printf 'include "gamesnack.kdl"\nbinds { }\n' >"$config"
printf 'binds {\n    Super+G hotkey-overlay-title="Show or hide GameSnack" { spawn "gamesnack" "toggle"; }\n}\n' >"$ours"
installer
before=$(snapshot)
installer --uninstall --dry-run
check "dry run leaves the hotkeys" [ "$(snapshot)" = "$before" ]
check "dry run says so" has "hotkeys.sh uninstall"
text=$(<"$config")
installer --uninstall
check "uninstall with hotkeys" [ "$status" = 0 ]
check "file kept for the include" [ -f "$ours" ]
check "without binds" [ "$(grep -c binds "$ours")" = 0 ]
check "config untouched" [ "$(<"$config")" = "$text" ]
check "what is left is said" has 'delete the line include "gamesnack.kdl"'

# Not included: the file goes.
printf 'binds { }\n' >"$config"
installer
installer --uninstall
check "a file nobody includes is removed" absent "$ours"

exit "$fails"

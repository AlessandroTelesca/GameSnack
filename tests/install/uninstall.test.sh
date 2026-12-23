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

exit "$fails"

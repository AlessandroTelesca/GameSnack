#!/usr/bin/env bash
# Install, repeat, dry run and --now, with fake systemctl and meson.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

before=$(snapshot)
installer --dry-run --now
check "dry run succeeds" [ "$status" = 0 ]
check "dry run changes nothing" [ "$(snapshot)" = "$before" ]
check "dry run runs nothing" [ ! -s "$LOG" ]
check "dry run makes no build directory" absent "$co/build"
check "dry run says what" has "would write: $unit"

installer
check "install succeeds" [ "$status" = 0 ]
check "link" [ "$(readlink "$link")" = "$co/bin/gamesnack" ]
check "unit" grep -qxF "ExecStart=/usr/bin/env bash \"$co/bin/gamesnack\" run" "$unit"
check "no placeholder left" [ "$(grep -c '@[A-Z]*@' "$unit")" = 0 ]
check "meson setup" logged "meson setup $co/build $co/native"
check "meson compile" logged "meson compile -C $co/build"
check "daemon-reload" logged "systemctl --user daemon-reload"
check "enable" logged "systemctl --user enable gamesnack.service"
check "not started" [ "$(grep -cE 'systemctl .*(start|restart)' "$LOG")" = 0 ]
check "how to start" has "systemctl --user restart gamesnack"
check "binding" has "Mod+G { spawn \"$link\" \"nav\"; }"
check "installed link runs" [ "$(PATH=$tmp/bin "$link" version)" = "$(bash "$repo/bin/gamesnack" version)" ]

# Repeat, with a meson build there and an outdated unit.
mkdir -p "$co/build/meson-private"
: >"$co/build/meson-private/coredata.dat"
echo "# stale" >>"$unit"
: >"$LOG"
installer --now
check "repeat succeeds" [ "$status" = 0 ]
check "unit updated" [ "$(grep -c stale "$unit")" = 0 ]
check "reconfigure" logged "meson setup --reconfigure $co/build $co/native"
check "started" logged "systemctl --user restart gamesnack.service"
check "says running" has "GameSnack is running."
check "no temporary files" [ "$(command find "${unit%/*}" -type f | wc -l)" = 1 ]

fake systemctl '[[ $2 != is-active ]]'
installer --now
check "not active after start is told" has "is not running"

fake systemctl '[[ $2 != daemon-reload ]]'
installer
check "daemon-reload failure" [ "$status" = 1 ]

installer --bogus
check "usage error" [ "$status" = 64 ]
installer --help
check "help" has "usage: ./install.sh"

exit "$fails"

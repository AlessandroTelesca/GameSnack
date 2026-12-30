#!/usr/bin/env bash
# First install, updates, a moved clone, opt-outs and a failing build, with fake
# systemctl and meson.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

before=$(snapshot)
for args in "" "--bogus" "--install --remove" "--now" "--uninstall"; do
    # shellcheck disable=SC2086  # several arguments
    installer $args
    check "usage '$args'" [ "$status" = 2 ]
    check "usage '$args' is said" has "usage:"
done
check "usage errors change nothing" [ "$(snapshot)" = "$before" ]

installer --install --yes
check "install succeeds" [ "$status" = 0 ]
check "link" points "$link" "$co/bin/gamesnack"
check "unit is a link into the clone" points "$unit" "$co/build/gamesnack.service"
check "unit" grep -qxF "ExecStart=/usr/bin/env bash \"$co/bin/gamesnack\" run" "$unit"
check "unit marker" [ "$(head -n 1 "$unit")" = "$marker" ]
check "no placeholder left" [ "$(grep -c '@[A-Z]*@' "$unit")" = 0 ]
check "meson setup" logged "meson setup build/meson native"
check "meson compile" logged "meson compile -C build/meson"
check "programs in build/" [ -f "$co/build/shortcuts2json" ]
check "pad helper in build/" [ -f "$co/build/gamesnack-pad" ]
check "daemon-reload" logged "systemctl --user daemon-reload"
check "enabled and started" logged "systemctl --user enable --now gamesnack.service"
check "how to run elsewhere" has "note: GameSnack starts with"
check "last line" has "gamesnack installed"
check "installed link runs" [ "$(PATH=$tmp/bin "$link" version)" = "$(bash "$repo/bin/gamesnack" version)" ]

# An update.
before=$(snapshot)
installer --install --yes
check "update succeeds" [ "$status" = 0 ]
check "update restarts only what runs" logged "systemctl --user try-restart gamesnack.service"
check "update enables nothing" unlogged 'enable|systemctl --user (start|restart)'
check "update changes nothing" [ "$(snapshot)" = "$before" ]
check "first-time notes only once" [ "${out/note: GameSnack starts with}" = "$out" ]

# A failing build keeps the old programs and fails.
fake meson 'exit 1'
installer --install --yes
check "failing build fails" [ "$status" = 1 ]
check "failing build is told" has "building the native programs failed"
check "old program kept" [ "$(cat "$co/build/shortcuts2json")" = 1 ]
check "nothing restarted" unlogged restart

# Without SDL3 meson builds no pad helper.
fake meson '[[ $1 != compile ]] || { mkdir -p "$3"; echo 2 >"$3/shortcuts2json"; }'
installer --install --yes
check "no SDL3" [ "$status" = 0 ]
check "no SDL3 is told" has "note: no controller support"
check "new program" [ "$(cat "$co/build/shortcuts2json")" = 2 ]
check "stale helper gone" absent "$co/build/gamesnack-pad"
fake meson "$meson"

# The clone moves: every link follows, also the one "systemctl enable" made.
mkdir -p "${wants%/*}"
ln -s "$co/build/gamesnack.service" "$wants"
mv "$co" "$tmp/moved"
co=$tmp/moved
installer --install --yes
check "moved: install" [ "$status" = 0 ]
check "moved: link" points "$link" "$co/bin/gamesnack"
check "moved: unit" points "$unit" "$co/build/gamesnack.service"
check "moved: wants" points "$wants" "$co/build/gamesnack.service"

# A unit which was disabled, which removes its links, stays away.
rm "$unit" "$wants"
installer --install --yes
check "opt-out: install" [ "$status" = 0 ]
check "opt-out: unit stays away" absent "$unit"
check "opt-out: manager not asked" unlogged 'daemon-reload|enable|restart'
check "opt-out: restart line" has "restart: gamesnack to use the new version"

ln -s /dev/null "$unit"
installer --install --yes
check "masked: install" [ "$status" = 0 ]
check "masked: left alone" points "$unit" /dev/null
rm "$unit" "$link"

# No user manager: links only, and it is said.
fake systemctl 'exit 1'
installer --install --yes
check "no manager: install" [ "$status" = 0 ]
check "no manager: unit linked" points "$unit" "$co/build/gamesnack.service"
check "no manager: only asked" [ "$(cat <(grep '^systemctl' "$LOG"))" = "systemctl --user show-environment" ]
check "no manager: first" has "restart: no systemd user session"
installer --install --yes
check "no manager: later" has "restart: gamesnack to use the new version"

rm "$tmp/bin/sqlite3" "$tmp/bin/curl"
installer --install --yes
check "optional tools are told" has "note: sqlite3 not found"
check "optional curl is told" has "note: curl not found"

check "start menu entry" grep -qxF "Exec=gamesnack show" "$repo/gamesnack.desktop"
if command -v desktop-file-validate >/dev/null; then
    check "start menu entry is valid" desktop-file-validate "$repo/gamesnack.desktop"
fi

exit "$fails"

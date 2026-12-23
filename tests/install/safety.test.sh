#!/usr/bin/env bash
# Root, missing tools, failing build, and files which are not ours.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

# untouched STATUS MESSAGE ARGS...: fails that way and changes and runs nothing.
untouched() {
    local want=$1 message=$2 before
    shift 2
    before=$(snapshot)
    : >"$LOG"
    installer "$@"
    check "$message: status $want" [ "$status" = "$want" ]
    check "$message" has "$message"
    check "$message: nothing changed" [ "$(snapshot)" = "$before" ]
    check "$message: nothing run" [ ! -s "$LOG" ]
}

export GAMESNACK_INSTALL_UID=0
untouched 77 "as root"
untouched 77 "as root" --uninstall
unset GAMESNACK_INSTALL_UID

mv "$tmp/bin/jq" "$tmp/jq"
mv "$tmp/bin/qs" "$tmp/qs"
untouched 69 "missing required tools: qs jq."
mv "$tmp/jq" "$tmp/qs" "$tmp/bin/"

mkdir -p "${link%/*}" "${unit%/*}"
echo mine >"$link"
untouched 73 "was not created by install.sh"
untouched 73 "was not created by install.sh" --uninstall
rm "$link"
ln -s /bin/true "$link"
untouched 73 "does not point into this checkout"
untouched 73 "does not point into this checkout" --uninstall
rm "$link"
ln -s "$tmp/nowhere/bin/gamesnack" "$link"
untouched 73 "does not point into this checkout"
rm "$link"
echo "[Unit]" >"$unit"
untouched 73 "was not created by install.sh"
untouched 73 "was not created by install.sh" --uninstall
rm "$unit"
ln -s /dev/null "$unit"
untouched 73 "was not created by install.sh"
rm "$unit"

# Another checkout which still exists keeps its installation.
installer
first=$co
co=$tmp/second
checkout "$co"
untouched 73 "belongs to the checkout $first"
untouched 73 "belongs to the checkout $first" --uninstall
# A moved one does not.
rm -rf "${first:?}"
installer
check "takes over from a moved checkout" [ "$status" = 0 ]
check "link moved" [ "$(readlink "$link")" = "$co/bin/gamesnack" ]

fake meson 'exit 1'
installer
check "failing build is a warning" [ "$status" = 0 ]
check "failing build is told" has "building the native programs failed"
check "enabled all the same" logged "systemctl --user enable gamesnack.service"

rm "$tmp/bin/meson" "$tmp/bin/sqlite3"
installer
check "no meson" [ "$status" = 0 ]
check "no meson is told" has "not built, missing: meson."
check "optional tool is told" has "sqlite3 not found"

exit "$fails"

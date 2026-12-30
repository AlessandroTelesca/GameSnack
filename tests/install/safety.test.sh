#!/usr/bin/env bash
# Root, missing tools, files which are not ours, and what the installer before
# ritz-get left.
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

# untouched STATUS MESSAGE: an install fails that way, changes nothing and
# builds nothing.
untouched() {
    local want=$1 message=$2 before
    before=$(snapshot)
    installer --install --yes
    check "$message: status $want" [ "$status" = "$want" ]
    check "$message" has "$message"
    check "$message: nothing changed" [ "$(snapshot)" = "$before" ]
    check "$message: nothing built or asked" unlogged '^(meson|systemctl)'
    check "$message: no build directory" absent "$co/build"
}

export FAKE_UID=0
untouched 1 "do not run install.sh as root"
unset FAKE_UID

mkdir "$tmp/away"
for tool in qs jq meson; do mv "$tmp/bin/$tool" "$tmp/away/"; done
untouched 3 "missing: qs (try: pacman:quickshell dnf:quickshell apt:quickshell)"
check "every missing tool" has "missing: jq (try: pacman:jq"
check "every missing tool, meson" has "missing: meson (try: pacman:meson"
mv "$tmp/away/"* "$tmp/bin/"

mkdir -p "${link%/*}" "${unit%/*}"
echo mine >"$link"
untouched 1 "was not created by install.sh"
rm "$link"
ln -s /bin/true "$link"
untouched 1 "is a link to something else"
rm "$link"
echo "[Unit]" >"$unit"
untouched 1 "was not created by install.sh"
rm "$unit"
ln -s /etc/hosts "$unit"
untouched 1 "is a link to something else"
rm "$unit"

# Dead links are nobody's.
ln -s "$tmp/nowhere" "$link"
ln -s "$tmp/nowhere" "$unit"
installer --install --yes
check "dead links are replaced" [ "$status" = 0 ]
check "dead link: command" points "$link" "$co/bin/gamesnack"
check "dead link: unit" points "$unit" "$co/build/gamesnack.service"
rm "$link" "$unit"

# What the installer before ritz-get left, from a checkout which still exists:
# the command link, a unit as a real file, and what "systemctl enable" made.
old=$tmp/old
checkout "$old"
ln -s "$old/bin/gamesnack" "$link"
printf '%s\n# Checkout: %s\n[Unit]\n' "$marker" "$old" >"$unit"
mkdir -p "${wants%/*}"
ln -s "$unit" "$wants"
installer --install --yes
check "upgrade: install" [ "$status" = 0 ]
check "upgrade: command" points "$link" "$co/bin/gamesnack"
check "upgrade: unit is a link now" points "$unit" "$co/build/gamesnack.service"
check "upgrade: still enabled" points "$wants" "$unit"
check "upgrade: restarted, not enabled" logged "systemctl --user try-restart gamesnack.service"
check "upgrade: no enable" unlogged enable
installer --remove --yes
check "upgrade: remove" [ "$status" = 0 ]
check "upgrade: nothing left" [ -z "$(command find "$HOME" -type l)" ]

# Another clone takes over.
installer --install --yes
first=$co
co=$tmp/second
checkout "$co"
installer --install --yes
check "another clone: install" [ "$status" = 0 ]
check "another clone: command" points "$link" "$co/bin/gamesnack"
check "another clone: unit" points "$unit" "$co/build/gamesnack.service"

# And removing from the first leaves the second's alone.
co=$first
before=$(snapshot)
installer --remove --yes
check "other clone's links: remove" [ "$status" = 0 ]
check "other clone's links: kept" [ "$(snapshot)" = "$before" ]
check "other clone's service: not touched" unlogged 'disable|stop'

exit "$fails"

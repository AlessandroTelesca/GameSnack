#!/usr/bin/env bash
# The build that the README and the installer use: no warnings, and a program in
# the root of the build directory, where the adapter looks for it.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
for tool in meson ninja cc; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

run meson setup -Dwerror=true "$tmp/build" "$root/native"
eq "setup ($out $err)" 0 "$status"
run meson compile -C "$tmp/build"
eq "compile ($out $err)" 0 "$status"
[[ -x $tmp/build/shortcuts2json ]] || fail "no program in the build directory"

finish

#!/usr/bin/env bash
# A scan uses the launcher's local files only.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

manifest "$steam" 1 "No Artwork Here"
localconfig 1001 1:5

mkdir -p "$tmp/bin"
for tool in curl wget nc ncat socat ssh ping getent; do
    printf '#!/bin/sh\necho %s >>"%s"\nexit 1\n' "$tool" "$tmp/calls" >"$tmp/bin/$tool"
    chmod +x "$tmp/bin/$tool"
done
PATH=$tmp/bin:$PATH run "$scan"
eq "scan" 0 "$status"
[[ ! -e $tmp/calls ]] || fail "network tools were called: $(<"$tmp/calls")"

if grep -nE 'curl|wget|/dev/(tcp|udp)|https?://|/inet[46]?/' \
    "$root/backend/scan.sh" "$root/backend/adapters/steam.sh" "$root/backend/adapters/manual.sh" \
    "$root/backend/lib/vdf2json.awk" "$root/backend/lib/steam.sh" "$root/backend/lib/games.sh"; then
    fail "network use in the scanner"
fi

# And it works without any network.
if unshare --map-root-user --net true 2>/dev/null; then
    rm -rf -- "${XDG_CACHE_HOME:?}"
    run unshare --map-root-user --net "$scan"
    eq "scan without network" "0 gamesnack scan: 1 games, changed" "$status $out"
fi

finish

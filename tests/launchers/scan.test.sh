#!/usr/bin/env bash
# Both adapters through scan.sh, and no use of the network.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

export GAMESNACK_ADAPTERS_DIR=$tmp/adapters
mkdir -p "$GAMESNACK_ADAPTERS_DIR"
cp -- "$root/backend/adapters/lutris.sh" "$root/backend/adapters/heroic.sh" \
    "$GAMESNACK_ADAPTERS_DIR"

run "$scan"
eq "nothing installed" "0 gamesnack scan: 0 games, changed|" "$status $out|$err"

data=$HOME/.local/share/lutris
config=$HOME/.config/heroic
mkdir -p "$data" "$config/legendaryConfig/legendary" "$config/store_cache"
sqlite3 "$data/pga.db" "CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT,
    runner TEXT, lastplayed INTEGER, installed INTEGER, playtime REAL);
    INSERT INTO games VALUES (1, 'Copper Kettle', 'copper-kettle', 'wine', 1700000000, 1, 2);"
file "$data/coverart/copper-kettle.jpg"
printf '{"Kettle": {"title": "Lantern Road"}}' >"$config/legendaryConfig/legendary/installed.json"
printf '{"library": [{"app_name": "Kettle", "title": "Lantern Road", "art_square": "https://images.invalid/tall"}]}' \
    >"$config/store_cache/legendary_library.json"

# Commands that would reach the network, or start a launcher.
mkdir -p "$tmp/bin"
for tool in curl wget nc ncat socat ssh ping getent xdg-open heroic lutris flatpak; do
    printf '#!/bin/sh\necho %s >>"%s"\nexit 1\n' "$tool" "$tmp/calls" >"$tmp/bin/$tool"
    chmod +x "$tmp/bin/$tool"
done
export PATH=$tmp/bin:$PATH

run "$scan"
eq "scan" "0 gamesnack scan: 2 games, changed|" "$status $out|$err"
eq "library" '["heroic:legendary:Kettle","lutris:1"]' "$(jq -c 'map(.id)' "$library")"
[[ ! -e $tmp/calls ]] || fail "commands were called: $(<"$tmp/calls")"
if grep -nE 'curl|wget|/dev/(tcp|udp)|/inet[46]?/' \
    "$root/backend/adapters/lutris.sh" "$root/backend/adapters/heroic.sh"; then
    fail "network use in the adapters"
fi
if unshare --map-root-user --net true 2>/dev/null; then
    run unshare --map-root-user --net "$scan"
    eq "scan without network" "0 gamesnack scan: 2 games, unchanged" "$status $out"
fi

# An adapter that fails keeps its entries; the other one goes on.
printf 'garbage garbage garbage garbage' >"$data/pga.db"
printf '{}' >"$config/legendaryConfig/legendary/installed.json"
run "$scan"
eq "Lutris broken: status" 0 "$status"
has "Lutris broken: warning" "$err" "lutris adapter failed"
eq "Lutris broken: kept" '["lutris:1"]' "$(jq -c 'map(.id)' "$library")"

finish

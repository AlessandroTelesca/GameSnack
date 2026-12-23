#!/usr/bin/env bash
# Mutated shortcuts.vdf files: no finding of the sanitizers, and whatever is
# accepted gives valid UTF-8 JSON.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
compile "$root/tests/shortcuts/fuzz.c" "$tmp/fuzz"

entries() {
    shortcut -1294967295 'Copper Kettle' '"/opt/kettle"' 1700000000
    shortcut 5 $'Ünï " \\ \n code' '"e"' 3 1
    shortcut 6 'Runs' '"lutris"' 0 0 $'"heroic://launch?appName=A&runner=gog" \xff'
    vmap 2
    printf '\3float\0abcd\7uint64\0abcdefgh'
    vstr appname 'No id'
    vend
}
document entries >"$tmp/sample"

rounds=500000
status=0
timeout 120 "$tmp/fuzz" "$tmp/sample" "$rounds" >"$tmp/out" 2>"$tmp/err" || status=$?
eq "fuzz status ($(head -c 4000 "$tmp/err"))" 0 "$status"
accepted=$(tail -n 1 "$tmp/err")
# Far fewer or far more would mean that the mutations no longer test anything.
((accepted > rounds / 20 && accepted < rounds * 19 / 20)) ||
    fail "accepted $accepted of $rounds"
iconv -f utf-8 -t utf-8 "$tmp/out" >/dev/null || fail "output is not UTF-8"
eq "outputs that are JSON" "$accepted" "$(jq -n 'reduce inputs as $array (0; . + 1)' "$tmp/out")"

finish

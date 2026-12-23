#!/usr/bin/env bash
# scan.sh: writing, the lock, and adapters that fail.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

manifest "$steam" 1 "First"
run "$scan" --stdout
eq "--stdout: status" 0 "$status"
eq "--stdout: summary" "gamesnack scan: 1 games, changed" "$err"
[[ ! -e $XDG_CACHE_HOME ]] || fail "--stdout wrote into the cache"

run "$scan"
eq "first scan" "0 gamesnack scan: 1 games, changed" "$status $out"
eq "written" "$("$scan" --stdout 2>/dev/null)" "$(<"$library")"

# Unchanged: the file is not touched.
touch -d '2000-01-01' "$library"
before=$(stat -c '%i %Y' "$library")
run "$scan"
eq "second scan" "gamesnack scan: 1 games, unchanged" "$out"
eq "not rewritten" "$before" "$(stat -c '%i %Y' "$library")"

# Changed: a new file takes the place of the old one, which a reader that has it
# open keeps reading whole.
old=$(<"$library")
exec 3<"$library"
manifest "$steam" 2 "Second"
run "$scan"
eq "changed" "gamesnack scan: 2 games, changed" "$out"
eq "replaced, not overwritten" "$old" "$(cat <&3)"
exec 3<&-
eq "no leftovers" library.json "$(ls -A "${library%/*}")"
eq "no temporary files" "" "$(ls -A "$TMPDIR")"
: >"${library%/*}/.library.Ab1xYz"
run "$scan"
eq "leftover of a killed scan" library.json "$(ls -A "${library%/*}")"

rm -rf -- "${XDG_CACHE_HOME:?}"
run "$scan"
eq "after deleting the cache" "gamesnack scan: 2 games, changed" "$out"

run "$scan" --bogus
eq "unknown option" 64 "$status"
run "$scan" --stdout extra
eq "too many arguments" 64 "$status"

# The lock.
exec 8<"${library%/*}"
flock 8
GAMESNACK_LOCK_WAIT=0.2 run "$scan"
eq "locked: status" 75 "$status"
has "locked: message" "$err" "another scan is still running"
# A scan that waits gets its turn.
"$scan" >"$tmp/waiting" 2>&1 8<&- &
waiting=$!
sleep 0.3
exec 8<&-
status=0
wait "$waiting" || status=$?
eq "after waiting" "0 gamesnack scan: 2 games, unchanged" "$status $(<"$tmp/waiting")"

rm -rf -- "${XDG_CACHE_HOME:?}"
pids=()
for _ in {1..6}; do
    "$scan" >/dev/null 2>&1 &
    pids+=($!)
done
for pid in "${pids[@]}"; do
    wait "$pid" || fail "concurrent scan failed"
done
eq "after concurrent scans" 2 "$(jq length "$library")"
eq "no leftovers after concurrent scans" library.json "$(ls -A "${library%/*}")"

# Adapters. "alpha" and "beta" print what their file holds, or do what it says.
export GAMESNACK_ADAPTERS_DIR=$tmp/adapters
mkdir -p "$GAMESNACK_ADAPTERS_DIR"
rm -rf -- "${XDG_CACHE_HOME:?}"
for name in alpha beta; do
    printf 'source %q\n' "$tmp/$name.do" >"$GAMESNACK_ADAPTERS_DIR/$name.sh"
done
# prints NAME ID...
prints() {
    local name=$1 id
    shift
    for id; do
        jq -n --arg source "$name" --arg id "$id" \
            '{id: "\($source):\($id)", source: $source, title: $id, lastPlayed: 0,
              playtimeMin: 0, cover: "", hero: "", logo: "", launch: ["true"]}'
    done | jq -s . >"$tmp/$name.json"
    printf 'cat %q\n' "$tmp/$name.json" >"$tmp/$name.do"
}
listed() {
    jq -r '[.[].id] | join(" ")' "$library"
}

prints alpha b a
prints beta z
run "$scan"
eq "merged and sorted" "alpha:a alpha:b beta:z" "$(listed)"

prints alpha a c
# bad DESCRIPTION SCRIPT MESSAGE
bad() {
    printf '%s\n' "$2" >"$tmp/beta.do"
    run "$scan"
    eq "$1: status" 0 "$status"
    eq "$1: others updated, own entries kept" "alpha:a alpha:c beta:z" "$(listed)"
    has "$1: warning" "$err" "$3"
}
bad "failing adapter" "exit 3" "beta adapter failed (exit status 3), keeping"
bad "partial output, then failure" 'echo "["; exit 1' "beta adapter failed"
GAMESNACK_ADAPTER_TIMEOUT=0.3 bad "hanging adapter" "sleep 20" "beta adapter failed (exit status 124)"
bad "no output" ":" "does not match the contract"
bad "not JSON" "echo nonsense" "does not match the contract"
bad "not an array" "echo '{}'" "does not match the contract"
bad "two documents" "echo '[] []'" "does not match the contract"
entry=$(jq -c '.[0]' "$tmp/beta.json")
for change in 'del(.logo)' '.extra = 1' '.source = "alpha"' '.id = "alpha:a"' '.id = "beta:"' \
    '.title = null' '.lastPlayed = "0"' '.playtimeMin = 1.5' '.lastPlayed = -1' \
    '.cover = "relative.jpg"' '.launch = []' '.launch = "steam"' '.launch = [1]'; do
    bad "entry with $change" "echo '$(jq -c "[$change]" <<<"$entry")'" "does not match the contract"
done
bad "duplicate ids" "echo '[$entry,$entry]'" "does not match the contract"

# No games means no games.
prints beta
run "$scan"
eq "adapter with nothing" "alpha:a alpha:c" "$(listed)"

printf 'exit 1\n' >"$tmp/alpha.do"
printf 'exit 1\n' >"$tmp/beta.do"
run "$scan"
eq "all fail: the library stays" "0 gamesnack scan: 2 games, unchanged" "$status $out"
rm -- "$library"
run "$scan"
eq "all fail without a library: status" 1 "$status"
[[ ! -e $library ]] || fail "all fail without a library: one was written"

printf '[{"trunc' >"$library"
prints alpha a
run "$scan"
eq "corrupt library: status" 0 "$status"
eq "corrupt library: replaced" alpha:a "$(listed)"
has "corrupt library: warning" "$err" "cannot read the previous library"

# The Steam adapter failing keeps the Steam games.
unset GAMESNACK_ADAPTERS_DIR
rm -rf -- "${XDG_CACHE_HOME:?}"
run "$scan"
printf '"libraryfolders"\n{\n' >"$steam/steamapps/libraryfolders.vdf"
run "$scan"
eq "Steam fails: status" "0 gamesnack scan: 2 games, unchanged" "$status $out"
has "Steam fails: warning" "$err" "steam adapter failed"

# Being stopped also stops the adapters.
export GAMESNACK_ADAPTERS_DIR=$tmp/adapters
printf 'echo "$BASHPID" >%q; exec sleep 20\n' "$tmp/adapter.pid" >"$tmp/alpha.do"
prints beta
rm -f -- "${tmp:?}/adapter.pid"
"$scan" >/dev/null 2>&1 &
scanning=$!
for _ in {1..200}; do
    [[ ! -s $tmp/adapter.pid ]] || break
    sleep 0.02
done
kill "$scanning"
status=0
wait "$scanning" || status=$?
eq "stopped: status" 143 "$status"
for _ in {1..100}; do
    kill -0 "$(<"$tmp/adapter.pid")" 2>/dev/null || break
    sleep 0.02
done
! kill -0 "$(<"$tmp/adapter.pid")" 2>/dev/null || fail "the adapter is still running"
eq "stopped: no temporary files" "" "$(ls -A "$TMPDIR")"

finish

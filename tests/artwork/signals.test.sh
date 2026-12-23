#!/usr/bin/env bash
# Interruption, parallel runs and the pace of the requests.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_key
library "$(game steam:1 One)"
# The hero image never arrives. exec, so that the fake can be killed.
hang='[[ $url == $cdn/heroes/* ]] && { png; : >"$FAKE/hanging"; exec sleep 30; }; return 1'

# Starts a fetch that hangs, and sets pid. A process group of its own, as in a
# terminal, so that SIGINT is not ignored.
start() {
    rm -rf -- "${store:?}"
    rm -f -- "${FAKE:?}/hanging"
    route "$hang"
    set -m
    "$artwork" fetch >"$tmp/first.out" 2>&1 </dev/null &
    pid=$!
    set +m
    local i
    for ((i = 0; i < 200; i++)); do
        [[ ! -e $FAKE/hanging ]] || return 0
        sleep 0.05
    done
    fail "the download never started: $(<"$tmp/first.out")"
}

signals=(TERM INT HUP)
# A signal ignored when bash starts cannot be trapped, and children inherit it:
# so it is in a background job of a shell without job control.
ignored=0x$(awk '$1 == "SigIgn:" { print $2 }' /proc/$$/status)
if ((ignored & 1 << 1)); then
    echo "note: SIGINT is ignored here, so it is not tested"
    signals=(TERM HUP)
fi

for signal in "${signals[@]}"; do
    start
    reset_calls
    began=$SECONDS
    # Ctrl+C reaches the whole group, the others only the script.
    if [[ $signal == INT ]]; then
        kill -INT -- "-${pid:?}"
    else
        kill "-$signal" "$pid"
    fi
    status=0
    wait "$pid" || status=$?
    case $signal in
        TERM) eq "$signal: status" 143 "$status" ;;
        INT) eq "$signal: status" 130 "$status" ;;
        HUP) eq "$signal: status" 129 "$status" ;;
    esac
    ((SECONDS - began < 10)) || fail "$signal: not at once"
    if kill -0 -- "-${pid:?}" 2>/dev/null; then
        fail "$signal: something is still running"
        kill -KILL -- "-${pid:?}" || true
    fi
    eq "$signal: what was done is kept" "ok -" "$(outcome steam:1 cover) $(outcome steam:1 hero)"
    eq "$signal: only that" 1 "$(stored)"
    no_leftovers "$signal"
    # The lock is free, and the rest is done next time.
    unroute
    fetch
    eq "$signal: next run" "0 gamesnack artwork: 2 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
done

# While one runs, another does nothing; apply still works.
start
reset_calls
fetch
eq "second run" "75 " "$status $out"
has "second run: message" "$err" "another fetch is running"
eq "second run: calls" 0 "$(calls)"
[[ $(applied steam:1 cover) == "$store"/* ]] || fail "apply during a fetch"
# A killed run leaves files that the next one removes, not one running beside it.
: >"$store/.dl.abcdef"
: >"$store/.index.abcdef"
fetch
[[ -e $store/.dl.abcdef && -e $store/.index.abcdef ]] || fail "removed the files of a running fetch"
kill -KILL -- "-${pid:?}"
wait "$pid" || true
unroute
fetch
eq "after a killed run" 0 "$status"
# Its work directory is all that a killed run leaves.
rm -rf -- "${TMPDIR:?}"
mkdir -- "$TMPDIR"
no_leftovers "killed run"

# A damaged index is replaced.
for damaged in 'nonsense' '' '[]' '{"games": {"steam:1": {"art": {"cover": 1, "hero": {"at": "x"}}}}, "notBefore": "x"}'; do
    printf '%s' "$damaged" >"$index"
    fetch
    eq "damaged index '$damaged'" "0 ok" "$status $(outcome steam:1 cover)"
done

# At most about two requests a second unless told otherwise.
rm -rf -- "${store:?}"
library "$(game manual:p "Paced" "" /h /l)"
search "1|Paced"
reset_calls
began=${EPOCHREALTIME//[!0-9]/}
GAMESNACK_ARTWORK_INTERVAL_MS="" fetch
took=$((${EPOCHREALTIME//[!0-9]/} - began))
eq "paced" "0 3" "$status $(calls)"
((took >= 1000000)) || fail "three requests in $took us"

finish

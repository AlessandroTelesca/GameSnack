#!/usr/bin/env bash
# Fetching missing art after scans: when backend/artwork.sh is run and what its
# exit status leads to. A script made here stands for it, and an adapter for the
# launchers: nothing reaches the network. Inside a nested niri. Exit code 77:
# skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="pgrep"
enter_nested "$@"

unset GAMESNACK_NO_SCAN
export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
calls=$FAKE_DIR/calls
runs=$FAKE_DIR/runs
: >"$calls"
: >"$runs"
key=not-to-be-seen-4f1d

cat >"$GAMESNACK_ADAPTERS_DIR/fake.sh" <<'EOS'
echo run >>"$FAKE_DIR/runs"
cat "$FAKE_DIR/games.json"
EOS

# One line a call: when, and its arguments.
cat >"$GAMESNACK_ARTWORK_SCRIPT" <<'EOS'
echo "${EPOCHREALTIME/[.,]/} $*" >>"$FAKE_DIR/calls"
summary() {
    echo "gamesnack artwork: $1 downloaded, $2 not found, $3 failed, $4 games left${5-}"
}
case $(<"$FAKE_DIR/mode") in
    nothing) echo "gamesnack artwork: nothing to do" ;;
    got) summary 2 0 0 0 ;;
    more) summary 1 0 0 3 ;;
    none) summary 0 4 0 3 ;;
    stuck) summary 0 0 5 5 ;;
    unreachable)
        summary 0 0 3 2 "; stopped: SteamGridDB cannot be reached"
        exit 69
        ;;
    busy)
        echo "gamesnack artwork: another fetch is running" >&2
        exit 75
        ;;
    rejected)
        summary 0 0 0 2 "; stopped: SteamGridDB rejected the API key"
        exit 77
        ;;
    broken*)
        echo "gamesnack artwork: the store cannot be written" >&2
        read -r _ status <"$FAKE_DIR/mode"
        exit "$status"
        ;;
    slow)
        trap 'kill $! 2>/dev/null; echo term >>"$FAKE_DIR/signals"; exit 143' TERM
        echo "$$" >"$FAKE_DIR/slow.pid"
        sleep 30 &
        wait
        ;;
esac
EOS

# games COUNT: what is installed from now on.
games() {
    jq -nc --argjson count "$1" '[range($count) | {id: "fake:\(.)", source: "fake", title: "Game \(.)",
        lastPlayed: 0, playtimeMin: 0, cover: "", hero: "", logo: "", launch: ["true"]}]' >"$FAKE_DIR/games.tmp"
    mv "$FAKE_DIR/games.tmp" "$FAKE_DIR/games.json"
}

# configure [JSON-MEMBERS]: the settings, with these beside the output.
configure() {
    printf '{"output":"winit","autoNavigation":false%s}\n' "${1:+,$1}" >"$settings.tmp"
    mv "$settings.tmp" "$settings"
}
with_key="\"steamGridDbKey\":\"$key\""

mode() {
    printf '%s\n' "$1" >"$FAKE_DIR/mode"
}

count() {
    wc -l <"$1"
}

reaches() {
    (($(count "$1") >= $2))
}

# wait_calls COUNT: that many calls since the start.
wait_calls() {
    wait_for "call $1" reaches "$calls" "$1"
}

# scans COUNT: waits until that many more scans have run, and a little for what
# they lead to.
scans() {
    wait_for "$1 more scans" reaches "$runs" $(($(count "$runs") + $1))
    sleep 0.7
}

calls_are() {
    (($(count "$calls") == $1)) || die "$2: $(count "$calls") calls, not $1: $(cat "$calls")"
}

# gap N: microseconds between call N and the one before.
gap() {
    echo $(($(sed -n "$1s/ .*//p" "$calls") - $(sed -n "$(($1 - 1))s/ .*//p" "$calls")))
}

# begin MODE VAR=VALUE...: GameSnack with a fresh record, scanning often.
begin() {
    mode "$1"
    shift
    : >"$calls"
    : >"$runs"
    : >"$log"
    export GAMESNACK_SCAN_INTERVAL_MS=400 GAMESNACK_ARTWORK_PERIOD_MS=60000 \
        GAMESNACK_ARTWORK_RETRY_MS=60000 GAMESNACK_ARTWORK_PAUSE_MS=60000 "$@"
    start
    wait_for "the surface" surface_up
}

end() {
    ! grep -qF "$key" "$log" || die "the key is in the log"
    ! grep -vE '^[0-9]+ fetch$' "$calls" || die "other arguments than fetch"
    log_clean "$@"
    stop
}

games 2

# No key, or switched off: no call. A value which is neither counts as off, and
# is said.
for members in "" '"steamGridDbKey":""' "$with_key,\"onlineArtwork\":false" "$with_key,\"onlineArtwork\":\"no\""; do
    configure "$members"
    begin nothing
    scans 3
    calls_are 0 "settings {$members}"
    if [[ $members == *'"no"' ]]; then
        logged 'has an invalid "onlineArtwork", taken as false' || die "no line about the bad value"
        end 'has an invalid "onlineArtwork"'
    else
        end
    fi
done

# With a key: after the first scan, and then not for an hour unless there are new
# games or the settings change.
configure
begin nothing
scans 2
configure "$with_key,\"onlineArtwork\":true"
wait_calls 1
scans 4
calls_are 1 "nothing new"
games 3
wait_calls 2
scans 3
calls_are 2 "after the new game"
games 2
scans 3
calls_are 2 "a game gone is nothing new"
configure "$with_key,\"cardSize\":1"
wait_calls 3
scans 3
calls_are 3 "after other settings"
end

# The hour.
configure "$with_key"
begin nothing GAMESNACK_ARTWORK_PERIOD_MS=2000
wait_calls 3
(($(gap 2) >= 1900000 && $(gap 3) >= 1900000)) || die "too often: $(cat "$calls")"
end

# A game shown again, which lacks art: due at once, not in an hour.
begin nothing GAMESNACK_DEBUG=1
wait_calls 1
debug setHidden fake:0 true >/dev/null
scans 2
calls_are 1 "after hiding"
debug setHidden fake:0 false >/dev/null
wait_calls 2
scans 2
calls_are 2 "after showing again"
end
unset GAMESNACK_DEBUG

# Downloads: a scan right after, which puts them into the library, and no fetch
# for that scan.
begin got GAMESNACK_SCAN_INTERVAL_MS=600000
wait_calls 1
wait_for "the scan after it" reaches "$runs" 2
wait_for "the line about it" logged "gamesnack: artwork: 2 downloaded, 0 games left"
sleep 2
calls_are 1 "a loop"
(($(count "$runs") == 2)) || die "scans: $(count "$runs")"
end

# Games left: on after a pause, without new games, until none are or nothing
# more comes of it.
for how in more none; do
    begin "$how" GAMESNACK_ARTWORK_PAUSE_MS=1500 GAMESNACK_SCAN_INTERVAL_MS=600000
    wait_calls 3
    (($(gap 2) >= 1500000 && $(gap 3) >= 1500000)) || die "$how: no pause: $(cat "$calls")"
    mode nothing
    wait_calls 4
    sleep 2.5
    calls_are 4 "$how: after the last game"
    end
done
begin stuck GAMESNACK_ARTWORK_PAUSE_MS=500
wait_calls 1
scans 4
calls_are 1 "games left that do not get anywhere"
end

# Unreachable: not again for a while, whatever happens, and said once.
begin unreachable GAMESNACK_ARTWORK_PERIOD_MS=200 GAMESNACK_ARTWORK_RETRY_MS=3000
wait_calls 1
games 4
scans 3
calls_are 1 "before the time to try again"
wait_calls 3
(($(gap 2) >= 3000000 && $(gap 3) >= 3000000)) || die "tried too soon: $(cat "$calls")"
(($(lines "$log" "gamesnack: artwork: ") == 1)) || die "expected one line"
logged "cannot be reached or asked to wait" || die "no reason"
end "gamesnack: artwork: "

# Another fetch is running: as if nothing had happened.
begin busy
wait_calls 3
(($(lines "$log" "artwork") == 0)) || die "a line about another fetch"
mode nothing
scans 3
seen=$(count "$calls")
scans 3
calls_are "$seen" "once one has run"
end

# A rejected key: not again until the settings change, said once.
begin rejected GAMESNACK_ARTWORK_PERIOD_MS=200
wait_calls 1
games 5
scans 5
calls_are 1 "after a rejected key"
(($(lines "$log" "SteamGridDB rejected the key") == 1)) || die "expected one line"
mode nothing
configure "\"steamGridDbKey\":\"$key-new\""
wait_calls 2
end "gamesnack: artwork: "
configure "$with_key"

# Other failures: said once.
for status in 1 64 65; do
    begin "broken $status" GAMESNACK_ARTWORK_PERIOD_MS=200
    wait_calls 3
    (($(lines "$log" "gamesnack: artwork: fetch failed (exit status $status): gamesnack artwork: the store") == 1)) ||
        die "status $status: expected one line"
    end "gamesnack: artwork: "
done

# A running fetch is stopped with TERM: when fetching is switched off, and when
# GameSnack ends, by whatever means. No second one beside it.
slow_running() {
    [[ -s $FAKE_DIR/slow.pid ]] && kill -0 "$(<"$FAKE_DIR/slow.pid")" 2>/dev/null
}
slow_gone() {
    ! slow_running
}
terms() {
    reaches "$FAKE_DIR/signals" "$1"
}
: >"$FAKE_DIR/signals"
begin slow GAMESNACK_ARTWORK_PERIOD_MS=200
wait_for "the fetch" slow_running
scans 3
calls_are 1 "two at once"
[[ $(tr '\0' ' ' <"/proc/$(<"$FAKE_DIR/slow.pid")/cmdline") != *"$key"* ]] || die "the key in a command line"
configure "$with_key,\"onlineArtwork\":false"
wait_for "TERM" terms 1
wait_for "the end of it" slow_gone
scans 3
calls_are 1 "switched off"
end
terminated=1
for signal in TERM KILL; do
    configure "$with_key"
    rm -f -- "$FAKE_DIR/slow.pid"
    begin slow
    wait_for "the fetch" slow_running
    kill -"$signal" "$app"
    wait "$app" || true
    terminated=$((terminated + 1))
    wait_for "TERM after SIG$signal" terms "$terminated"
    wait_for "the end of it" slow_gone
done

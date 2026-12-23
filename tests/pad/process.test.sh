#!/usr/bin/env bash
# gamesnack-pad as a child process: the lines it prints, and how it ends.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
build_harness
harness=$tmp/harness
line='^(ready|(connected|disconnected) [0-9]+|(press|release) (up|down|left|right|a|b|x|y|lb|rb|start|back|guide)|repeat (up|down|left|right))$'

# start MODE: in the background, its output in $tmp/out. Sets pid.
start() {
    : >"$tmp/out"
    "$harness" run "$1" >"$tmp/out" 2>"$tmp/err" </dev/null &
    pid=$!
    pids+=("$pid")
}

started() {
    wait_line "$tmp/out" ready || fail "no 'ready' ($(<"$tmp/err"))"
}

# stop SIGNAL NAME
stop() {
    kill -"$1" "$pid"
    status_of "$pid"
    eq "$2: status after SIG$1 ($(<"$tmp/err"))" 0 "$status"
}

format() {
    local bad
    bad=$(LC_ALL=C grep -vE "$line" "$tmp/out" || true)
    eq "$1: lines of another format" "" "$bad"
}

start none
started
stop TERM "no pad"
eq "no pad: output" "ready" "$(<"$tmp/out")"

start plain
started
stop INT "one pad"
eq "one pad: output" $'connected 1\nready' "$(<"$tmp/out")"

# A tap of A, then the D-pad held for 800 ms: repeats from 400 ms on.
start script
wait_line "$tmp/out" 'release left' || fail "script: no release"
stop TERM "script"
format "script"
out=$(<"$tmp/out")
repeats=$(grep -c '^repeat left$' "$tmp/out" || true)
((repeats >= 1 && repeats <= 6)) || fail "script: $repeats repeats"
eq "script: output" $'connected 1\nready\npress a\nrelease a\npress left\nrelease left' \
    "$(grep -v '^repeat left$' <<<"$out")"

start held
wait_line "$tmp/out" 'release right' || fail "held at start: nothing after the release"
stop TERM "held at start"
eq "held at start: only the second time counts" \
    'connected 1,ready,press a,press right,release a,release right' \
    "$(head -n 2 "$tmp/out" | paste -sd,),$(tail -n +3 "$tmp/out" | sort | paste -sd,)"

# A reader that goes away, without and with something left to print.
for mode in plain script; do
    mkfifo "$tmp/pipe.$mode"
    "$harness" run "$mode" >"$tmp/pipe.$mode" 2>"$tmp/err" </dev/null &
    pid=$!
    pids+=("$pid")
    exec {pipe}<"$tmp/pipe.$mode"
    while IFS= read -r -t 10 -u "$pipe" got && [[ $got != ready ]]; do :; done
    exec {pipe}<&-
    status_of "$pid"
    eq "closed stdout ($mode): status ($(<"$tmp/err"))" 0 "$status"
done

status=0
"$harness" run plain >&- 2>"$tmp/err" </dev/null || status=$?
[[ $status != 99 ]] || fail "no stdout: $(<"$tmp/err")"

# The parent ends without a word to its child. The output goes to a file, so
# that a closed pipe is not what stops it.
: >"$tmp/out"
# shellcheck disable=SC2016  # for the inner shell
bash -c '"$1" run plain >"$2" 2>&1 </dev/null & echo $! >"$3"
    for ((i = 0; i < 500; i++)); do grep -qx ready "$2" && break; sleep 0.02; done' \
    parent "$harness" "$tmp/out" "$tmp/pid"
orphan=$(<"$tmp/pid")
pids+=("$orphan")
grep -qx ready "$tmp/out" || fail "parent death: the child was not ready"
ended "$orphan" || fail "parent death: the child still runs"

# Stopped at any time, also while SDL starts. Before the handler is in place
# SIGTERM ends it too, with 143.
for ((i = 0; i < 30; i++)); do
    start plain
    sleep "0.$(printf '%03d' $((i * 11 % 290)))"
    kill -TERM "$pid" 2>/dev/null || true
    status_of "$pid"
    if grep -qx ready "$tmp/out"; then
        eq "quick stop $i after 'ready' ($(<"$tmp/err"))" 0 "$status"
    else
        [[ $status == 0 || $status == 143 ]] || fail "quick stop $i: status $status ($(<"$tmp/err"))"
    fi
done

# No busy loop: CPU time over two seconds, with sticks that never rest.
start jitter
started
cpu() {
    local stat
    read -ra stat <"/proc/$pid/stat"
    echo $((stat[13] + stat[14]))
}
before=$(cpu)
sleep 2
used=$(($(cpu) - before))
hertz=$(getconf CLK_TCK)
((used * 100 / (2 * hertz) < 25)) || fail "jitter: $used clock ticks of CPU in 2 s"
stop TERM "jitter"
eq "jitter: nothing pressed" $'connected 1\nready' "$(<"$tmp/out")"

finish

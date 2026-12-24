#!/usr/bin/env bash
# After a suspend and after the clock was set, inside a nested niri. A library
# (tests/shell/clock.c) moves GameSnack's wall clock while its timers run on:
# nothing may wait for a time which is a day off, and nothing may run in a
# burst. A frozen GameSnack goes on where it was, and a locked screen stays
# locked. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep gcc"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
unset GAMESNACK_NO_SCAN
export GAMESNACK_LAUNCH_WAIT_MS=1500

gcc -Wall -Wextra -Werror -O2 -shared -fPIC -o "$work/clock.so" "$root/tests/shell/clock.c"
export GAMESNACK_TEST_CLOCK=$work/clock
printf '%-32d' 0 >"$GAMESNACK_TEST_CLOCK"
offset=0
# clock SECONDS: the wall clock of GameSnack moves by that much.
clock() {
    offset=$((offset + $1))
    printf '%-32d' "$offset" 1<>"$GAMESNACK_TEST_CLOCK"
}

export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
runs=$FAKE_DIR/runs
calls=$FAKE_DIR/calls
started=$FAKE_DIR/started
mkfifo "$FAKE_DIR/pad.fifo"
exec 8<>"$FAKE_DIR/pad.fifo"

cat >"$GAMESNACK_ADAPTERS_DIR/fake.sh" <<'EOF'
echo run >>"$FAKE_DIR/runs"
cat "$FAKE_DIR/games.json"
EOF
jq -nc '[range(3) | {id: "fake:\(.)", source: "fake", title: "Game \(.)", lastPlayed: (100 - .),
    playtimeMin: 0, cover: "", hero: "", logo: "", launch: ["true"]}]' >"$FAKE_DIR/games.json"

cat >"$GAMESNACK_ARTWORK_SCRIPT" <<'EOF'
echo "call" >>"$FAKE_DIR/calls"
[[ $(<"$FAKE_DIR/mode") != unreachable ]] || exit 69
echo "gamesnack artwork: nothing to do"
EOF

export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'EOF'
#!/usr/bin/env bash
echo "$$" >>"$FAKE_DIR/started"
[[ $(<"$FAKE_DIR/pad.mode") != crash ]] || exit 3
exec 3<>"$FAKE_DIR/pad.fifo"
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do
    printf '%s\n' "$line"
done
EOF
chmod +x "$GAMESNACK_PAD"
echo ok >"$FAKE_DIR/mode"
echo plain >"$FAKE_DIR/pad.mode"
: >"$runs"
: >"$calls"
: >"$started"

count() {
    wc -l <"$1"
}

reached() {
    (($(count "$1") >= $2))
}

# within SECONDS DESCRIPTION COMMAND...: as wait_for, with a limit of its own.
within() {
    local seconds=$1 what=$2
    local deadline=$((SECONDS + seconds))
    shift 2
    until "$@"; do
        ((SECONDS < deadline)) || die "timed out waiting for $what"
        sleep 0.05
    done
}

pad_is() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}

# run_shell [VAR=VALUE...]: GameSnack with the clock of the test.
run_shell() {
    env LD_PRELOAD="$work/clock.so" "$@" "$cli" run >>"$log" 2>&1 </dev/null &
    app=$!
    pids+=("$app")
    wait_for "GameSnack to answer" status_is true
    wait_for "the surface" surface_up
    wait_for "the library" status_is '.games == 3'
}

# A window which comes and goes, as a game.
window() {
    start_probe
    stop_probe
}

# ---------------------------------------------------- the clock is set back

run_shell
printf '{"output":"winit"}\n' >"$settings"
within 10 "automatic mode" status_is '.nav'
# A game which opens no window, then the same one again, long after: the clock
# was set back meanwhile.
press Return
within 10 "the launch" logged "gamesnack: launch "
clock -86400
within 10 "automatic mode again" pad_is '.keyboard'
launches=$(lines "$log" "gamesnack: launch ")
press Return
within 10 "the same game after the clock was set back" more_than "$launches" "$log" "gamesnack: launch "
window
within 20 "the scan after a window" reached "$runs" 2
within 10 "the pad" pad_is '.ready'
# The helper fails once, and a window closes the gate before it is started again.
window
within 10 "the pad" pad_is '.ready'
echo crash >"$FAKE_DIR/pad.mode"
start_probe
within 10 "no helper" pad_is '.running | not'
stop_probe
within 10 "a helper which fails" pad_is '.failures == 1'
start_probe
echo plain >"$FAKE_DIR/pad.mode"

clock -86400
scans=$(count "$runs")
stop_probe
# Not in a day, as the last scan for a window seems to be that far ahead.
within 20 "a scan for a window after the clock was set back" reached "$runs" $((scans + 1))
within 10 "the pad after the clock was set back" pad_is '.ready'

# A helper which says much, but slowly, is not one which floods.
for round in 1 2 3; do
    for ((i = 0; i < 90; i++)); do echo "release a"; done >&8
    sleep 1.2
done
pad_is '.ready and .failures <= 1' || die "lines counted over more than a second: $(debug pad)"

log_clean "gamesnack: controller: gamesnack-pad ended"
stop

# A game just started keeps its place for a while, not for a day.
: >"$log"
rm -f -- "$state"
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
run_shell
debug select 2 >/dev/null
nav_on
press Return
wait_for "the launch" logged "gamesnack: launch fake:2"
view_is '.ids == ["fake:0", "fake:1", "fake:2"]' || die "moved at once: $(debug view)"
clock -86400
sleep 2
window
expect_view "the game to take its place" '.ids[0] == "fake:2"'
stop

# ---------------------------------------------------- artwork

: >"$log"
printf '{"output":"winit","autoNavigation":false,"steamGridDbKey":"test-key"}\n' >"$settings"
run_shell GAMESNACK_SCAN_INTERVAL_MS=300 GAMESNACK_ARTWORK_PERIOD_MS=2000 GAMESNACK_ARTWORK_RETRY_MS=2000
within 10 "a fetch" reached "$calls" 1
# A day ahead, as after a suspend: what is due is done once, not for every hour.
before=$(count "$calls")
clock 86400
sleep 1.5
(($(count "$calls") <= before + 1)) || die "a burst of fetches: $((($(count "$calls") - before)))"
# And back, twice as far.
before=$(count "$calls")
clock -172800
within 8 "a fetch after the clock was set back" reached "$calls" $((before + 1))
# The network is not there yet; then the clock is set back.
echo unreachable >"$FAKE_DIR/mode"
within 8 "a failed fetch" logged "cannot be reached"
sleep 0.5
clock -86400
echo ok >"$FAKE_DIR/mode"
before=$(count "$calls")
within 8 "another try" reached "$calls" $((before + 1))
log_clean "gamesnack: artwork: SteamGridDB cannot be reached"
stop

# ---------------------------------------------------- frozen, as in a suspend

# Every process of GameSnack.
tree() {
    local todo=("$app") pid
    while ((${#todo[@]})); do
        pid=${todo[0]}
        todo=("${todo[@]:1}")
        echo "$pid"
        # shellcheck disable=SC2207  # numbers
        todo+=($(pgrep -P "$pid" || true))
    done
}

: >"$log"
printf '{"output":"winit"}\n' >"$settings"
run_shell
within 10 "automatic mode" status_is '.nav'
within 10 "the pad" pad_is '.ready and .mayAct'
: >"$work/lock.log"
qs --path "$root/tests/shell/lock" >>"$work/lock.log" 2>&1 </dev/null &
pids+=("$!")
wait_for "the lock" grep -qF "lock: locked" "$work/lock.log"
within 10 "no keyboard" pad_is '.keyboard | not'
mapfile -t processes < <(tree)
((${#processes[@]} >= 3)) || die "expected GameSnack, niri msg and the helper: ${processes[*]}"
view=$(debug view)
kill -STOP "${processes[@]}"
helper=$(tail -n 1 "$started")
# A button while nothing runs: it is read when everything goes on.
printf 'press a\nrelease a\npress right\nrelease right\n' >&8
clock 3600
sleep 3
kill -CONT "${processes[@]}"
within 10 "the lines" pad_is '.seen >= 4'
sleep 0.5
[[ $(debug view) == "$view" ]] || die "the pad acted on a locked screen: $(debug view)"
! logged "gamesnack: activate " || die "a game was started on a locked screen"
qs ipc --path "$root/tests/shell/lock" call lock unlock >/dev/null
within 10 "the keyboard again" pad_is '.mayAct'
[[ $(tail -n 1 "$started") == "$helper" ]] || die "the helper was started again"
press Right
wait_for "Right" status_is '.selected == 1'
# The event stream is still heard.
start_probe
nav_ended "desktop left"
stop_probe
wait_for "automatic mode" status_is '.nav'
log_clean
! logged "no event stream" || die "the event stream was lost"
stop

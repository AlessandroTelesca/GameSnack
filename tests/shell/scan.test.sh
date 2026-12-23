#!/usr/bin/env bash
# The scanner: when it runs, what a failing or hanging scan does, and that it
# costs nothing in between. Inside a nested niri, with an adapter made here:
# nothing that is installed is read. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep timeout"
enter_nested "$@"

unset GAMESNACK_NO_SCAN
export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
runs_file=$FAKE_DIR/runs
: >"$runs_file"

# Every run leaves the time it started, in microseconds.
cat >"$GAMESNACK_ADAPTERS_DIR/fake.sh" <<'EOF'
echo "${EPOCHREALTIME/[.,]/}" >>"$FAKE_DIR/runs"
[[ ! -e $FAKE_DIR/warning ]] || cat "$FAKE_DIR/warning" >&2
[[ ! -e $FAKE_DIR/hang ]] || exec -a "$FAKE_DIR/hung" sleep 30
[[ ! -e $FAKE_DIR/slow ]] || sleep "$(<"$FAKE_DIR/slow")"
[[ ! -e $FAKE_DIR/fail ]] || exit 1
cat "$FAKE_DIR/games.json"
EOF

# games COUNT: what is installed from now on.
games() {
    jq -nc --argjson count "$1" '[range($count) | {id: "fake:\(.)", source: "fake", title: "Game \(.)",
        lastPlayed: 0, playtimeMin: 0, cover: "", hero: "", logo: "", launch: ["true"]}]' >"$FAKE_DIR/games.tmp"
    mv "$FAKE_DIR/games.tmp" "$FAKE_DIR/games.json"
}

runs() {
    wc -l <"$runs_file"
}

# run_time N: when run N started.
run_time() {
    sed -n "$1p" "$runs_file"
}

runs_reach() {
    (($(runs) >= $1))
}

# more_runs COUNT: waits until that many scans have run from now on.
more_runs() {
    wait_for "$1 more scans" runs_reach $(($(runs) + $1))
}

games_are() {
    wait_for "$1 games" status_is ".games == $1"
}

# no_runs SECONDS: no scan starts within that time.
no_runs() {
    local before
    before=$(runs)
    sleep "$1"
    (($(runs) == before)) || die "a scan ran that nothing asked for"
}

window_count() {
    niri msg --json windows | jq -e "length == $1" >/dev/null
}

# open_windows COUNT, close_windows: probe windows, closed all at once.
windows=()
open_windows() {
    local i
    windows=()
    for ((i = 0; i < $1; i++)); do
        qs --path "$root/tests/shell/probe" >>"$probe_log" 2>&1 </dev/null &
        windows+=("$!")
        pids+=("$!")
        wait_for "a window" window_count $((i + 1))
    done
}
close_windows() {
    kill "${windows[@]}"
    wait "${windows[@]}" || true
    wait_for "the windows to close" window_count 0
}

# A scan at start, into a cache that does not exist yet.
rm -rf -- "$XDG_CACHE_HOME"
games 2
start
wait_for "the surface" surface_up
games_are 2
wait_for "the line about it" logged "gamesnack scan: 2 games, changed"
(($(runs) == 1)) || die "expected one scan at start"

# "refresh" from the command line, seen by the running GameSnack.
games 3
expect 0 "gamesnack scan: 3 games, changed" refresh
games_are 3
(($(runs) == 2)) || die "refresh made GameSnack scan as well"

# Windows: opening them is no reason to scan; closing several gives one scan,
# about 2 s after the last one.
open_windows 3
no_runs 2.5
games 4
close_windows
closed=${EPOCHREALTIME/[.,]/}
no_runs 1.5
more_runs 1
(($(run_time 3) - closed >= 1500000)) || die "scanned too soon after the windows closed"
games_are 4
no_runs 2.5

# Another close right after it: not sooner than 10 s after the last such scan,
# but it does come.
games 5
open_windows 1
close_windows
deadline=$((SECONDS + 15))
until runs_reach 4; do
    ((SECONDS < deadline)) || die "the last close was forgotten"
    sleep 0.1
done
gap=$(($(run_time 4) - $(run_time 3)))
((gap >= 9500000 && gap <= 12000000)) || die "scans for closed windows $gap us apart"
games_are 5
no_runs 2.5
log_clean
stop

# Nothing between two scans: no frames, no CPU time.
: >"$runs_file"
WAYLAND_DEBUG=client "$cli" run >>"$log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is '.games == 5'
wait_for "the surface" surface_up
sleep 2
frames() {
    grep -cE 'wl_surface[#@][0-9]+\.commit' "$work/wire" || true
}
ticks() {
    awk '{ sub(/.*\) /, ""); print $12 + $13 }' "/proc/$app/stat"
}
(($(frames) > 0)) || die "no frames were counted at all"
frames_before=$(frames)
ticks_before=$(ticks)
sleep 10
used=$((($(ticks) - ticks_before) * 1000 / $(getconf CLK_TCK)))
printf 'between scans: %d frames, %d ms of CPU in 10 s\n' $(($(frames) - frames_before)) "$used"
(($(frames) == frames_before)) || die "frames between scans"
((used <= 50)) || die "CPU time between scans"
stop

# The timer; its period is 5 minutes unless said otherwise.
export GAMESNACK_SCAN_INTERVAL_MS=500
: >"$runs_file"
: >"$log"
WAYLAND_DEBUG=client "$cli" run >>"$work/wire.log" 2>"$work/wire" </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is '.games == 5'
sleep 1.5
frames_before=$(frames)
more_runs 5
(($(frames) == frames_before)) || die "unchanged scans draw frames"
stop
: >"$runs_file"
start
wait_for "the surface" surface_up
games_are 5
more_runs 3
games 6
games_are 6

# Warnings: logged when they differ from the last ones only.
warnings() {
    lines "$log" "gamesnack scan: fake: $1"
}
echo "gamesnack scan: fake: a library is not there" >"$FAKE_DIR/warning"
more_runs 5
(($(warnings "a library is not there") == 1)) || die "the same warning again and again"
echo "gamesnack scan: fake: another one" >"$FAKE_DIR/warning"
more_runs 4
(($(warnings "another one") == 1)) || die "expected the new warning once"
rm "$FAKE_DIR/warning"
more_runs 3
echo "gamesnack scan: fake: another one" >"$FAKE_DIR/warning"
more_runs 3
(($(warnings "another one") == 2)) || die "a warning that is back was not logged once"
rm "$FAKE_DIR/warning"

# A failing adapter keeps the list; so does a scan which fails as a whole.
games 7
games_are 7
: >"$FAKE_DIR/fail"
more_runs 4
status_is '.games == 7' || die "a failing adapter emptied the list"
(($(lines "$log" "fake adapter failed") == 1)) || die "expected one line about the adapter"
rm "$FAKE_DIR/fail"
chmod a-w "$XDG_CACHE_HOME/gamesnack"
games 8
wait_for "the failed scan" logged "gamesnack: scan failed"
more_runs 4
status_is '.games == 7' || die "a failing scan changed the list"
(($(lines "$log" "gamesnack: scan failed") == 1)) || die "expected one line about the failed scan"
chmod u+w "$XDG_CACHE_HOME/gamesnack"
games_are 8
log_clean "gamesnack scan: " "gamesnack: scan failed"

# Never two at once, however often one is asked for.
scans() {
    pgrep -c -P "$app" -f backend/scan.sh || true
}
echo 1.2 >"$FAKE_DIR/slow"
before=$(runs)
most=0
end=$((SECONDS + 5))
while ((SECONDS < end)); do
    now=$(scans)
    ((now <= most)) || most=$now
    sleep 0.05
done
((most == 1)) || die "$most scans at once"
for ((i = before + 2; i <= $(runs); i++)); do
    (($(run_time "$i") - $(run_time $((i - 1))) >= 1200000)) || die "a scan started during another"
done
rm "$FAKE_DIR/slow"
stop

# A trigger during a scan: one more after it, and only one.
unset GAMESNACK_SCAN_INTERVAL_MS
echo 4 >"$FAKE_DIR/slow"
: >"$runs_file"
start
wait_for "the first scan" runs_reach 1
open_windows 2
close_windows
wait_for "the scan after it" runs_reach 2
gap=$(($(run_time 2) - $(run_time 1)))
((gap >= 4000000 && gap <= 6000000)) || die "the second scan $gap us after the first"
rm "$FAKE_DIR/slow"
no_runs 6
stop

# A scan that hangs is stopped, its adapters with it, and the next one works.
export GAMESNACK_SCAN_LIMIT_MS=1500 GAMESNACK_SCAN_INTERVAL_MS=3000
hung() {
    pgrep -f "$FAKE_DIR/hung" >/dev/null
}
not_hung() {
    ! hung
}
: >"$FAKE_DIR/hang"
: >"$log"
start
wait_for "a hanging scan" hung
wait_for "it to be stopped" logged "gamesnack: scan did not finish in 1.5 s, stopped"
wait_for "its processes to end" not_hung
status_is '.games == 8' || die "the list is gone"
rm "$FAKE_DIR/hang"
games 9
games_are 9
log_clean "gamesnack: scan did not finish"
stop

# GameSnack ends during a scan: nothing of it stays, nor does it hold the lock of
# "gamesnack run".
export GAMESNACK_SCAN_LIMIT_MS=60000
for signal in TERM KILL; do
    : >"$FAKE_DIR/hang"
    start
    wait_for "a hanging scan" hung
    kill -"$signal" "$app"
    wait "$app" || true
    wait_for "the scan to end after SIG$signal" not_hung
    rm "$FAKE_DIR/hang"
    : >"$log"
    start
    wait_for "the surface" surface_up
    games_are 9
    stop
done

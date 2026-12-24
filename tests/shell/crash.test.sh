#!/usr/bin/env bash
# What a crash leaves behind, inside a nested niri: a segmentation fault ends
# the process with no window and no second GameSnack, no helper stays, the lock
# is free, the state is whole and a game runs on; the next start has the whole
# picture at once. Also a configuration which cannot be loaded, and a disk which
# is full. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep prlimit"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
unset GAMESNACK_NO_SCAN
# No core dump for a crash which is meant.
ulimit -c 0

export FAKE_DIR=$work/fake
mkdir "$FAKE_DIR"
# The sample with its art, whose game starts a program which stays.
rm -rf -- "$XDG_CACHE_HOME"
"$root/tests/ui/sample-library.sh" --art 12
jq -c --arg game "$FAKE_DIR/game" 'map(.launch = ["bash", "-c", "exec -a \"$0\" sleep 120", $game])' \
    "$XDG_CACHE_HOME/gamesnack/library.json" >"$FAKE_DIR/games.json"
cat >"$GAMESNACK_ADAPTERS_DIR/sample.sh" <<'EOF'
[[ ! -e $FAKE_DIR/hang ]] || exec -a "$FAKE_DIR/hung" sleep 60
cat "$FAKE_DIR/games.json"
EOF

export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'EOF'
#!/usr/bin/env bash
echo ready
exec sleep 60
EOF
chmod +x "$GAMESNACK_PAD"

report() {
    debug report | grep -m1 '^{'
}

# The shelf with all it shows.
complete() {
    local reply
    reply=$(report 2>/dev/null) && jq -e '.count == 12 and .art == "hero" and .logo' <<<"$reply" >/dev/null
}

running() {
    pgrep -f -- "^$1" >/dev/null
}

not_running() {
    ! running "$1"
}

gone() {
    local pid
    for pid; do
        ! kill -0 "$pid" 2>/dev/null || return 1
    done
}

# Every process below GameSnack.
descendants() {
    local todo=("$app") pid child
    while ((${#todo[@]})); do
        pid=${todo[0]}
        todo=("${todo[@]:1}")
        for child in $(pgrep -P "$pid" || true); do
            echo "$child"
            todo+=("$child")
        done
    done
}

# As the unit asks before a start.
lock_free() {
    bash "$root/systemd/check-free.sh" 2>/dev/null
}

windows() {
    niri msg --json windows | jq length
}

# Those of this test: others may run at the same time.
shell_processes() {
    local pid count=0
    for pid in $(pgrep -f -- "^qs --path $root/shell\$" || true); do
        { grep -qzxF -- "XDG_CONFIG_HOME=$XDG_CONFIG_HOME" "/proc/$pid/environ"; } 2>/dev/null && count=$((count + 1))
    done
    echo "$count"
}

# ---------------------------------------------------- a crash

# The first start also builds what Qt keeps in the cache; the one after a crash
# is what counts.
start
wait_for "the whole picture" complete
nav_on
press f
wait_for "the favorite" grep -qF sample:0 "$state"
press Return
wait_for "the game" running "$FAKE_DIR/game"
: >"$FAKE_DIR/hang"
start_probe
stop_probe
wait_for "a hanging scan" running "$FAKE_DIR/hung"
wait_for "the pad helper" bash -c "$(declare -f running); running '.*$work/pad'"
mapfile -t helpers < <(descendants)
((${#helpers[@]} >= 4)) || die "expected the event stream, the helper and a scan: ${helpers[*]}"
kept=$(<"$state")

[[ $(shell_processes) == 1 ]] || die "expected one GameSnack"
kill -SEGV "$app"
status=0
wait "$app" || status=$?
((status == 139)) || die "a crash ended with status $status"
wait_for "no helper" gone "${helpers[@]}"
wait_for "no part of the scan" not_running "$FAKE_DIR/hung"
lock_free || die "the lock is still held: $(lsof "$XDG_RUNTIME_DIR"/gamesnack.*.lock 2>&1)"
[[ $(<"$state") == "$kept" ]] || die "the state changed: $(<"$state")"
running "$FAKE_DIR/game" || die "the game ended with GameSnack"
# A crash reporter, or a relaunch, would take a moment.
sleep 1
[[ $(windows) == 0 ]] || die "a window after a crash: $(niri msg --json windows)"
[[ $(shell_processes) == 0 ]] || die "GameSnack started itself again"
! compgen -G "$work/cache/quickshell/crashes/*" >/dev/null || die "Quickshell's crash handler ran"

# Back within 5 s of the crash, one of which the unit waits.
rm "$FAKE_DIR/hang"
before=${EPOCHREALTIME/[.,]/}
start
wait_for "the whole picture again" complete
took=$(((${EPOCHREALTIME/[.,]/} - before) / 1000))
printf 'from the start to the whole picture: %d ms\n' "$took"
((took < 4000)) || die "a start takes $took ms"
view_is '.favorites == ["sample:0"]' || die "the favorite is gone: $(debug view)"
stop
running "$FAKE_DIR/game" || die "the game ended with GameSnack"
pkill -f -- "^$FAKE_DIR/game" || true

# ---------------------------------------------------- a disk which is full

# Writing fails as on a full disk: no file may grow. The signal for that is
# ignored, so that the writer sees an error.
: >"$log"
export GAMESNACK_NO_SCAN=1
(
    trap '' XFSZ
    exec "$cli" run
) >>"$work/full.log" 2>&1 </dev/null &
app=$!
pids+=("$app")
wait_for "GameSnack to answer" status_is true
wait_for "the surface" surface_up
wait_for "the games" status_is '.games == 12'
prlimit --pid "$app" --fsize=0:unlimited
debug toggleFavorite sample:1 >/dev/null
expect_view "the favorite in memory" '.favorites == ["sample:0", "sample:1"]'
sleep 0.5
[[ $(<"$state") == "$kept" ]] || die "the state file was damaged: $(<"$state")"
library=$XDG_CACHE_HOME/gamesnack/library.json
cp -- "$library" "$work/library.before"
jq 'del(.[0])' "$FAKE_DIR/games.json" >"$FAKE_DIR/fewer.json"
mv "$FAKE_DIR/fewer.json" "$FAKE_DIR/games.json"
for command in "$root/backend/scan.sh" "$root/backend/settings.sh set"; do
    status=0
    # shellcheck disable=SC2086  # a script and its argument
    echo '{"cardSize": 1.2}' | (
        trap '' XFSZ
        ulimit -f 0
        exec bash $command
    ) >/dev/null 2>&1 || status=$?
    ((status != 0)) || die "$command: success on a full disk"
done
cmp -s -- "$library" "$work/library.before" || die "the library was damaged: $(<"$library")"
jq -e '.output == "winit" and has("cardSize") == false' "$settings" >/dev/null ||
    die "the settings were damaged: $(<"$settings")"
# Room again: the next change saves everything.
prlimit --pid "$app" --fsize=unlimited:unlimited
debug toggleFavorite sample:2 >/dev/null
wait_for "all favorites in the file" jq -e '.favorites == ["sample:0", "sample:1", "sample:2"]' "$state"
stop
leftovers=$(find "$XDG_DATA_HOME/gamesnack" "$XDG_CACHE_HOME/gamesnack" "${settings%/*}" -maxdepth 1 -name '.*' \
    -newer "$work/library.before")
[[ -z $leftovers ]] || die "temporary files left: $leftovers"

# ---------------------------------------------------- a broken installation

tree=$work/tree
mkdir "$tree"
cp -r -- "$root/bin" "$root/shell" "$root/backend" "$tree/"
echo "}" >>"$tree/shell/DesktopLayer.qml"
status=0
timeout 20 "$tree/bin/gamesnack" run >"$work/broken.log" 2>&1 </dev/null || status=$?
((status != 0 && status != 124)) || die "a configuration which cannot be loaded: status $status"
printf 'a configuration which cannot be loaded ends with status %d\n' "$status"
[[ $(windows) == 0 ]] || die "a window for a broken configuration"
no_surface || die "a surface for a broken configuration"
lock_free || die "the lock is held after a failed start"

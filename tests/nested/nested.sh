#!/usr/bin/env bash
# Runs a command against a throwaway niri, itself a window of a sway without a
# screen which is started here, so that nothing shows on your desktop. With
# GAMESNACK_TEST_VISIBLE=1 it is a window in the current Wayland session, to
# watch.
#
#   nested.sh -- COMMAND [ARGS...]
#
# COMMAND gets WAYLAND_DISPLAY and NIRI_SOCKET of the nested niri and its exit
# code is returned. If those cannot be established for certain, nothing is run:
# a test command must never reach the live desktop.
#
# Exit codes of the script itself: 64 usage, 70 nested session not available,
# 77 sway is missing.
set -euo pipefail

die() {
    printf 'nested.sh: %s\n' "$1" >&2
    exit "${2:-70}"
}

[[ ${1-} == -- && $# -ge 2 ]] || die "usage: nested.sh -- COMMAND [ARGS...]" 64
shift

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
timeout_s=${NESTED_TIMEOUT:-20}
# A nested niri whose window is not on screen is offered about one frame a
# second. With vsync, Mesa makes niri and its clients wait for each one, long
# enough to delay input and break tests.
export vblank_mode=0

[[ -n ${XDG_RUNTIME_DIR-} ]] || die "XDG_RUNTIME_DIR is not set"
visible=""
[[ ${GAMESNACK_TEST_VISIBLE-} != 1 ]] || visible=1
for tool in niri ccorral jq; do
    command -v "$tool" >/dev/null || die "$tool not found"
done

socket_path() {
    case $1 in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$XDG_RUNTIME_DIR" "$1" ;;
    esac
}
live_display=""
[[ -z ${WAYLAND_DISPLAY-} ]] || live_display=$(socket_path "$WAYLAND_DISPLAY")
if [[ -n $visible ]]; then
    [[ -n $live_display ]] || die "not inside a Wayland session (WAYLAND_DISPLAY is not set)"
    [[ -S $live_display ]] || die "live Wayland socket not found: $live_display"
else
    # Never a window on the desktop instead, unasked.
    command -v sway >/dev/null ||
        die "sway not found, which keeps the test windows off your desktop; GAMESNACK_TEST_VISIBLE=1 shows them there instead" 77
fi
live_niri=${NIRI_SOCKET-}
# The tests are not to read, let alone write, the config of the user's niri.
unset NIRI_CONFIG

run=""
launcher=""
command_pid=""
niri_pid=""
nested_niri=""
sway=""

# PIDs of processes whose given /proc file (cmdline or environ) has an entry
# matching the fixed string.
pids_with() {
    local file
    for file in /proc/[0-9]*/"$1"; do
        if { tr '\0' '\n' <"$file" | grep -qxF -- "$2"; } 2>/dev/null; then
            file=${file#/proc/}
            printf '%s\n' "${file%/*}"
        fi
    done
}

# alive: of the PIDs on stdin, the other processes which still run.
alive() {
    sort -u | while read -r pid; do
        if [[ $pid != "$$" && $pid != "$BASHPID" ]] && kill -0 "$pid" 2>/dev/null; then
            echo "$pid"
        fi
    done
}

# Every process of this run but sway: niri (found by its unique config path,
# whatever ccorral put in between), the launcher, the command, and anything that
# still carries the nested NIRI_SOCKET in its environment.
our_pids() {
    {
        [[ -z $launcher ]] || echo "$launcher"
        [[ -z $command_pid ]] || echo "$command_pid"
        [[ -z $run ]] || pids_with cmdline "$run/config.kdl"
        [[ -z $nested_niri ]] || pids_with environ "NIRI_SOCKET=$nested_niri"
    } | alive
}

sway_pids() {
    [[ -n $sway ]] || return 0
    {
        echo "$sway"
        pids_with cmdline "$run/sway.conf"
    } | alive
}

# end LIST: stops the processes LIST names, and kills those which do not stop.
end() {
    local pids i
    pids=$("$1")
    [[ -n $pids ]] || return 0
    kill -TERM $pids 2>/dev/null
    for ((i = 0; i < 100; i++)); do
        pids=$("$1")
        [[ -n $pids ]] || return 0
        sleep 0.05
    done
    kill -KILL $pids 2>/dev/null
}

cleanup() {
    local status=$?
    trap - EXIT
    trap '' INT TERM HUP
    set +e
    end our_pids
    # After niri, which is a client of it.
    end sway_pids
    [[ -z $launcher ]] || wait "$launcher" 2>/dev/null
    [[ -z $sway ]] || wait "$sway" 2>/dev/null
    # niri removes its sockets and lock file when it ends. Its display name
    # (wayland-N) is then free and another session may have taken it, so it is
    # never removed here: what a killed niri leaves, the next one takes over.
    # Only the IPC socket, named after niri's PID, is certainly still ours.
    [[ -z $nested_niri ]] || rm -f -- "${nested_niri:?}"
    [[ -z $run ]] || rm -rf -- "$run"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

run=$(mktemp -d "$XDG_RUNTIME_DIR/gamesnack-nested.XXXXXX")
cp -- "$here/config.kdl" "$run/config.kdl"
niri validate -c "$run/config.kdl" >"$run/niri.log" 2>&1 || {
    cat "$run/niri.log" >&2
    die "invalid config"
}

deadline=$((SECONDS + timeout_s))

# parent: the compositor in which niri is a window.
parent=$live_display
if [[ -z $visible ]]; then
    # A sway of this run alone: it shares its output among its windows, so with
    # one for several, the size of a nested niri would depend on the others. Its
    # runtime directory is this run's, so that it takes no display name of the
    # session's.
    cat >"$run/sway.conf" <<EOF
xwayland disable
default_border none
output * resolution 1920x1080
exec printf '%s' "\$WAYLAND_DISPLAY" >"$run/sway.tmp" && mv -- "$run/sway.tmp" "$run/sway.display"
EOF
    env -u DISPLAY -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u NIRI_SOCKET -u SWAYSOCK \
        ccorral -- env XDG_RUNTIME_DIR="$run" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
        sway -c "$run/sway.conf" >"$run/sway.log" 2>&1 </dev/null &
    sway=$!

    fail_sway() {
        sed 's/^/  sway: /' "$run/sway.log" >&2
        die "$1"
    }
    until [[ -s $run/sway.display ]]; do
        kill -0 "$sway" 2>/dev/null || fail_sway "headless sway exited during startup"
        ((SECONDS < deadline)) || fail_sway "timed out waiting for headless sway"
        sleep 0.05
    done
    parent=$run/$(<"$run/sway.display")
    [[ -S $parent ]] || fail_sway "headless display is not a socket: $parent"
fi

# niri runs the command after "--" once it is up, with its own WAYLAND_DISPLAY
# and NIRI_SOCKET. That is how we learn them, without guessing. Never --session.
# shellcheck disable=SC2016  # expanded by the inner shell
env -u NIRI_SOCKET -u DISPLAY -u WAYLAND_SOCKET WAYLAND_DISPLAY="$parent" \
    ccorral -- niri -c "$run/config.kdl" -- \
    bash -c 'printf "%s\n%s\n" "$WAYLAND_DISPLAY" "$NIRI_SOCKET" >"$1.tmp" && mv -- "$1.tmp" "$1"' \
    nested-env "$run/env" >"$run/niri.log" 2>&1 </dev/null &
launcher=$!

fail_start() {
    sed 's/^/  niri: /' "$run/niri.log" >&2
    die "$1"
}

until [[ -s $run/env ]]; do
    kill -0 "$launcher" 2>/dev/null || fail_start "nested niri exited during startup"
    ((SECONDS < deadline)) || fail_start "timed out waiting for nested niri"
    sleep 0.05
done

{
    IFS= read -r display
    IFS= read -r socket
} <"$run/env" || fail_start "could not read the nested environment"

[[ -n $display && -n $socket ]] || fail_start "nested display or socket is empty"
display_path=$(socket_path "$display")
[[ -S $display_path ]] || fail_start "nested display is not a socket: $display_path"
[[ -S $socket ]] || fail_start "nested niri socket is not a socket: $socket"
[[ ! $display_path -ef $parent ]] || fail_start "nested display equals the one niri is a window of"
[[ -z $live_display || ! $display_path -ef $live_display ]] ||
    fail_start "nested display equals the live one"
[[ -z $live_niri || (! $socket -ef $live_niri && $socket != "$live_niri") ]] ||
    fail_start "nested niri socket equals the live one"
# niri names its socket niri.<display>.<pid>.sock: that PID must be the niri we
# started with our private config.
[[ ${socket##*/} =~ ^niri\.(.+)\.([0-9]+)\.sock$ ]] || fail_start "unexpected socket name: $socket"
[[ ${BASH_REMATCH[1]} == "${display##*/}" ]] || fail_start "socket and display do not match"
niri_pid=${BASH_REMATCH[2]}
{ tr '\0' '\n' <"/proc/$niri_pid/cmdline" | grep -qxF -- "$run/config.kdl"; } 2>/dev/null ||
    fail_start "socket does not belong to the niri started here: $socket"

# Only now is this safe to use and, in cleanup, to remove.
nested_niri=$socket

until [[ $(NIRI_SOCKET=$nested_niri niri msg --json outputs 2>/dev/null | jq 'length' 2>/dev/null) -ge 1 ]]; do
    kill -0 "$niri_pid" 2>/dev/null || fail_start "nested niri exited during startup"
    ((SECONDS < deadline)) || fail_start "timed out waiting for the nested output"
    sleep 0.05
done

# In the background, so that signals are handled while it runs.
env -u DISPLAY -u WAYLAND_SOCKET WAYLAND_DISPLAY="$display" NIRI_SOCKET="$nested_niri" \
    "$@" <&0 &
command_pid=$!
status=0
wait "$command_pid" || status=$?
command_pid=""
exit "$status"

#!/usr/bin/env bash
# Runs a command against a throwaway niri nested in the current Wayland session.
#
#   nested.sh -- COMMAND [ARGS...]
#
# COMMAND gets WAYLAND_DISPLAY and NIRI_SOCKET of the nested niri and its exit
# code is returned. If those cannot be established for certain, nothing is run:
# a test command must never reach the live desktop.
#
# Exit codes of the script itself: 64 usage, 70 nested session not available.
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
[[ -n ${WAYLAND_DISPLAY-} ]] || die "not inside a Wayland session (WAYLAND_DISPLAY is not set)"
for tool in niri ccorral jq; do
    command -v "$tool" >/dev/null || die "$tool not found"
done

socket_path() {
    case $1 in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$XDG_RUNTIME_DIR" "$1" ;;
    esac
}
live_display=$(socket_path "$WAYLAND_DISPLAY")
[[ -S $live_display ]] || die "live Wayland socket not found: $live_display"
live_niri=${NIRI_SOCKET-}

run=""
launcher=""
command_pid=""
niri_pid=""
nested_niri=""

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

# Every process of this run: niri (found by its unique config path, whatever
# ccorral put in between), the launcher, the command, and anything that still
# carries the nested NIRI_SOCKET in its environment.
our_pids() {
    {
        [[ -z $launcher ]] || echo "$launcher"
        [[ -z $command_pid ]] || echo "$command_pid"
        [[ -z $run ]] || pids_with cmdline "$run/config.kdl"
        [[ -z $nested_niri ]] || pids_with environ "NIRI_SOCKET=$nested_niri"
    } | sort -u | while read -r pid; do
        if [[ $pid != "$$" && $pid != "$BASHPID" ]] && kill -0 "$pid" 2>/dev/null; then
            echo "$pid"
        fi
    done
}

cleanup() {
    local status=$? pids i
    trap - EXIT
    trap '' INT TERM HUP
    set +e
    pids=$(our_pids)
    if [[ -n $pids ]]; then
        kill -TERM $pids 2>/dev/null
        for ((i = 0; i < 100; i++)); do
            pids=$(our_pids)
            [[ -n $pids ]] || break
            sleep 0.05
        done
        [[ -z $pids ]] || kill -KILL $pids 2>/dev/null
    fi
    [[ -z $launcher ]] || wait "$launcher" 2>/dev/null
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

# niri runs the command after "--" once it is up, with its own WAYLAND_DISPLAY
# and NIRI_SOCKET. That is how we learn them, without guessing. Never --session.
# shellcheck disable=SC2016  # expanded by the inner shell
env -u NIRI_SOCKET -u DISPLAY -u WAYLAND_SOCKET WAYLAND_DISPLAY="$live_display" \
    ccorral -- niri -c "$run/config.kdl" -- \
    bash -c 'printf "%s\n%s\n" "$WAYLAND_DISPLAY" "$NIRI_SOCKET" >"$1.tmp" && mv -- "$1.tmp" "$1"' \
    nested-env "$run/env" >"$run/niri.log" 2>&1 </dev/null &
launcher=$!

fail_start() {
    sed 's/^/  niri: /' "$run/niri.log" >&2
    die "$1"
}

deadline=$((SECONDS + timeout_s))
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
[[ ! $display_path -ef $live_display ]] || fail_start "nested display equals the live one"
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

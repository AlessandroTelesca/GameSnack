#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# A chain of symlinks, one of them relative, as an install might create.
ln -s "$root/bin/gamesnack" "$tmp/direct"
ln -s direct "$tmp/gamesnack"
fails=0

# check STATUS STDOUT-PATTERN STDERR-PATTERN CLI [ARGS...]; "" means no output.
check() {
    local want=$1 out=$2 err=$3 status=0 got_out got_err
    shift 3
    "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    got_out=$(<"$tmp/out")
    got_err=$(<"$tmp/err")
    # shellcheck disable=SC2053  # the right-hand sides are patterns
    if [[ $status != "$want" || $got_out != $out || $got_err != $err ]]; then
        printf '%s: status %s\nstdout: %s\nstderr: %s\n' "$*" "$status" "$got_out" "$got_err"
        fails=1
    fi
}

for cli in "$root/bin/gamesnack" "$tmp/gamesnack"; do
    for args in "" help -h --help; do
        check 0 "usage: gamesnack*files: $root" "" "$cli" $args
    done
    check 0 "gamesnack [0-9]*" "" "$cli" version
    check 2 "" "*refresh: not implemented yet" "$cli" refresh
    for cmd in run nav status; do
        check 1 "" "*$cmd: no Wayland session*" env -u WAYLAND_DISPLAY "$cli" "$cmd"
    done
    check 64 "" "*expected on, off or toggle*" "$cli" nav sideways
    check 64 "" "*unknown command: bogus*usage:*" "$cli" bogus
    check 64 "" "*unknown command: *usage:*" "$cli" ""
done

exit "$fails"

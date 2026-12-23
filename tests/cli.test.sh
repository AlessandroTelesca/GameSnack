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
    for cmd in run nav status; do
        check 1 "" "*$cmd: no Wayland session*" env -u WAYLAND_DISPLAY "$cli" "$cmd"
    done
    check 64 "" "*expected on, off or toggle*" "$cli" nav sideways
    check 64 "" "*unknown command: bogus*usage:*" "$cli" bogus
    check 64 "" "*unknown command: *usage:*" "$cli" ""
    check 64 "" "*refresh: takes no arguments" "$cli" refresh now
done

# refresh, without any session, with an adapter made here: never the real
# library, cache or Steam.
if command -v jq >/dev/null && command -v flock >/dev/null && command -v timeout >/dev/null; then
    mkdir -p "$tmp/home" "$tmp/adapters"
    export HOME=$tmp/home XDG_CACHE_HOME=$tmp/cache
    export GAMESNACK_ADAPTERS_DIR=$tmp/adapters GAMESNACK_STEAM_ROOT=$tmp/no-steam
    cat >"$tmp/adapters/sample.sh" <<EOF
[[ ! -e "$tmp/broken" ]] || exit 3
echo '[{"id":"sample:1","source":"sample","title":"One","lastPlayed":0,"playtimeMin":0,"cover":"","hero":"","logo":"","launch":["true"]}]'
EOF
    offline=(env -u WAYLAND_DISPLAY -u XDG_RUNTIME_DIR "$tmp/gamesnack" refresh)
    check 0 "gamesnack scan: 1 games, changed" "" "${offline[@]}"
    check 0 "gamesnack scan: 1 games, unchanged" "" "${offline[@]}"
    : >"$tmp/broken"
    check 0 "gamesnack scan: 1 games, unchanged" "*sample adapter failed*keeping its previous entries" "${offline[@]}"
    rm "$XDG_CACHE_HOME/gamesnack/library.json"
    check 1 "" "*every adapter failed*" "${offline[@]}"
    rm "$tmp/broken"
    exec {held}<"$XDG_CACHE_HOME/gamesnack"
    flock "$held"
    check 75 "" "*another scan is still running" env GAMESNACK_LOCK_WAIT=0 "${offline[@]}"
    exec {held}<&-
fi

exit "$fails"

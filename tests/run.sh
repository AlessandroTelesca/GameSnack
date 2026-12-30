#!/usr/bin/env bash
# Runs every tests/**/*.test.sh. Optional argument: only paths containing it.
# A test that exits with 77 was skipped. TEST_JOBS (default 4) tests run at a
# time; each one's result is printed as a block when it ends.
set -euo pipefail

cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.."
filter=${1-}
jobs_max=${TEST_JOBS:-4}
[[ $jobs_max =~ ^[1-9][0-9]*$ ]] || {
    echo "TEST_JOBS must be a positive number, not '$jobs_max'" >&2
    exit 64
}

files=()
while IFS= read -r -d '' file; do
    [[ $file == *"$filter"* ]] || continue
    files+=("$file")
done < <(find tests -type f -name '*.test.sh' -print0 | sort -z)

total=${#files[@]}
if ((total == 0)); then
    echo "no tests found" >&2
    exit 1
fi

# Tests that start a nested niri clash if they share XDG_RUNTIME_DIR: one removes
# the display socket of another, and two Quickshells started at once from the
# same directory report an error. So each test gets a runtime directory of its
# own.
#
# The nested niris are windows of compositors without a screen (nested.sh), so no
# test is told of the session this runs in, nor of what says which compositor it
# has. With GAMESNACK_TEST_VISIBLE=1 they are windows of that session, which the
# tests reach by its full path.
live=""
hidden=(-u DISPLAY -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u NIRI_SOCKET
    -u XDG_CURRENT_DESKTOP -u MANGO_INSTANCE_SIGNATURE -u HYPRLAND_INSTANCE_SIGNATURE
    -u GAMESNACK_COMPOSITOR)
if [[ ${GAMESNACK_TEST_VISIBLE-} == 1 ]]; then
    hidden=()
    if [[ -n ${XDG_RUNTIME_DIR-} && -n ${WAYLAND_DISPLAY-} ]]; then
        live=$WAYLAND_DISPLAY
        [[ $live == /* ]] || live=$XDG_RUNTIME_DIR/$live
        [[ -S $live ]] || live=""
    fi
fi

failed=0
skipped=0
declare -A running=() # PID -> index in files
runtimes=() # by index in files
logs=$(mktemp -d)

# Each test is a process group of its own (set -m), so that all it has started
# can be stopped with it. The terminal's Ctrl+C then only reaches this script.
set -m

stop() {
    local pid tries
    trap '' INT TERM HUP
    for pid in "${!running[@]}"; do
        kill -TERM -- "-$pid" 2>/dev/null || true
    done
    # Time for the tests to clean up, such as to close their nested niri.
    for pid in "${!running[@]}"; do
        for ((tries = 0; tries < 200; tries++)); do
            kill -0 -- "-$pid" 2>/dev/null || break
            sleep 0.05
        done
        kill -KILL -- "-$pid" 2>/dev/null || true
    done
    exit "$1"
}
cleanup() {
    local dir
    for dir in "${runtimes[@]}"; do
        rm -rf --one-file-system -- "${dir:?}"
    done
    rm -rf -- "${logs:?}"
}
trap cleanup EXIT
trap 'stop 130' INT
trap 'stop 143' TERM
trap 'stop 129' HUP

# start INDEX
start() {
    local index=$1 dir entry environment=()
    if [[ -n ${XDG_RUNTIME_DIR-} && -d $XDG_RUNTIME_DIR ]]; then
        dir=$(mktemp -d "$XDG_RUNTIME_DIR/gs-test.XXXXXX")
        runtimes[index]=$dir
        # What ccorral needs to start a process.
        for entry in bus systemd ccorral.sock; do
            [[ ! -e $XDG_RUNTIME_DIR/$entry ]] || ln -s "$XDG_RUNTIME_DIR/$entry" "$dir/$entry"
        done
        environment=("XDG_RUNTIME_DIR=$dir")
    fi
    [[ -z $live ]] || environment+=("WAYLAND_DISPLAY=$live")
    env "${hidden[@]}" "${environment[@]}" bash "${files[index]}" >"$logs/$index" 2>&1 </dev/null &
    running[$!]=$index
}

# Waits for one test and prints its result.
report() {
    local pid status=0 index file
    wait -n -p pid "${!running[@]}" || status=$?
    index=${running[$pid]}
    unset "running[$pid]"
    file=${files[index]}
    case $status in
        0)
            printf 'PASS %s\n' "$file"
            return
            ;;
        77)
            skipped=$((skipped + 1))
            printf 'SKIP %s\n' "$file"
            ;;
        *)
            failed=$((failed + 1))
            printf 'FAIL %s\n' "$file"
            ;;
    esac
    sed 's/^/     /' "$logs/$index"
}

for index in "${!files[@]}"; do
    ((${#running[@]} < jobs_max)) || report
    start "$index"
done
while ((${#running[@]})); do
    report
done

printf '%d test file(s), %d failed, %d skipped\n' "$total" "$failed" "$skipped"
((failed == 0))

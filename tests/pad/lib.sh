# Shared by the tests of gamesnack-pad. Sourced. Compiles with the sanitizers
# into a temporary directory.
# shellcheck shell=bash

root=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
tmp=$(mktemp -d)
pids=() # what the test has started and may still run
fails=0
export CCACHE_DISABLE=1
# A status of its own, so that a finding cannot pass for an expected failure.
export ASAN_OPTIONS=exitcode=99
export UBSAN_OPTIONS=halt_on_error=1:exitcode=99:print_stacktrace=1
# SDL then leaves out every real device, so that none that is plugged in shows.
export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0xfffe/0xfffe

cleanup() {
    local pid
    for pid in "${pids[@]}"; do
        kill -KILL "$pid" 2>/dev/null || true
    done
    rm -rf -- "${tmp:?}"
}
trap cleanup EXIT

fail() {
    printf 'FAILED: %s\n' "$1"
    fails=1
}

# eq DESCRIPTION EXPECTED ACTUAL
eq() {
    [[ $2 == "$3" ]] || fail "$1: expected '$2', got '$3'"
}

finish() {
    exit "$fails"
}

skip() {
    echo "skipped: $1"
    exit 77
}

need_sdl() {
    command -v pkg-config >/dev/null && pkg-config --exists sdl3 ||
        skip "SDL3 development files not found"
}

# compile OUTPUT SOURCE... [-- FLAGS...]: with the first of gcc and clang that
# can link the sanitizers, and without them if neither can.
compile() {
    local output=$1 cc="" candidate sanitizers=(-fsanitize=address,undefined -fno-sanitize-recover=all)
    local sources=()
    shift
    while (($#)) && [[ $1 != -- ]]; do
        sources+=("$1")
        shift
    done
    (($# == 0)) || shift
    for candidate in gcc clang; do
        printf 'int main(void) { return 0; }\n' |
            "$candidate" "${sanitizers[@]}" -x c - -o "$tmp/probe" 2>/dev/null &&
            cc=$candidate && break
    done
    if [[ -z $cc ]]; then
        sanitizers=()
        cc=$(command -v cc || command -v gcc || command -v clang) || skip "no C compiler"
    fi
    "$cc" -std=c11 -Wall -Wextra -Wshadow -Wformat=2 -Wstrict-prototypes -Werror -g -O1 \
        "${sanitizers[@]}" "${sources[@]}" -o "$output" "$@" || {
        echo "FAILED: cannot compile ${sources[*]}"
        exit 1
    }
}

build_harness() {
    local flags
    need_sdl
    read -ra flags <<<"$(pkg-config --cflags --libs sdl3)"
    compile "$tmp/harness" "$root/tests/pad/harness.c" "$root/native/padlogic.c" -- "${flags[@]}"
}

# wait_line FILE PATTERN: up to 10 s for a line.
wait_line() {
    local tries
    for ((tries = 0; tries < 500; tries++)); do
        grep -qx -- "$2" "$1" 2>/dev/null && return
        sleep 0.02
    done
    return 1
}

# ended PID: up to 5 s for a process to end.
ended() {
    local tries state
    for ((tries = 0; tries < 250; tries++)); do
        state=""
        { read -r _ _ state _ <"/proc/$1/stat"; } 2>/dev/null || return 0
        [[ $state == Z ]] && return 0
        sleep 0.02
    done
    return 1
}

# The exit status of a child, which is killed if it does not end.
status_of() {
    ended "$1" || {
        kill -KILL "$1" 2>/dev/null || true
        fail "process $1 did not end"
    }
    status=0
    wait "$1" || status=$?
}

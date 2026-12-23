# Shared by the tests of the non-Steam shortcuts. Sourced. Uses the helpers of
# the backend tests, builds native/shortcuts2json.c with the sanitizers into the
# temporary directory and writes binary shortcuts.vdf files.
# shellcheck shell=bash
# shellcheck source=../backend/lib.sh
source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"

converter=$tmp/shortcuts2json
export CCACHE_DISABLE=1
# A status of its own, so that a finding cannot pass for a rejected file.
export ASAN_OPTIONS=exitcode=99
export UBSAN_OPTIONS=halt_on_error=1:exitcode=99:print_stacktrace=1
unset GAMESNACK_SHORTCUTS2JSON

# compile SOURCE OUTPUT: with the first of gcc and clang that can link the
# sanitizers, whose runtime libraries are packages of their own.
compile() {
    local cc
    for cc in gcc clang; do
        printf 'int main(void) { return 0; }\n' |
            "$cc" -fsanitize=address,undefined -x c - -o "$tmp/probe" 2>/dev/null && break
        cc=""
    done
    [[ -n $cc ]] || {
        echo "skipped: no gcc or clang with the address and undefined sanitizers"
        exit 77
    }
    "$cc" -std=c11 -Wall -Wextra -Wshadow -Wformat=2 -Werror -g -O1 \
        -fsanitize=address,undefined -fno-sanitize-recover=all "$1" -o "$2" || {
        echo "FAILED: cannot compile $1"
        exit 1
    }
}

# The binary format. Each of these writes to stdout.

# le32 NUMBER
le32() {
    local n=$(($1 & 0xFFFFFFFF)) bytes
    printf -v bytes '\\x%02x\\x%02x\\x%02x\\x%02x' \
        $((n & 255)) $((n >> 8 & 255)) $((n >> 16 & 255)) $((n >> 24 & 255))
    # shellcheck disable=SC2059  # the escapes are the point
    printf "$bytes"
}
vmap() { printf '\0%s\0' "$1"; }
vstr() { printf '\1%s\0%s\0' "$1" "$2"; }
vint() {
    printf '\2%s\0' "$1"
    le32 "$2"
}
vend() { printf '\10'; }

# shortcut APPID NAME EXE [LASTPLAYTIME] [ISHIDDEN] [OPTIONS]: one entry with the
# keys of a
# current Steam. An empty APPID leaves the key out.
shortcut() {
    vmap 0
    [[ -z $1 ]] || vint appid "$1"
    vstr AppName "$2"
    vstr Exe "$3"
    vstr StartDir '"./"'
    vstr icon ""
    vstr LaunchOptions "${6--x}"
    vint IsHidden "${5:-0}"
    vint LastPlayTime "${4:-0}"
    vmap tags
    vstr 0 "a tag"
    vend
    vend
}

# document COMMAND [ARGS...]: a whole file whose entries the command writes.
document() {
    vmap shortcuts
    "$@"
    vend
    vend
}

# Shared by the tests of manual games. Sourced. Uses the helpers of the backend
# tests, so everything lives in a temporary home.
# shellcheck shell=bash
# shellcheck source=../backend/lib.sh
source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"

for tool in sha256sum od awk cmp; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

manual_sh=$root/backend/manual.sh
export LC_ALL=C.UTF-8
export XDG_DATA_HOME=$tmp/data
store=$XDG_DATA_HOME/gamesnack/games.json
artdir=$XDG_DATA_HOME/gamesnack/artwork/manual

# manual ARGS...: runs manual.sh; sets status, out and err.
manual() {
    run bash "$manual_sh" "$@"
}

# added ARGS...: adds a game, which has to work, and sets id.
added() {
    manual --json add "$@"
    eq "add $* ($err)" 0 "$status"
    id=$(jq -r .game.id <<<"$out")
}

# stored ID JQ: from the game of that id in games.json.
stored() {
    jq -r --arg id "$1" ".games[] | select(.id == \$id) | $2" "$store"
}

# The content of games.json, or nothing.
content() {
    [[ ! -f $store ]] || cat -- "$store"
}

# The number of image copies.
copies() {
    local files=()
    [[ ! -d $artdir ]] || mapfile -t files < <(find "$artdir" -type f)
    echo "${#files[@]}"
}

# No temporary file may be left.
no_leftovers() {
    local left
    left=$(
        find "$TMPDIR" -mindepth 1
        [[ ! -d $XDG_DATA_HOME/gamesnack ]] || find "$XDG_DATA_HOME/gamesnack" -name '.*' -type f
    )
    [[ -z $left ]] || fail "left behind${1:+ ($1)}: $left"
}

be32() {
    local bytes
    printf -v bytes '\\x%02x\\x%02x\\x%02x\\x%02x' \
        $(($1 >> 24 & 255)) $(($1 >> 16 & 255)) $(($1 >> 8 & 255)) $(($1 & 255))
    # shellcheck disable=SC2059  # the escapes are the point
    printf "$bytes"
}
# le BYTES NUMBER
le() {
    local i byte
    for ((i = 0; i < $1; i++)); do
        printf -v byte '\\x%02x' $(($2 >> 8 * i & 255))
        # shellcheck disable=SC2059
        printf "$byte"
    done
}

# Headers of images of a given size, which is all that is looked at.
# png FILE [WIDTH] [HEIGHT] [TAIL]
png() {
    mkdir -p "${1%/*}"
    {
        printf '\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR'
        be32 "${2-600}"
        be32 "${3-900}"
        printf '\10\6\0\0\0%s' "${4-}"
    } >"$1"
}
# jpg FILE [WIDTH] [HEIGHT]: with a segment before the frame.
jpg() {
    local w=${2-600} h=${3-900}
    mkdir -p "${1%/*}"
    {
        printf '\xff\xd8\xff\xe0\0\x10JFIF\0\1\1\0\0\1\0\1\0\0\xff\xc2\0\x11\x08'
        be32 "$h" | tail -c 2
        be32 "$w" | tail -c 2
        printf '\3\1\x22\0\2\x11\1\3\x11\1\xff\xd9'
    } >"$1"
}
# webp FILE VP8X|VP8|VP8L [WIDTH] [HEIGHT]
webp() {
    local w=${3-600} h=${4-900}
    mkdir -p "${1%/*}"
    {
        printf 'RIFF\x40\0\0\0WEBP'
        case $2 in
            VP8X)
                printf 'VP8X\x0a\0\0\0\0\0\0\0'
                le 3 $((w - 1))
                le 3 $((h - 1))
                ;;
            VP8)
                printf 'VP8 \x20\0\0\0\0\0\0\x9d\x01\x2a'
                le 2 "$w"
                le 2 "$h"
                ;;
            VP8L)
                printf 'VP8L\x20\0\0\0\x2f'
                le 4 $(((w - 1) | (h - 1) << 14))
                printf '\0\0\0\0\0'
                ;;
        esac
    } >"$1"
}

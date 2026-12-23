# Shared by the tests of the Lutris and Heroic adapters. Sourced. Builds sample
# data in a temporary home, so that the real one is never read.
# shellcheck shell=bash

source "${BASH_SOURCE[0]%/*}/../backend/lib.sh"
unset XDG_CONFIG_HOME GAMESNACK_LUTRIS_DATA GAMESNACK_HEROIC_CONFIG

for tool in sqlite3 sha256sum; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

# adapter NAME: runs one adapter and sets status, out, err and json.
adapter() {
    run bash "$root/backend/adapters/$1.sh"
    json=$out
}

# Runs an adapter that has to succeed.
read_games() {
    adapter "$1"
    eq "$1 status ($err)" 0 "$status"
}

# get ID KEY
get() {
    jq -r --arg id "$1" --arg key "$2" '.[] | select(.id == $id) | .[$key]' <<<"$json"
}

# The ids of the games in json, without the adapter's name.
names() {
    jq -r '[.[].id | sub("^[^:]*:"; "")] | sort | join(" ")' <<<"$json"
}

# Contents, sizes and times of everything below a directory.
snapshot() {
    (cd -- "$1" && find . -printf '%p %y %s %T@\n' | sort &&
        find . -type f -exec sha256sum -- {} + | sort -k2)
}

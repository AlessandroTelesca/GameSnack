# Shared by the tests of the backend. Sourced. Builds sample Steam
# installations in a temporary home, so that the real one is never read.
# shellcheck shell=bash

root=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
scan=$root/backend/scan.sh

for tool in jq flock timeout; do
    command -v "$tool" >/dev/null || {
        echo "skipped: $tool not found"
        exit 77
    }
done

tmp=$(mktemp -d)
trap 'chmod -R u+rwx "${tmp:?}" && rm -rf -- "${tmp:?}"' EXIT
# The space is deliberate.
export HOME="$tmp/a user"
export XDG_CACHE_HOME=$tmp/cache
export TMPDIR=$tmp/tmp
# The places of system-wide desktop entries, which manual.sh searches.
export XDG_DATA_DIRS=$tmp/share
export GAMESNACK_FLATPAK_DIR=$tmp/flatpak
# Whatever else could lead to real data, or reach the running session.
unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_STATE_HOME DBUS_SESSION_BUS_ADDRESS \
    GAMESNACK_STEAM_ROOT GAMESNACK_SHORTCUTS2JSON GAMESNACK_LUTRIS_DATA \
    GAMESNACK_HEROIC_CONFIG GAMESNACK_ADAPTERS_DIR GAMESNACK_ADAPTER_TIMEOUT \
    GAMESNACK_LOCK_WAIT
mkdir -p "$HOME" "$TMPDIR"
steam=$HOME/.local/share/Steam
library=$XDG_CACHE_HOME/gamesnack/library.json
fails=0

fail() {
    printf 'FAILED: %s\n' "$1"
    fails=1
}

# eq DESCRIPTION EXPECTED ACTUAL
eq() {
    [[ $2 == "$3" ]] || fail "$1: expected '$2', got '$3'"
}

# has DESCRIPTION TEXT PART
has() {
    [[ $2 == *"$3"* ]] || fail "$1: '$3' is not in '$2'"
}

finish() {
    exit "$fails"
}

# run COMMAND [ARGS...]: sets status, out and err.
run() {
    status=0
    "$@" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
}

# Runs a scan that only prints, and sets json to the library.
scan_json() {
    run "$scan" --stdout
    eq "scan status ($err)" 0 "$status"
    json=$out
}

# The appids of the library in json.
ids() {
    jq -r '[.[].id | ltrimstr("steam:")] | join(" ")' <<<"$json"
}

# field APPID KEY
field() {
    jq -r --arg id "steam:$1" --arg key "$2" '.[] | select(.id == $id) | .[$key]' <<<"$json"
}

# manifest LIBRARY APPID NAME [STATEFLAGS] [LASTPLAYED]
manifest() {
    local dir=$1/steamapps name=$3
    mkdir -p "$dir"
    name=${name//\\/\\\\}
    name=${name//\"/\\\"}
    printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"name"\t\t"%s"\n\t"StateFlags"\t\t"%s"\n\t"LastPlayed"\t\t"%s"\n\t"UserConfig"\n\t{\n\t\t"language"\t\t"english"\n\t}\n}\n' \
        "$2" "$name" "${4-4}" "${5-0}" >"$dir/appmanifest_$2.acf"
}

# libraryfolders PATH...: the library list of the installation in $steam.
libraryfolders() {
    local i=0 path
    mkdir -p "$steam/steamapps"
    {
        printf '"libraryfolders"\n{\n'
        for path; do
            printf '\t"%d"\n\t{\n\t\t"path"\t\t"%s"\n\t\t"apps"\n\t\t{\n\t\t\t"1"\t\t"2"\n\t\t}\n\t}\n' "$i" "$path"
            i=$((i + 1))
        done
        printf '}\n'
    } >"$steam/steamapps/libraryfolders.vdf"
}

# loginusers ACCOUNT:MOSTRECENT:TIMESTAMP...  (MOSTRECENT may be empty)
loginusers() {
    local spec account recent time
    mkdir -p "$steam/config"
    {
        printf '"users"\n{\n'
        for spec; do
            IFS=: read -r account recent time <<<"$spec"
            printf '\t"%d"\n\t{\n\t\t"AccountName"\t\t"sample"\n' $((76561197960265728 + account))
            [[ -z $recent ]] || printf '\t\t"MostRecent"\t\t"%s"\n' "$recent"
            printf '\t\t"Timestamp"\t\t"%s"\n\t}\n' "$time"
        done
        printf '}\n'
    } >"$steam/config/loginusers.vdf"
}

# localconfig ACCOUNT APPID:PLAYTIME[:LASTPLAYED]...
localconfig() {
    local dir=$steam/userdata/$1/config spec appid minutes played
    shift
    mkdir -p "$dir"
    {
        printf '"UserLocalConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"apps"\n\t\t\t\t{\n'
        for spec; do
            IFS=: read -r appid minutes played <<<"$spec"
            printf '\t\t\t\t\t"%s"\n\t\t\t\t\t{\n' "$appid"
            [[ -z $played ]] || printf '\t\t\t\t\t\t"LastPlayed"\t\t"%s"\n' "$played"
            printf '\t\t\t\t\t\t"LaunchOptions"\t\t"bash -c \\"x\\" -- %%command%%"\n'
            printf '\t\t\t\t\t\t"Playtime"\t\t"%s"\n\t\t\t\t\t}\n' "$minutes"
        done
        printf '\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n'
    } >"$dir/localconfig.vdf"
}

# file PATH [CONTENT]: a file with some content, and its directories.
file() {
    mkdir -p "${1%/*}"
    printf '%s' "${2-image}" >"$1"
}

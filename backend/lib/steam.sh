# The Steam installation and account that are read. Sourced by the steam and
# shortcuts adapters, so that both read the same ones.
# shellcheck shell=bash

# Only one installation is read, the first one found. ~/.steam/steam is Steam's
# own link to the one in use. The Flatpak one comes last, as the "steam" command
# of the launch line starts the native one.
#
# GAMESNACK_STEAM_ROOT: the Steam directory to read, instead of looking for it.
steam_root() {
    local data candidates candidate flatpak=$HOME/.var/app/com.valvesoftware.Steam
    data=${XDG_DATA_HOME-}
    [[ $data == /* ]] || data=$HOME/.local/share
    if [[ -n ${GAMESNACK_STEAM_ROOT-} ]]; then
        candidates=("$GAMESNACK_STEAM_ROOT")
    else
        candidates=("$HOME/.steam/steam" "$data/Steam" "$HOME/.local/share/Steam"
            "$flatpak/.local/share/Steam" "$flatpak/data/Steam")
    fi
    for candidate in "${candidates[@]}"; do
        if [[ -d $candidate/steamapps ]]; then
            (cd -P -- "$candidate" && pwd -P)
            return
        fi
    done
    return 1
}

# The accounts of a parsed loginusers.vdf, the last used one first, as jq code.
# shellcheck disable=SC2016,SC2034  # jq variables, used by the adapters
steam_users_jq='
def users_by_last_use:
  def number: tostring | if test("\\A[0-9]{1,12}\\z") then tonumber else 0 end;
  [.data.users | objects | to_entries[]
   | select((.key | test("\\A[0-9]{17}\\z")) and (.value | type) == "object")]
  | sort_by([.value.mostrecent == "1", (.value.timestamp // "0" | number)])
  | reverse[] | .key;
'

# steam_account ROOT [STEAMID64...]: prints the userdata directory of the first
# of the given accounts that has one. Without any: of the account whose settings
# changed last, or nothing. Needs nullglob.
steam_account() {
    local root=$1 user dir file account=""
    shift
    for user; do
        # The directory is named after the low 32 bits of the SteamID64.
        dir=$root/userdata/$((10#$user & 0xFFFFFFFF))
        if [[ -r $dir/config/localconfig.vdf ]]; then
            printf '%s' "$dir"
            return
        fi
    done
    for file in "$root"/userdata/[1-9]*/config/localconfig.vdf; do
        if [[ -z $account || $file -nt $account/config/localconfig.vdf ]]; then
            account=${file%/config/localconfig.vdf}
        fi
    done
    printf '%s' "$account"
}

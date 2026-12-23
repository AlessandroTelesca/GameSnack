#!/usr/bin/env bash
# The Steam adapter: finding the installation and its libraries, what counts as
# an installed game, and the accounts.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

# No Steam at all.
scan_json
eq "no Steam" "[]" "$json"
run "$scan"
eq "no Steam: status" 0 "$status"
eq "no Steam: summary" "gamesnack scan: 0 games, changed" "$out"
eq "no Steam: file" "[]" "$(<"$library")"

# Without libraryfolders.vdf: the installation's own library.
manifest "$steam" 10 "Copper Kettle" 4 1700000000
scan_json
eq "single library" 10 "$(ids)"
eq "the entry" '{"id":"steam:10","source":"steam","title":"Copper Kettle","lastPlayed":1700000000,"playtimeMin":0,"cover":"","hero":"","logo":"","launch":["steam","steam://rungameid/10"]}' \
    "$(jq -c '.[0]' <<<"$json")"

# Several libraries, one on a drive that is not there, one listed twice through a
# symlink, and the same game in two of them.
second="$tmp/drive two"
gone="$tmp/drive gone"
ln -s "$second" "$tmp/drive link"
mkdir -p "$tmp/empty mount point"
libraryfolders "$steam" "$second" "$gone" "$tmp/drive link" "$tmp/empty mount point"
manifest "$second" 20 "Lantern Road" 6 1600000000
manifest "$second" 10 "Copper Kettle" 4 1800000000
scan_json
eq "libraries" "10 20" "$(ids)"
eq "the newer copy of a game" 1800000000 "$(field 10 lastPlayed)"
has "missing library" "$err" "library not available, skipped: $gone"
has "empty mount point" "$err" "library not available, skipped: $tmp/empty mount point"

# Older libraryfolders.vdf: the path is the value.
printf '"LibraryFolders"\n{\n\t"TimeNextStatsReport"\t\t"1"\n\t"1"\t\t"%s"\n}\n' \
    "$second" >"$steam/steamapps/libraryfolders.vdf"
scan_json
eq "old format" "10 20" "$(ids)"

if ((EUID != 0)); then
    chmod 000 "$second/steamapps"
    scan_json
    eq "unreadable library" 10 "$(ids)"
    has "unreadable library" "$err" "skipped: $second"
    chmod 755 "$second/steamapps"
fi

# StateFlags is a bit set; 4 is "installed".
libraryfolders "$steam"
manifest "$steam" 11 "Plain" 4
manifest "$steam" 12 "Update Pending" 6
manifest "$steam" 13 "Update Required" 2
manifest "$steam" 14 "Downloading" 1026
manifest "$steam" 15 "Installed And Paused" 1028
scan_json
eq "StateFlags" "10 11 12 15" "$(ids)"

# Tools, by appid or by name; games that only resemble them stay.
rm -f -- "${steam:?}"/steamapps/appmanifest_*.acf
manifest "$steam" 228980 "Renamed Redistributables"
manifest "$steam" 1070560 "Renamed Runtime"
manifest "$steam" 1493710 "Renamed Compatibility Tool"
manifest "$steam" 901 "Proton 11.0"
manifest "$steam" 902 "Proton 3.7 Beta"
manifest "$steam" 903 "Proton - Experimental"
manifest "$steam" 904 "Proton Hotfix"
manifest "$steam" 905 "Proton EasyAntiCheat Runtime"
manifest "$steam" 906 "Proton BattlEye Runtime"
manifest "$steam" 907 "Steam Linux Runtime 9.0 (future)"
manifest "$steam" 908 "Steam Linux Runtime"
manifest "$steam" 909 "Steamworks Common Redistributables"
manifest "$steam" 30 "Proton Pulse"
manifest "$steam" 31 "Proton Experimental Lab"
manifest "$steam" 32 "Proton 2: Return"
manifest "$steam" 33 "The Steam Linux Runtime Mystery"
manifest "$steam" 34 "Steam Linux Runtimes"
manifest "$steam" 35 "Protonwar"
manifest "$steam" 993090 "Lossless Scaling"
scan_json
eq "tool filter" "30 31 32 33 34 35 993090" "$(ids)"

# Two accounts: playtime from the one used last.
rm -f -- "${steam:?}"/steamapps/appmanifest_*.acf
manifest "$steam" 40 "Tin Whistle" 4 1500000000
manifest "$steam" 41 "Glass Harbor" 4 0
manifest "$steam" 42 "Never Opened"
localconfig 1001 40:111:1400000000 41:222:1450000000
localconfig 1002 40:333 41:444
loginusers 1001:0:2000 1002:1:1000
scan_json
eq "MostRecent wins" 333 "$(field 40 playtimeMin)"
loginusers 1001::2000 1002::1000
scan_json
eq "else the timestamp" 111 "$(field 40 playtimeMin)"
eq "LastPlayed of the manifest" 1500000000 "$(field 40 lastPlayed)"
eq "LastPlayed of the account, when the manifest has 0" 1450000000 "$(field 41 lastPlayed)"
eq "never played" "0 0" "$(field 42 lastPlayed) $(field 42 playtimeMin)"
loginusers 1003::3000 1002::1000
scan_json
eq "account without settings is passed over" 333 "$(field 40 playtimeMin)"
rm -- "$steam/config/loginusers.vdf"
touch -d '2001-01-01' "$steam/userdata/1002/config/localconfig.vdf"
scan_json
eq "no loginusers: newest settings" 111 "$(field 40 playtimeMin)"
printf '"UserLocalConfigStore"\n{\n\t"Soft' >"$steam/userdata/1001/config/localconfig.vdf"
scan_json
eq "broken localconfig: games stay" "40 41 42" "$(ids)"
eq "broken localconfig: no playtime" 0 "$(field 40 playtimeMin)"
has "broken localconfig: warning" "$err" "localconfig.vdf: truncated"

# A library list that cannot be read makes the adapter fail, instead of
# dropping the other libraries.
printf '"libraryfolders"\n{\n\t"0"\n' >"$steam/steamapps/libraryfolders.vdf"
run bash "$root/backend/adapters/steam.sh"
eq "broken libraryfolders: status" 1 "$status"
eq "broken libraryfolders: no output" "" "$out"
has "broken libraryfolders: warning" "$err" "libraryfolders.vdf: truncated"

# Where Steam is looked for.
mv "$steam" "$tmp/moved steam"
mkdir -p "$HOME/.steam"
ln -s "$tmp/moved steam" "$HOME/.steam/steam"
rm -- "$tmp/moved steam/steamapps/libraryfolders.vdf"
scan_json
eq "through ~/.steam/steam" "40 41 42" "$(ids)"
rm -- "$HOME/.steam/steam"
flatpak=$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam
manifest "$flatpak" 50 "Sandboxed"
scan_json
eq "Flatpak" 50 "$(ids)"
manifest "$steam" 51 "Native"
scan_json
eq "native before Flatpak" 51 "$(ids)"
GAMESNACK_STEAM_ROOT="$tmp/moved steam" scan_json
eq "GAMESNACK_STEAM_ROOT" "40 41 42" "$(ids)"
GAMESNACK_STEAM_ROOT="$tmp/nowhere" scan_json
eq "GAMESNACK_STEAM_ROOT without Steam" "[]" "$json"

finish

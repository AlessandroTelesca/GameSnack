#!/usr/bin/env bash
# scan.sh with launchers switched off in settings.json: not run and not listed;
# and a settings.json which cannot be used never empties the library.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

export XDG_CONFIG_HOME=$tmp/config
export XDG_DATA_HOME=$tmp/data
settings=$XDG_CONFIG_HOME/gamesnack/settings.json
export GAMESNACK_ADAPTERS_DIR=$tmp/adapters
mkdir -p "$GAMESNACK_ADAPTERS_DIR" "${settings%/*}"
key=SeCrEtKeY0123456789

# entry ID TITLE [MEMBERS]
entry() {
    jq -nc --arg id "$1" --arg title "$2" --argjson more "{${3-}}" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: 0, playtimeMin: 0,
          cover: "", hero: "", logo: "", launch: ["true"]} + $more'
}

# adapter NAME ENTRY...: notes that it ran; fails while $tmp/NAME.fail exists.
adapter() {
    local name=$1
    shift
    printf '%s\n' "$@" | jq -s . >"$tmp/$name.games"
    cat >"$GAMESNACK_ADAPTERS_DIR/$name.sh" <<EOS
echo "$name" >>"$tmp/runs"
[[ ! -e "$tmp/$name.fail" ]] || exit 1
cat "$tmp/$name.games"
EOS
}
adapter steam "$(entry steam:1 One)" "$(entry steam:2 Two)"
adapter heroic "$(entry heroic:a Alpha)"
# The second entry only starts a game of Steam, and is joined with it.
adapter lutris "$(entry lutris:l Lima)" "$(entry lutris:copy "Two again" '"starts": "steam:2"')"
adapter manual "$(entry manual:m Mike)"

sources() {
    printf '{"steamGridDbKey": "%s", "sources": %s}\n' "$key" "$1" >"$settings"
}

# scanned: a scan, which works; sets "listed" and "ran".
scanned() {
    : >"$tmp/runs"
    run bash "$scan"
    eq "scan status ($err)" 0 "$status"
    listed=$(jq -r '[.[].id] | join(" ")' "$library")
    ran=$(sort "$tmp/runs" | paste -sd' ')
    [[ $out$err != *"$key"* ]] || fail "the key in the output of a scan"
}

all="heroic:a lutris:l manual:m steam:1 steam:2"

scanned
eq "without settings" "$all" "$listed"
eq "no settings, no warning" "" "$err"

# Off: not run, and what it had is gone.
sources '{"heroic": false}'
scanned
eq "heroic off: listed" "lutris:l manual:m steam:1 steam:2" "$listed"
eq "heroic off: run" "lutris manual steam" "$ran"
eq "heroic off: no warning" "" "$err"

# A game of another launcher, joined so far, stands for itself again.
sources '{"steam": false, "heroic": true}'
scanned
eq "steam off" "heroic:a lutris:copy lutris:l manual:m" "$listed"
sources '{}'
scanned
eq "on again" "$all" "$listed"
eq "all of them run" "heroic lutris manual steam" "$ran"

sources '{"manual": false, "gog": false}'
scanned
eq "manual off, an unknown one too" "heroic:a lutris:l steam:1 steam:2" "$listed"

# A failing adapter keeps its entries; one switched off does not, failing or not.
sources '{}'
scanned
touch "$tmp/heroic.fail" "$tmp/steam.fail"
sources '{"steam": false}'
scanned
eq "one failing, one off" "heroic:a lutris:copy lutris:l manual:m" "$listed"
has "the failing one is named" "$err" "heroic adapter failed"
rm "$tmp/heroic.fail" "$tmp/steam.fail"

# All off: an empty library, which is no error.
sources '{"steam": false, "heroic": false, "lutris": false, "manual": false}'
scanned
eq "all off: listed" "" "$listed"
eq "all off: nothing runs" "" "$ran"
eq "all off: no warning" "" "$err"
rm -rf -- "${XDG_CACHE_HOME:?}"
scanned
eq "all off without a library" "[] 0 games, changed" "$(<"$library") ${out#gamesnack scan: }"
run bash "$scan" --stdout
eq "all off: --stdout" "0 []" "$status $out"

# Every adapter which is on failing without a library is still an error.
rm -rf -- "${XDG_CACHE_HOME:?}"
touch "$tmp/heroic.fail"
sources '{"steam": false, "lutris": false, "manual": false}'
run bash "$scan"
eq "the only one on fails" 1 "$status"
has "why" "$err" "every adapter failed and there is no previous library"
[[ ! -e $library ]] || fail "a library was written"
rm "$tmp/heroic.fail"

# What cannot be used means everything is on, with a warning.
sources '{}'
scanned
for content in '{"sources": {"steam": false},' '["sources"]' '' '{} {}' "{\"steamGridDbKey\": \"$key\""; do
    printf '%s\n' "$content" >"$settings"
    scanned
    eq "settings '$content': listed" "$all" "$listed"
    eq "settings '$content': warning" "gamesnack scan: settings.json cannot be read, every launcher is scanned" "$err"
done
for value in '"steam"' '["steam"]' '{"steam": "off"}' '{"Steam": false}' 'null' '{"steam": false, "heroic": 0}'; do
    sources "$value"
    scanned
    eq "sources $value: listed" "$all" "$listed"
    eq "sources $value: warning" \
        "gamesnack scan: settings.json has an invalid \"sources\", every launcher is scanned" "$err"
done
# Another bad value is not the scan's concern.
printf '{"cardSize": "large", "sources": {"steam": false}}\n' >"$settings"
scanned
eq "another bad value" "heroic:a lutris:copy lutris:l manual:m" "$listed"
if ((EUID)); then
    chmod 000 "$settings"
    scanned
    eq "unreadable: listed" "$all" "$listed"
    has "unreadable: warning" "$err" "every launcher is scanned"
    chmod 600 "$settings"
fi

# As the page changes it.
rm "$settings"
for name in heroic manual; do
    printf '{"sources": {"%s": false}}' "$name" | bash "$root/backend/settings.sh" set >/dev/null
done
scanned
eq "set by settings.sh" "lutris:l steam:1 steam:2" "$listed"
printf '{"sources": null}' | bash "$root/backend/settings.sh" set >/dev/null
scanned
eq "and back" "$all" "$listed"

finish

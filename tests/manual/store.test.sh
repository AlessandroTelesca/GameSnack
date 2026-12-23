#!/usr/bin/env bash
# games.json itself: damaged, several writers, the lock, a link.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

png "$tmp/c.png"
added --title Keep --cover "$tmp/c.png" -- true
keep=$id
good=$(content)

backups() {
    find "${store%/*}" -name 'games.json.corrupt-*' | wc -l
}
for damaged in '{"version": 1, "games": [{"trunc' '' '[]' '{"games": []}' '{"version": 2, "games": []}' \
    '{"version": 1, "games": {}}' '{"version": 1, "games": [1]}' '{"version": 1} {}' \
    '{"version": 1, "games": [{"id": "steam:1", "title": "x", "command": ["x"]}]}' \
    '{"version": 1, "games": [{"id": "manual:a", "title": "x", "command": "x"}]}' \
    '{"version": 1, "games": [{"id": "manual:a", "title": "x", "command": [""]}]}' \
    '{"version": 1, "games": [{"id": "manual:a", "title": "x", "command": ["x"], "cover": 1}]}' \
    '{"version": 1, "games": [{"id": "manual:a", "title": "x", "command": ["x"]}, {"id": "manual:a", "title": "y", "command": ["y"]}]}' \
    '{"version": 1, "art": {"steam:1": "x"}}'; do
    printf '%s' "$damaged" >"$store"
    rm -f -- "${store:?}".corrupt-*
    for command in "add --title x -- true" "edit $keep --title y" "remove $keep" "list" \
        "art steam:1 cover $tmp/c.png"; do
        read -ra words <<<"$command"
        manual "${words[0]}" "${words[@]:1}"
        eq "'$damaged' $command: status" 78 "$status"
        has "'$damaged' $command: message" "$err" "games.json is not valid. Nothing was changed"
    done
    eq "'$damaged': untouched" "$damaged" "$(content)"
    eq "'$damaged': one copy" 1 "$(backups)"
    copy=$(find "${store%/*}" -name 'games.json.corrupt-*')
    eq "'$damaged': the copy" "$damaged" "$(<"$copy")"
    eq "'$damaged': the copy's mode" 600 "$(stat -c %a "$copy")"
    eq "'$damaged': the art stays" 1 "$(copies)"
done
manual --json list
eq "JSON" "false 78" "$(jq -r '"\(.ok) \(.error.status)"' <<<"$out")"
# Another damage gets another copy.
printf 'something else' >"$store"
manual list
eq "second copy" 2 "$(backups)"

# What a person may leave out is filled in, and unknown keys are kept.
printf '{"version": 1, "note": "mine", "games": [{"id": "manual:hand", "title": "Hand", "command": ["true"], "tag": 5}]}' >"$store"
chmod 644 "$store"
manual edit manual:hand --title Edited
eq "hand-written: status" "0 " "$status $err"
eq "hand-written" '["mine",5,"Edited",""]' "$(jq -c '[.note, .games[0].tag, .games[0].title, .games[0].cover]' "$store")"
eq "mode restored" 600 "$(stat -c %a "$store")"

# Several at once: nothing gets lost.
rm -rf -- "${XDG_DATA_HOME:?}"
pids=()
for i in {1..12}; do
    bash "$manual_sh" add --title "Game $i" --cover "$tmp/c.png" -- true "$i" >/dev/null 2>&1 &
    pids+=($!)
done
for pid in "${pids[@]}"; do
    wait "$pid" || fail "a parallel add failed"
done
eq "parallel adds" 12 "$(jq '.games | length' "$store")"
eq "parallel adds: ids" 12 "$(jq '.games | map(.id) | unique | length' "$store")"
eq "one image, one copy" 1 "$(copies)"
no_leftovers parallel

# The lock.
before=$(content)
exec 8<"${store%/*}"
flock 8
GAMESNACK_LOCK_WAIT=0.2 manual add --title x -- true
eq "locked: status" 75 "$status"
has "locked: message" "$err" "another change is still running"
eq "locked: unchanged" "$before" "$(content)"
# Reading needs none.
manual list
eq "locked: list" 0 "$status"
exec 8<&-

# Left by a run that was killed.
: >"${store%/*}/.games.Ab1xYz"
: >"$artdir/.art.Ab1xYz"
added --title Next -- true
no_leftovers "after a killed run"

# A file that cannot be read is neither copied nor replaced.
if ((EUID)); then
    chmod 000 "$store"
    manual add --title x -- true
    eq "unreadable: status" 1 "$status"
    has "unreadable: message" "$err" "cannot read"
    chmod 600 "$store"
fi

# A games.json that is a link stays one.
mv "$store" "$tmp/elsewhere.json"
ln -s "$tmp/elsewhere.json" "$store"
added --title Linked -- true
[[ -L $store ]] || fail "the link was replaced"
eq "written through the link" 1 "$(jq '[.games[] | select(.title == "Linked")] | length' "$tmp/elsewhere.json")"

finish

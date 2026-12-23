#!/usr/bin/env bash
# state.json: what survives a restart, a signal, a bad or locked file and
# changes from outside, and when launches count. Inside a nested niri. Exit code
# 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
export GAMESNACK_LAUNCH_WAIT_MS=10000
dir=${state%/*}

# saved JQ-FILTER: of the file as it is now.
saved() {
    [[ -f $state ]] && jq -e "$1" "$state" >/dev/null 2>&1
}

expect_saved() {
    local deadline=$((SECONDS + 10))
    until saved "$2"; do
        ((SECONDS < deadline)) || die "$1: $(cat "$state" 2>&1)"
        sleep 0.02
    done
}

mode_is() {
    [[ $(stat -c %a -- "$2") == "$1" ]]
}

started() {
    start
    wait_for "the surface" surface_up
    expect_view "the games" '.ids | length > 0'
}

restart() {
    stop
    : >"$log"
    started
}

# replace TEXT: the state file, as another program would, by rename.
replace() {
    printf '%s' "$1" >"$state.other"
    mv -- "$state.other" "$state"
}

backups() {
    find "$dir" -name 'state.json.corrupt-*' | sort
}

qs_complaints() {
    lines "$log" "Write of $state failed"
}

# Nothing is written without a change.
[[ ! -e $state ]] || die "a state before the first start"
started
wait_for "the data directory" test -d "$dir"
mode_is 700 "$dir" || die "directory mode $(stat -c %a "$dir")"
sleep 1.5
[[ ! -e $state ]] || die "a state file without a change"

debug toggleFavorite sample:2
expect_saved "a favorite" '. == {version: 1, favorites: ["sample:2"]}'
wait_for "the file mode" mode_is 600 "$state"
debug toggleFavorite sample:3
debug setHidden sample:4 true
debug move sample:3 -1
expect_saved "all of it" '.favorites == ["sample:2", "sample:3"] and .hidden == ["sample:4"]
    and .order == ["sample:3", "sample:2"]'
mode_is 600 "$state" || die "the mode did not stay: $(stat -c %a "$state")"

# The same after a restart.
restart
expect_view "after a restart" '.favorites == ["sample:2", "sample:3"] and .hidden == ["sample:4"]
    and (.ids == ["sample:0", "sample:1", "sample:2", "sample:3"])'
debug setCategory favorites
expect_view "the own order" '.ids == ["sample:3", "sample:2"]'
debug setCategory all

# At rest nothing is written, nor when the library changes or the same is set.
stamp=$(stat -c '%i %y %z' "$state")
debug setHidden sample:4 true
debug move sample:3 -1
jq -c '.[0].title = "Other"' "$XDG_CACHE_HOME/gamesnack/library.json" >"$work/library"
mv "$work/library" "$XDG_CACHE_HOME/gamesnack/library.json"
sleep 2
[[ $(stat -c '%i %y %z' "$state") == "$stamp" ]] || die "written without a change"
log_clean

# Unknown keys, ids which are not in the library and unusable parts.
stop
cat >"$state" <<'JSON'
{"version": 3, "favorites": ["gone:1", "sample:1", 7, null], "hidden": "nope", "order": {"a": 1},
 "history": {"gone:2": {"last": 100, "count": 3, "extra": true}, "sample:3": {"last": "soon"}, "sample:2": 4},
 "future": {"list": [1, 2]}}
JSON
chmod 644 "$state"
: >"$log"
started
wait_for "a file only for us" mode_is 600 "$state"
expect_view "usable parts" '.favorites == ["gone:1", "sample:1"] and .hidden == []
    and .ids == ["sample:0", "sample:1", "sample:2", "sample:3", "sample:4"]'
(($(lines "$log" "has unusable hidden, order, ignored") == 1)) || die "no line about the unusable parts"
debug toggleFavorite sample:0
expect_saved "kept" '.version == 3 and .favorites == ["gone:1", "sample:1", "sample:0"] and .hidden == "nope"
    and .order == {a: 1} and .history."gone:2" == {last: 100, count: 3, extra: true} and .future == {list: [1, 2]}'
log_clean "has unusable"

# SIGTERM right after a change, and a little after several.
sleep 0.5
debug toggleFavorite sample:4
kill -TERM "$app"
wait "$app" || true
saved '.favorites | index("sample:4")' || die "SIGTERM lost the change: $(cat "$state")"
started
debug toggleFavorite sample:4
debug toggleFavorite sample:3
debug toggleFavorite sample:2
sleep 1
kill -TERM "$app"
wait "$app" || true
saved '.favorites == ["gone:1", "sample:1", "sample:0", "sample:3", "sample:2"]' ||
    die "changes lost: $(cat "$state")"

# SIGKILL in the middle of changes leaves a whole file.
for round in 1 2 3 4; do
    started
    (for _ in {1..40}; do debug toggleFavorite sample:0 >/dev/null 2>&1 || break; done) &
    changes=$!
    sleep "0.$((round * 2))"
    kill -KILL "$app"
    wait "$app" || true
    wait "$changes" || true
    saved '.version == 3 and .future == {list: [1, 2]}' || die "SIGKILL left: $(cat "$state")"
done

# Changes from outside: by rename, in place, and removal.
rm -f -- "$state"
: >"$log"
started
replace '{"favorites": ["sample:4"]}'
expect_view "replaced" '.favorites == ["sample:4"]'
printf '{"favorites": ["sample:3"], "hidden": ["sample:0"]}' >"$state"
expect_view "written in place" '.favorites == ["sample:3"] and .hidden == ["sample:0"] and (.ids | length) == 4'
rm "$state"
expect_view "removed" '.favorites == [] and .hidden == [] and (.ids | length) == 5'
debug toggleFavorite sample:1
expect_saved "written anew" '.favorites == ["sample:1"]'
wait_for "the file mode" mode_is 600 "$state"
log_clean

# Spoiled while running: kept aside, and what is known is written again.
replace '{"favorites": ['
wait_for "the backup" logged "is not a JSON object, kept as state.json.corrupt-"
expect_saved "restored" '.favorites == ["sample:1"]'
[[ $(cat "$(backups)") == '{"favorites": [' ]] || die "the backup: $(backups)"
expect_view "as before" '.favorites == ["sample:1"]'
log_clean "is not a JSON object"
stop

# Invalid at the start: kept aside, not overwritten, empty. Three copies at most.
for n in 1 2 3 4 5; do
    case $n in
        2) spoiled="[\"spoiled $n\"]" ;;
        *) spoiled="spoiled $n" ;;
    esac
    printf '%s' "$spoiled" >"$state"
    : >"$log"
    started
    wait_for "the backup" logged "is not a JSON object, kept as state.json.corrupt-"
    wait_for "the old one to be gone" test ! -e "$state"
    expect_view "empty" '.favorites == [] and (.ids | length) == 5'
    [[ $(cat "$(backups | tail -n 1)") == "$spoiled" ]] || die "backup $n: $(backups)"
    (($(lines "$log" "gamesnack: state: ") == 1)) || die "expected one line"
    sleep 1
    [[ ! -e $state ]] || die "written without a change"
    stop
done
(($(backups | wc -l) == 3)) || die "backups: $(backups)"
[[ $(cat "$(backups | head -n 1)") == "spoiled 3" ]] || die "not the latest three are kept"
# An empty file is no loss.
: >"$state"
: >"$log"
started
debug toggleFavorite sample:2
expect_saved "after an empty file" '.favorites == ["sample:2"]'
(($(backups | wc -l) == 3)) || die "an empty file was backed up"
log_clean
stop

if ((EUID != 0)); then
    # Unreadable: kept in memory, the file left alone.
    printf '{"favorites": ["sample:4"]}' >"$state"
    chmod 000 "$state"
    : >"$log"
    started
    wait_for "the line" logged "cannot be read, changes are kept in memory only"
    for id in sample:0 sample:1 sample:2; do
        debug toggleFavorite "$id"
        sleep 0.6
    done
    expect_view "in memory" '.favorites == ["sample:0", "sample:1", "sample:2"]'
    (($(lines "$log" "gamesnack: state: ") == 1 && $(qs_complaints) == 0)) || die "expected one line"
    stop
    mode_is 0 "$state" || die "the mode was changed"
    chmod 600 "$state"
    [[ $(cat "$state") == '{"favorites": ["sample:4"]}' ]] || die "an unreadable file was overwritten"

    # Unwritable: the same, and saved once it can be again.
    : >"$log"
    chmod 500 "$dir"
    started
    for id in sample:0 sample:1 sample:2; do
        debug toggleFavorite "$id"
        sleep 0.6
    done
    expect_view "in memory" '.favorites == ["sample:4", "sample:0", "sample:1", "sample:2"]'
    (($(lines "$log" "cannot be written, changes are kept in memory only") == 1)) || die "expected one line"
    (($(qs_complaints) == 1)) || die "a write was tried again and again"
    [[ $(cat "$state") == '{"favorites": ["sample:4"]}' ]] || die "written after all"
    chmod 700 "$dir"
    debug toggleFavorite sample:3
    expect_saved "saved again" '.favorites == ["sample:4", "sample:0", "sample:1", "sample:2", "sample:3"]'
    log_clean "cannot be written" "Write of $state failed"
    stop
fi

# Launches. The "games" are "true", which opens no window.
rm -f -- "$state"
: >"$log"
started
launch_selected() {
    local seen
    seen=$(lines "$log" "gamesnack: launch ")
    nav_on
    press Return
    nav_ended activated
    wait_for "the launch" more_than "$seen" "$log" "gamesnack: launch "
}
order_is() {
    expect_view "$1" ".ids == [$2]"
}
library_order='"sample:0", "sample:1", "sample:2", "sample:3", "sample:4"'

debug select 2
before=$EPOCHSECONDS
launch_selected
launched=$EPOCHSECONDS
expect_saved "the record" '.history."sample:2" | .count == 1 and .last >= '"$before"
# Recorded and told at once, but it keeps its place.
order_is "no jump" "$library_order"
view_is '.selectedId == "sample:2"' || die "the selection moved"
entry=$(debug game)
jq -e '.id == "sample:2" and .launches == 1 and .lastPlayed >= '"$before" <<<"$entry" >/dev/null ||
    die "the entry: $entry"
# Not for a window which closes, nor for a new library, while it starts.
start_probe
stop_probe
jq -c '.[4].title = "Another title"' "$XDG_CACHE_HOME/gamesnack/library.json" >"$work/library"
mv "$work/library" "$XDG_CACHE_HOME/gamesnack/library.json"
wait_for "the new library" view_is '.ids | length == 5'
sleep 0.5
order_is "still no jump" "$library_order"
# Once that is over, the next window to close does it.
while ((EPOCHSECONDS <= launched + 11)); do
    sleep 0.2
done
start_probe
stop_probe
order_is "after a window" '"sample:2", "sample:0", "sample:1", "sample:3", "sample:4"'
view_is '.selectedId == "sample:2" and .selected == 0' || die "the selection did not go along"

# Or the user choosing what to see, also at once.
# Launched in the same second as the one before or later, this is the order: of
# two equal times the title decides, and "Moss and Iron" is before "Vesper Orbit".
debug select 3
launch_selected
order_is "no jump" '"sample:2", "sample:0", "sample:1", "sample:3", "sample:4"'
debug setCategory all
order_is "by choice" '"sample:3", "sample:2", "sample:0", "sample:1", "sample:4"'
view_is '.selectedId == "sample:3"' || die "the selection did not stay"

# Kept over a restart, and counted up.
restart
order_is "after a restart" '"sample:3", "sample:2", "sample:0", "sample:1", "sample:4"'
launch_selected
expect_saved "counted" '.history."sample:3".count == 2'
log_clean
stop

# A launch which fails is not recorded, nor one without a command.
mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
[[ "$1 $2 $3" != "msg action spawn" ]] || { echo "Error: no such luck" >&2; exit 1; }
exec "$REAL_NIRI" "$@"
FAKE
chmod +x "$work/fake/niri"
export REAL_NIRI
REAL_NIRI=$(command -v niri)
jq -c 'map(if .id == "sample:4" then .launch = [] else . end)' "$XDG_CACHE_HOME/gamesnack/library.json" >"$work/library"
mv "$work/library" "$XDG_CACHE_HOME/gamesnack/library.json"
stamp=$(stat -c '%i %y' "$state")
: >"$log"
app_path=$work/fake:$PATH
started
expect_view "the order" '.ids == ["sample:3", "sample:2", "sample:0", "sample:1", "sample:4"]'
debug select 1
expect_view "selected" '.selectedId == "sample:2"'
nav_on
press Return
wait_for "the warning" logged "cannot launch sample:2: niri msg failed"
debug select 4
expect_view "selected" '.selectedId == "sample:4"'
nav_on
press Return
wait_for "the warning" logged "cannot launch sample:4: no command"
sleep 0.7
saved '.history."sample:2".count == 1 and .history."sample:4" == null' || die "history: $(cat "$state")"
[[ $(stat -c '%i %y' "$state") == "$stamp" ]] || die "a failed launch was written"
log_clean "cannot launch"
stop
app_path=""

# The history does not grow for ever: the oldest go.
jq -nc '{history: ([range(600) | {("gone:\(.)"): {last: (. + 1000), count: 1}}] | add)}' >"$state"
: >"$log"
started
launch_selected
expect_saved "bounded" '(.history | length) == 500 and .history."gone:599" and .history."gone:101"
    and .history."gone:100" == null and ([.history | keys[] | select(startswith("sample:"))] | length) == 1'
log_clean
stop

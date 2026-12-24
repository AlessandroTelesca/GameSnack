#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# A chain of symlinks, one of them relative, as an install might create.
ln -s "$root/bin/gamesnack" "$tmp/direct"
ln -s direct "$tmp/gamesnack"
# Nothing here may read or write the user's own data.
export HOME=$tmp/home XDG_CACHE_HOME=$tmp/cache XDG_DATA_HOME=$tmp/data
export XDG_CONFIG_HOME=$tmp/config XDG_DATA_DIRS=$tmp/share GAMESNACK_FLATPAK_DIR=$tmp/flatpak
export GAMESNACK_ADAPTERS_DIR=$tmp/adapters GAMESNACK_STEAM_ROOT=$tmp/no-steam
unset GAMESNACK_LOCK_WAIT
mkdir -p "$HOME" "$GAMESNACK_ADAPTERS_DIR"
fails=0

# check STATUS STDOUT-PATTERN STDERR-PATTERN CLI [ARGS...]; "" means no output.
check() {
    local want=$1 out=$2 err=$3 status=0 got_out got_err
    shift 3
    "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    got_out=$(<"$tmp/out")
    got_err=$(<"$tmp/err")
    # shellcheck disable=SC2053  # the right-hand sides are patterns
    if [[ $status != "$want" || $got_out != $out || $got_err != $err ]]; then
        printf '%s: status %s\nstdout: %s\nstderr: %s\n' "$*" "$status" "$got_out" "$got_err"
        fails=1
    fi
}

for cli in "$root/bin/gamesnack" "$tmp/gamesnack"; do
    for args in "" help -h --help; do
        check 0 "usage: gamesnack*files: $root" "" "$cli" $args
    done
    check 0 "gamesnack [0-9]*" "" "$cli" version
    for cmd in run nav status settings; do
        check 1 "" "*$cmd: no Wayland session*" env -u WAYLAND_DISPLAY "$cli" "$cmd"
    done
    check 64 "" "*expected on, off or toggle*" "$cli" nav sideways
    check 64 "" "*unknown command: bogus*usage:*" "$cli" bogus
    check 64 "" "*unknown command: *usage:*" "$cli" ""
    check 64 "" "*refresh: takes no arguments" "$cli" refresh now
    check 64 "" "*settings: takes no arguments" "$cli" settings now
done

# refresh, without any session, with an adapter made here: never the real
# library, cache or Steam.
if command -v jq >/dev/null && command -v flock >/dev/null && command -v timeout >/dev/null; then
    cat >"$tmp/adapters/sample.sh" <<EOF
[[ ! -e "$tmp/broken" ]] || exit 3
echo '[{"id":"sample:1","source":"sample","title":"One","lastPlayed":0,"playtimeMin":0,"cover":"","hero":"","logo":"","launch":["true"]}]'
EOF
    offline=(env -u WAYLAND_DISPLAY -u XDG_RUNTIME_DIR "$tmp/gamesnack" refresh)
    check 0 "gamesnack scan: 1 games, changed" "" "${offline[@]}"
    check 0 "gamesnack scan: 1 games, unchanged" "" "${offline[@]}"
    : >"$tmp/broken"
    check 0 "gamesnack scan: 1 games, unchanged" "*sample adapter failed*keeping its previous entries" "${offline[@]}"
    rm "$XDG_CACHE_HOME/gamesnack/library.json"
    check 1 "" "*every adapter failed*" "${offline[@]}"
    rm "$tmp/broken"
    exec {held}<"$XDG_CACHE_HOME/gamesnack"
    flock "$held"
    check 75 "" "*another scan is still running" env GAMESNACK_LOCK_WAIT=0 "${offline[@]}"
    exec {held}<&-
fi

# add, edit, remove, list and art, with the manual adapter and one which counts
# the scans.
have=1
for tool in jq flock timeout sha256sum od awk cmp; do
    command -v "$tool" >/dev/null || have=0
done
if ((have)); then
    export GAMESNACK_ADAPTERS_DIR=$tmp/counted XDG_CACHE_HOME=$tmp/cache2
    mkdir -p "$GAMESNACK_ADAPTERS_DIR" "$tmp/from here"
    ln -s "$root/backend/adapters/manual.sh" "$GAMESNACK_ADAPTERS_DIR/manual.sh"
    printf 'echo >>"%s"\necho "[]"\n' "$tmp/scans" >"$GAMESNACK_ADAPTERS_DIR/count.sh"
    library=$XDG_CACHE_HOME/gamesnack/library.json
    store=$XDG_DATA_HOME/gamesnack/games.json
    cli=(env -u WAYLAND_DISPLAY -u XDG_RUNTIME_DIR "$tmp/gamesnack")

    # same DESCRIPTION EXPECTED ACTUAL
    same() {
        [[ $2 == "$3" ]] || {
            printf "%s: expected '%s', got '%s'\n" "$@"
            fails=1
        }
    }
    # scans COUNT DESCRIPTION: how often the library was scanned since the last call.
    scans() {
        local got=0
        [[ ! -f $tmp/scans ]] || got=$(wc -l <"$tmp/scans")
        same "scans $2" "$1" "$got"
        rm -f "$tmp/scans"
    }
    # json FILTER: of the last stdout, which has to be one line of JSON.
    json() {
        same "lines of --json" 1 "$(wc -l <"$tmp/out")"
        jq -c "$1" "$tmp/out"
    }

    printf '\x89PNG\r\n\x1a\nrest' >"$tmp/from here/-my cover.png"
    printf '#!/bin/sh\n' >"$tmp/from here/a game"
    chmod +x "$tmp/from here/a game"

    # Arguments are passed on as they are; relative paths are the caller's.
    cd "$tmp/from here"
    check 0 '{"ok":true,*' "" "${cli[@]}" add --title "-My  Game *" --cover "-my cover.png" --json -- \
        "./a game" -x "two  words" "" '$HOME' --json --help --
    cd "$root"
    scans 1 "after add"
    id=$(json .game.id)
    id=${id//\"/}
    want=$(jq -cn --arg program "$tmp/from here/a game" \
        '[$program, "-x", "two  words", "", "$HOME", "--json", "--help", "--"]')
    same "title and command" "[\"-My  Game *\",$want]" "$(json '[.game.title, .game.command]')"
    same "library after add" "[\"-My  Game *\",$want]" \
        "$(jq -c --arg id "$id" '.[] | select(.id == $id) | [.title, .launch]' "$library")"
    [[ -s $(jq -r '.[0].cover' "$library") ]] || same "cover in the library" "a file" none

    check 0 "*$id*-My  Game \**" "" "${cli[@]}" list
    check 0 '{"ok":true,*' "" "${cli[@]}" --json list
    same "--json list" "[\"$id\"]" "$(json '[.games[].id]')"
    check 0 '{"ok":true,*' "" "${cli[@]}" list --json
    scans 0 "after list"

    # A warning goes to stderr, beside clean JSON.
    check 0 '{"ok":true,*' "*no such command*" "${cli[@]}" --json edit "$id" --title "--help" \
        -- no-such-command-here
    same "edited" '"--help"' "$(json .game.title)"
    same "library after edit" '"--help"' "$(jq -c '.[0].title' "$library")"
    scans 1 "after edit"

    check 0 "*hero set for $id" "" "${cli[@]}" art "$id" hero "$tmp/from here/-my cover.png"
    [[ -s $(jq -r '.[0].hero' "$library") ]] || same "hero in the library" "a file" none
    check 0 '{"ok":true,*' "" "${cli[@]}" art "$id" hero --clear --json
    same "hero cleared" '""' "$(jq -c '.[0].hero' "$library")"
    scans 2 "after art"

    # Help after a command shows the usage and changes nothing.
    before=$(<"$store")
    for args in "add --help" "remove $id -h" "--json art --help" "add --title T --help -- true"; do
        check 0 "usage: gamesnack*art ID*" "" "${cli[@]}" $args
    done
    same "games.json after --help" "$before" "$(<"$store")"

    # Failures keep the status of manual.sh and scan nothing.
    check 64 "" "*add needs a command*" "${cli[@]}" add --title T
    check 64 '{"ok":false,*"status":64*' "*" "${cli[@]}" --json status
    check 65 "" "*not a PNG, JPEG or WebP image*" "${cli[@]}" art "$id" cover "$tmp/from here/a game"
    check 66 '{"ok":false,*"status":66*' "*no manual game*" "${cli[@]}" remove manual:none --json
    same "status in the JSON" 66 "$(json .error.status)"
    exec {held}<"$XDG_DATA_HOME/gamesnack"
    flock "$held"
    check 75 "" "*another change is still running" env GAMESNACK_LOCK_WAIT=0 "${cli[@]}" remove "$id"
    exec {held}<&-
    cp "$store" "$tmp/store"
    echo broken >"$store"
    check 78 "" "*is not valid*" "${cli[@]}" list
    check 78 '{"ok":false,*' "*is not valid*" "${cli[@]}" --json remove "$id"
    cp "$tmp/store" "$store"
    scans 0 "after failures"

    # A change which cannot be scanned is still made; one line says so.
    exec {held}<"$XDG_CACHE_HOME/gamesnack"
    flock "$held"
    check 0 '{"ok":true,*' "gamesnack edit: saved, but*another scan is still running*gamesnack refresh\"" \
        env GAMESNACK_LOCK_WAIT=0 "${cli[@]}" --json edit "$id" --title Two
    same "lines of stderr" 1 "$(wc -l <"$tmp/err")"
    exec {held}<&-
    mv "$library" "$tmp/library"
    mkdir "$tmp/failing"
    echo 'exit 3' >"$tmp/failing/sample.sh"
    check 0 "*changed $id (Three)" "gamesnack edit: saved, but*the scan failed*" \
        env GAMESNACK_ADAPTERS_DIR="$tmp/failing" "${cli[@]}" edit "$id" --title Three
    same "lines of stderr" 1 "$(wc -l <"$tmp/err")"
    mv "$tmp/library" "$library"

    check 0 "*removed $id (Three)" "" "${cli[@]}" remove "$id"
    same "library after remove" "[]" "$(jq -c . "$library")"
    scans 1 "after remove"

    # A desktop entry, by its id.
    mkdir -p "$tmp/share/applications"
    printf '[Desktop Entry]\nType=Application\nName=From Desktop\nExec=true\n' \
        >"$tmp/share/applications/org.example.Game.desktop"
    check 0 '{"ok":true,*' "*" "${cli[@]}" --json add --desktop org.example.Game
    same "desktop entry" "[\"gio\",\"launch\",\"$tmp/share/applications/org.example.Game.desktop\"]" \
        "$(json .game.command)"
    scans 1 "after add --desktop"
fi

exit "$fails"

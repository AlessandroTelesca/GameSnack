#!/usr/bin/env bash
# manual.sh: add, edit, remove, list, odd data, and errors.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

manual list
eq "list without games" "0 " "$status $out$err"
manual --json list
eq "list without games, JSON" '{"ok":true,"warnings":[],"games":[],"art":{}}' "$out"
[[ ! -e $XDG_DATA_HOME ]] || fail "list created something"

manual add --title "Kettle" -- true --fast
eq "add: status" "0 " "$status $err"
id=$(jq -r '.games[0].id' "$store")
[[ $id =~ ^manual:[0-9a-f]{16}$ ]] || fail "id: $id"
eq "add: message" "gamesnack manual: added $id (Kettle)" "$out"
eq "add: stored" '{"id":"'"$id"'","title":"Kettle","command":["true","--fast"],"cover":"","hero":"","logo":""}' \
    "$(jq -c '.games[0]' "$store")"
eq "version" 1 "$(jq .version "$store")"
eq "file mode" 600 "$(stat -c %a "$store")"
first=$id

# Titles and arguments are data.
odd=('two words' "it's" 'say "x"' $'line\nbreak' '' '-x' '--json' '--' '$(touch '"$tmp/evaluated"')' '`id`' 'Ünï 雪 🎮' 'a\b' '*' '~')
added --title $'-Dash "quoted"\nsecond line 雪' -- true "${odd[@]}"
eq "odd title" $'-Dash "quoted"\nsecond line 雪' "$(stored "$id" .title)"
eq "odd arguments" "$(printf '%s\0' true "${odd[@]}" | jq -Rsc 'split("\u0000")[:-1]')" "$(stored "$id" '.command | tojson')"
eq "answer" "$(jq -c --arg id "$id" '.games[] | select(.id == $id)' "$store")" "$(jq -c .game <<<"$out")"
[[ ! -e $tmp/evaluated ]] || fail "an argument was evaluated"
[[ $id != "$first" ]] || fail "two games with one id"
second=$id

# Titles may look like options.
added --title --json -- true
eq "title --json" --json "$(stored "$id" .title)"
manual remove "$id"
eq "remove" "0 gamesnack manual: removed $id (--json)" "$status $out"
eq "removed" 2 "$(jq '.games | length' "$store")"

manual list
eq "list: status" 0 "$status"
eq "list: one line a game" 2 "$(wc -l <<<"$out")"
has "list: command" "$out" "$first"$'\t''Kettle'$'\t''true --fast'
has "list: control characters" "$out" '-Dash "quoted" second line 雪'
manual --json list
eq "list JSON" "$first $second" "$(jq -r '[.games[].id] | join(" ")' <<<"$out")"

# A command that is not there is a warning.
added --title Gone -- no-such-program-here
has "missing command: warning" "$err" "no such command, saved anyway: no-such-program-here"
eq "missing command: in JSON" "no such command, saved anyway: no-such-program-here" "$(jq -r '.warnings[0]' <<<"$out")"
manual remove "$id"
added --title Gone -- /no/such/program
has "missing program" "$err" "no such program, saved anyway: /no/such/program"
manual remove "$id"
# A relative program would be looked up elsewhere when started.
file "$tmp/a dir/run me" '#!/bin/sh'
chmod +x "$tmp/a dir/run me"
cd "$tmp/a dir"
added --title Relative -- "./run me" ./argument
cd "$root"
eq "relative program" "$tmp/a dir/run me|./argument" "$(stored "$id" '.command | join("|")')"
eq "relative program: no warning" "" "$err"

# Edit keeps the id and what is not named.
manual edit "$first" --title "Copper Kettle"
eq "edit title" "0 gamesnack manual: changed $first (Copper Kettle)" "$status $out"
eq "command kept" "true --fast" "$(stored "$first" '.command | join(" ")')"
manual --json edit "$first" -- false -v
eq "edit command" "0 false -v|Copper Kettle" "$status $(jq -r '.game | "\(.command | join(" "))|\(.title)"' <<<"$out")"

before=$(content)
# refused STATUS MESSAGE ARGS...
refused() {
    local wanted=$1 message=$2
    shift 2
    manual "$@"
    eq "$*: status" "$wanted" "$status"
    has "$*: message" "$err" "$message"
    eq "$*: nothing changed" "$before" "$(content)"
}
refused 64 "no command"
refused 64 "unknown command: launch" launch "$first"
refused 64 "add needs --title or --desktop" add -- true
refused 64 "add needs a command after --" add --title x
refused 64 "no command after --" add --title x --
refused 64 "no command after --" add --title x -- ""
refused 64 "no command after --" edit "$first" --
refused 64 "the title is empty" add --title "  " -- true
refused 64 "the title is empty" edit "$first" --title ""
refused 64 "--title needs a value" add --title
refused 64 "unknown option: --bogus" add --bogus --title x -- true
refused 64 "unexpected argument: extra" add extra --title x -- true
refused 64 "add does not take --clear" add --clear --title x -- true
refused 64 "remove does not take --title" remove "$first" --title x
refused 64 "edit needs something to change" edit "$first"
refused 64 "edit needs one id" edit --title x
refused 64 "remove needs one id" remove
refused 64 "remove needs one id" remove "$first" "$second"
refused 64 "unexpected argument: all" list all
refused 66 "no manual game with the id: manual:none" edit manual:none --title x
refused 66 "no manual game with the id: steam:730" edit steam:730 --title x
refused 66 "no manual game with the id: manual:none" remove manual:none
refused 65 "not valid UTF-8" add --title $'bad \xff' -- true
refused 65 "not valid UTF-8" add --title x -- true $'bad \xc0\xaf'
refused 65 "not valid UTF-8" edit "$first" -- $'\xff'

# Errors in JSON, wherever --json stands.
manual add --title x --bogus --json -- true
eq "JSON error" '{"ok":false,"warnings":[],"error":{"status":64,"message":"unknown option: --bogus"}}' "$out"
manual edit manual:none --title x --json
eq "JSON not found" "66 false 66" "$status $(jq -r '"\(.ok) \(.error.status)"' <<<"$out")"
manual --json
eq "JSON without a command" "64 false" "$status $(jq .ok <<<"$out")"
# After "--" it belongs to the game.
added --title J -- true --json
eq "--json as an argument" "true --json" "$(stored "$id" '.command | join(" ")')"

manual --help
eq "help: status" 0 "$status"
has "help" "$out" "usage: manual.sh [--json] add --title T"
eq "help: lines" 7 "$(wc -l <<<"$out")"

no_leftovers
finish

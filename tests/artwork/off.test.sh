#!/usr/bin/env bash
# Without a key, or switched off, nothing is sent. Also usage and input errors.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

library "$(game steam:730 "Sample")"

# quiet DESCRIPTION LINE
quiet() {
    fetch
    eq "$1: status" 0 "$status"
    eq "$1: line" "gamesnack artwork: $2" "$out"
    eq "$1: calls" 0 "$(calls)"
    [[ ! -e $store ]] || fail "$1: a store was made"
    [[ $out$err != *"$key"* ]] || fail "$1: the key is in the output"
}
nokey="no API key, nothing to do"

quiet "no settings file" "$nokey"
echo '{}' >"$settings"
quiet "no key" "$nokey"
echo '{"steamGridDbKey": ""}' >"$settings"
quiet "empty key" "$nokey"
echo '{"steamGridDbKey": null}' >"$settings"
quiet "null key" "$nokey"
echo '{"steamGridDbKey": 12345}' >"$settings"
quiet "key of the wrong type" "$nokey"

settings_key false
quiet "switched off" "switched off"
settings_key '"false"'
quiet "switch of the wrong type" "switched off"
settings_key null
quiet "switch set to null" "switched off"
echo '{"onlineArtwork": false}' >"$settings"
quiet "switched off without a key" "switched off"

printf '{"steamGridDbKey": "%s",}\n' "$key" >"$settings"
quiet "malformed" "$nokey"
has "malformed: warning" "$err" "treated as having no key"
printf '["%s"]\n' "$key" >"$settings"
quiet "not an object" "$nokey"
printf '{"steamGridDbKey": "%s"}\n{}\n' "$key" >"$settings"
quiet "two documents" "$nokey"
: >"$settings"
quiet "empty file" "$nokey"
# Would add a line to curl's configuration.
printf '{"steamGridDbKey": "abc\\"\\nurl = \\"https://example.org"}\n' >"$settings"
quiet "key with a quote and a newline" "$nokey"
has "bad key: warning" "$err" "not a key"

settings_key true
rm -- "${library:?}"
quiet "no library yet" "no library yet, nothing to do"
echo '[]' >"$library"
fetch
eq "empty library" "0 gamesnack artwork: nothing to do" "$status $out"
library "$(game steam:730 "Sample" /a.png /b.png /c.png)"
fetch
eq "all art there" "0 gamesnack artwork: nothing to do" "$status $out"
eq "all art there: calls" 0 "$(calls)"

fetch "$tmp/no such file"
eq "missing argument file" 66 "$status"
echo '{"a":1}' >"$library"
fetch
eq "library not an array" 65 "$status"
echo 'not json' >"$library"
fetch
eq "library not JSON" 65 "$status"
eq "calls after all that" 0 "$(calls)"

for args in "" "nothing" "apply x" "fetch a b"; do
    # shellcheck disable=SC2086  # several words
    run "$artwork" $args
    eq "usage '$args'" 64 "$status"
done
GAMESNACK_ARTWORK_LIMIT=x fetch
eq "bad limit" 64 "$status"

# A path argument, and a key with blanks around it.
printf '{"steamGridDbKey": " %s\\n"}\n' "$key" >"$settings"
library "$(game steam:730 "Sample")"
mv -- "$library" "$tmp/other library.json"
fetch "$tmp/other library.json"
eq "path argument" "0 gamesnack artwork: 3 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
has "trimmed key is sent" "$(<"$FAKE/stdin")" "header = \"Authorization: Bearer $key\""
no_leftovers

finish

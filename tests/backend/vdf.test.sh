#!/usr/bin/env bash
# Reading Steam's text format: the converter, odd titles, broken manifests.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

vdf() {
    LC_ALL=C awk -f "$root/backend/lib/vdf2json.awk" -- "$@"
}

printf '\357\273\277// a comment\r\n"Outer" [$WIN32]\r\n{\r\n\t"Key"\t\t"a \\"b\\" \\\\ c\\td" // another\r\n  "EMPTY" ""\r\n\t"Multi"\t"one\r\ntwo"\r\n\t"Brace" "{ } //"\r\n\t"Inner" { "K" "v" }\r\n\t"None"\r\n\t{\r\n\t}\r\n}\r\n' >"$tmp/a=b.vdf"
eq "converter" \
    '{"outer":{"key":"a \"b\" \\ c\td","empty":"","multi":"one\ntwo","brace":"{ } //","inner":{"k":"v"},"none":{}}}' \
    "$(vdf "$tmp/a=b.vdf" | jq -c .data)"

# broken NAME CONTENT ERROR
broken() {
    printf '%b' "$2" >"$tmp/$1"
    eq "$1" "$3" "$(vdf "$tmp/$1" | jq -r .error)"
}
broken empty '' "no data"
broken zeroes '\0\0\0\0' "no data"
broken open-block '"a"\n{\n"b" "c"\n' truncated
broken open-string '"a"\n{\n"b" "c' truncated
broken no-value '"a"\n{\n"b"\n}\n' "unexpected }"
broken extra-brace '"a" "b"\n}\n' "unexpected }"
broken no-key '{\n}\n' "unexpected {"
broken words 'not a vdf file\n' "unexpected character"
eq "missing file" "cannot read" "$(vdf "$tmp/not there" | jq -r .error)"
eq "one line per file" 2 "$(vdf "$tmp/empty" "$tmp/a=b.vdf" | wc -l)"

# Titles are data: whatever they contain arrives unchanged.
titles=(
    'Say "Cheese"'
    '$(touch '"$tmp"'/run) `touch '"$tmp"'/run` ${HOME}'
    '-n --help'
    'back\slash\'
    'Ünïcödé 漢字 ⛏️'
    "tab	and ; & | * ? ' <>"
    $'two\nlines'
    '  spaces  '
    '{ "StateFlags" "0" } //'
)
for i in "${!titles[@]}"; do
    manifest "$steam" $((100 + i)) "${titles[i]}"
done
# An escaped newline, CRLF line ends and keys in another case.
printf '"AppState"\r\n{\r\n\t"appid"\t"200"\r\n\t"name"\t"escaped\\nnewline"\r\n\t"StateFlags"\t"4"\r\n}\r\n' \
    >"$steam/steamapps/appmanifest_200.acf"
printf '"APPSTATE"\n{\n\t"AppID"\t"201"\n\t"Name"\t"Shouted Keys"\n\t"stateflags"\t"4"\n\t"lastplayed"\t"77"\n}\n' \
    >"$steam/steamapps/appmanifest_201.acf"
scan_json
for i in "${!titles[@]}"; do
    eq "title $i" "${titles[i]}" "$(field $((100 + i)) title)"
done
[[ ! -e $tmp/run ]] || fail "a title was executed"
eq "escaped newline" $'escaped\nnewline' "$(field 200 title)"
eq "key case" "Shouted Keys 77" "$(field 201 title) $(field 201 lastPlayed)"

# A broken manifest costs that one game only.
rm -f -- "${steam:?}"/steamapps/appmanifest_*.acf
manifest "$steam" 1 "Good One"
manifest "$steam" 2 "Cut Short"
truncated=$(<"$steam/steamapps/appmanifest_2.acf")
printf '%s' "${truncated:0:60}" >"$steam/steamapps/appmanifest_2.acf"
printf 'garbage\n' >"$steam/steamapps/appmanifest_3.acf"
: >"$steam/steamapps/appmanifest_4.acf"
manifest "$steam" 5 "Bad Appid"
sed -i 's/"5"/"5; rm -rf x"/' "$steam/steamapps/appmanifest_5.acf"
manifest "$steam" 6 ""
printf '"AppState"\n{\n\t"appid"\t"7"\n\t"name"\t"No Flags"\n}\n' >"$steam/steamapps/appmanifest_7.acf"
printf '"SomethingElse"\n{\n\t"appid"\t"8"\n}\n' >"$steam/steamapps/appmanifest_8.acf"
printf '"AppState" "text"\n' >"$steam/steamapps/appmanifest_9.acf"
mkdir "$steam/steamapps/appmanifest_10.acf"
printf '"AppState" {' >"$steam/steamapps/appmanifest_11.acf.123.tmp"
manifest "$steam" 12 "Good Two"
scan_json
eq "broken manifests" "1 12" "$(ids)"
for i in 2 3 4 5 6 7 8 9; do
    has "warning for $i" "$err" "appmanifest_$i.acf:"
done
[[ $err != *appmanifest_11* ]] || fail "a temporary file was read"

finish

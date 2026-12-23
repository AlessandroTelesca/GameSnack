#!/usr/bin/env bash
# shortcuts2json: what it reads from a binary shortcuts.vdf, and what it rejects.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
compile "$root/native/shortcuts2json.c" "$converter"

input=$tmp/shortcuts.vdf

# convert: runs the program on $input; sets status, out and err.
convert() {
    run "$converter" "$input"
}
# good DESCRIPTION: $input must be accepted, with valid UTF-8 JSON as the output.
good() {
    convert
    eq "$1: status ($err)" 0 "$status"
    eq "$1: stderr" "" "$err"
    iconv -f utf-8 -t utf-8 "$tmp/out" >/dev/null || fail "$1: output is not UTF-8"
    jq -e 'type == "array"' "$tmp/out" >/dev/null || fail "$1: output is not a JSON array"
}
# bad DESCRIPTION MESSAGE: $input must be rejected, without any output.
bad() {
    convert
    eq "$1: status ($err)" 1 "$status"
    eq "$1: no output" 0 "$(stat -c %s "$tmp/out")"
    has "$1: message" "$err" "$2"
}
get() {
    jq -r "$1" "$tmp/out"
}

document true >"$input"
good "no shortcuts"
eq "no shortcuts: output" "[]" "$out"

# appid -1294967295 is 3000000001 unsigned.
one() {
    shortcut -1294967295 'Copper Kettle' '"/opt/copper kettle/run"' 1700000000
}
document one >"$input"
good "one entry"
eq "one entry" '{"appid":3000000001,"gameid":"12884901892328521728","name":"Copper Kettle","exe":"\"/opt/copper kettle/run\"","launchOptions":"-x","lastPlayTime":1700000000,"hidden":false}' \
    "$(jq -c '.[0]' "$tmp/out")"

several() {
    shortcut -1 'First' a 4294967295
    shortcut 2147483648 'Second' b 0 1
    shortcut 1 'Third' c
}
document several >"$input"
good "several"
eq "several: ids" "4294967295 2147483648 1" "$(get 'map(.appid) | join(" ")')"
eq "several: largest game id" 18446744069448138752 "$(get '.[0].gameid')"
eq "several: hidden" "false true false" "$(get 'map(.hidden | tostring) | join(" ")')"
eq "several: unsigned time" 4294967295 "$(get '.[0].lastPlayTime')"

# The case of the keys differs between Steam versions.
cases() {
    vmap 0
    vint AppId 7
    vstr appname 'Lower'
    vstr exe 'x'
    vint lastplaytime 5
    vint ishidden 1
    vend
    vmap 1
    vint APPID 8
    vstr APPNAME 'Upper'
    vstr EXE 'y'
    vend
}
{
    vmap Shortcuts
    cases
    vend
    vend
} >"$input"
good "key case"
eq "key case" "7 Lower x 5 true,8 Upper y 0 false" \
    "$(get 'map("\(.appid) \(.name) \(.exe) \(.lastPlayTime) \(.hidden)") | join(",")')"

no_appid() {
    shortcut "" 'Old Entry' '"old"'
    shortcut 0 'Zero' 'z'
}
document no_appid >"$input"
good "no appid"
eq "no appid" "null null,null null" "$(get 'map("\(.appid) \(.gameid)") | join(",")')"

# Only the entry's own values count, not those of maps inside it, and values of a
# wrong type are passed over.
inner() {
    vmap 0
    vint appid 9
    vint AppName 5
    vstr IsHidden 1
    vmap tags
    vstr AppName 'a tag'
    vint appid 10
    vend
    vend
    vstr stray 'not an entry'
}
document inner >"$input"
good "nested values"
eq "nested values" '[9,"","",false]' "$(jq -c '.[0] | [.appid, .name, .exe, .hidden]' "$tmp/out")"

# Another map beside "shortcuts" is not read.
{
    vmap other
    one
    vend
    vmap shortcuts
    shortcut 5 'Only' e
    vend
    vend
} >"$input"
good "other root map"
eq "other root map" Only "$(get 'map(.name) | join(",")')"

# Text.
text() {
    shortcut 1 $'Quote " backslash \\ newline\nend\ttab\x01\x1b\x7f' 'e'
    shortcut 2 'Ünïcode – 雪 🎮' 'e'
    # A lone continuation byte, a stray lead byte, overlong forms, a surrogate,
    # beyond U+10FFFF, and a sequence cut off by the end of the string.
    shortcut 3 $'a\x80b\xffc\xc0\xafd\xed\xa0\x80e\xf4\x90\x80\x80f\xe2\x82' 'e'
}
document text >"$input"
good "text"
eq "quotes and control characters" $'Quote " backslash \\ newline\nend\ttab\x01\x1b\x7f' "$(get '.[0].name')"
eq "UTF-8" 'Ünïcode – 雪 🎮' "$(get '.[1].name')"
r=$'\xef\xbf\xbd'
eq "invalid UTF-8" "a${r}b${r}c$r${r}d$r$r${r}e$r$r$r${r}f$r" "$(get '.[2].name')"

long=$(head -c 1000000 /dev/zero | tr '\0' x)
big_name() {
    shortcut 1 "$long" e
}
document big_name >"$input"
good "long string"
eq "long string: length" 1000000 "$(get '.[0].name | length')"

# Launch options: present, empty, absent, a key in another case, a value of
# another type, and text that is not clean.
options() {
    shortcut 1 'Plain' e 0 0 'lutris:rungameid/3'
    shortcut 2 'Empty' e 0 0 ''
    vmap 2
    vint appid 3
    vstr AppName 'Absent'
    vend
    vmap 3
    vint appid 4
    vstr LAUNCHOPTIONS 'upper'
    vmap tags
    vstr LaunchOptions 'of a tag'
    vend
    vend
    vmap 4
    vint appid 5
    vint LaunchOptions 7
    vend
    vmap 5
    vint appid 6
    vstr launchoptions 'lower'
    vend
    shortcut 7 'Quotes' e 0 0 $'"heroic://launch?appName=A&runner=gog" \\ $(x) `y`;\nz'
    shortcut 8 'Bytes' e 0 0 $'a\x80b\xffc\xe2\x82'
}
document options >"$input"
good "launch options"
eq "launch options" '["lutris:rungameid/3","","","upper","","lower"]' \
    "$(jq -c '[.[0:6][].launchOptions]' "$tmp/out")"
eq "quotes in the options" $'"heroic://launch?appName=A&runner=gog" \\ $(x) `y`;\nz' \
    "$(get '.[6].launchOptions')"
r=$'\xef\xbf\xbd'
eq "invalid UTF-8 in the options" "a${r}b${r}c$r" "$(get '.[7].launchOptions')"

# Types Steam's format knows but this file does not use are passed over.
typed() {
    vmap 0
    printf '\3float\0abcd\4pointer\0abcd\6color\0abcd\7uint64\0abcdefgh\12int64\0abcdefgh'
    vint appid 11
    vstr AppName 'Typed'
    vend
}
document typed >"$input"
good "known types"
eq "known types" "11 Typed" "$(get '.[0] | "\(.appid) \(.name)"')"
for type in '\5' '\11' '\13' '\177' '\377'; do
    {
        vmap shortcuts
        vmap 0
        # shellcheck disable=SC2059  # the escape is the point
        printf "${type}key\\0abcdefgh"
        vend
        vend
        vend
    } >"$input"
    bad "type $type" "unknown value type"
done

: >"$input"
bad "empty file" "truncated at byte 0"
printf 'not a shortcuts file\0\n' >"$input"
bad "text file" "unknown value type"
{
    vmap other
    vend
    vend
} >"$input"
bad "no shortcuts map" 'no "shortcuts" map'
{
    document one
    printf 'x'
} >"$input"
bad "trailing data" "data after the end"

# Cut off at every byte.
two() {
    one
    shortcut 5 'Ünïcode' '"e"' 3 1
    typed
}
document two >"$tmp/sample"
size=$(stat -c %s "$tmp/sample")
((size > 300)) || fail "sample too small: $size"
accepted=""
for ((n = 0; n < size; n++)); do
    head -c "$n" "$tmp/sample" >"$input"
    convert
    [[ $status == 1 && ! -s $tmp/out && $err == *"truncated at byte "* ]] ||
        accepted+=" $n($status: $err)"
done
eq "truncated" "" "$accepted"
cp "$tmp/sample" "$input"
good "the whole sample"

# nested N: the document with N maps inside an entry, at depth 2.
nested() {
    local i open="" close=""
    for ((i = 0; i < $1; i++)); do
        open+='\0m\0'
        close+='\10'
    done
    vmap shortcuts
    vmap 0
    printf '%b' "$open$close"
    vend
    vend
    vend
}
nested 30 >"$input"
good "nesting at the limit"
nested 31 >"$input"
bad "nesting over the limit" "nested too deeply"
# 100000 maps that are never closed.
printf '\0m\0' >"$tmp/open"
for _ in {1..17}; do
    cat "$tmp/open" "$tmp/open" >"$tmp/twice"
    mv "$tmp/twice" "$tmp/open"
done
cp "$tmp/open" "$input"
bad "very deep nesting" "nested too deeply"

entries() {
    local i all=""
    for ((i = 0; i < $1; i++)); do
        all+='\0e\0\10'
    done
    printf '%b' "$all"
}
document entries 10000 >"$input"
good "as many entries as allowed"
eq "entry count" 10000 "$(get length)"
document entries 10001 >"$input"
bad "too many entries" "too many entries"

head -c $((16 * 1024 * 1024 + 1)) /dev/zero >"$input"
bad "too large" "larger than 16 MiB"
# A string that never ends, in a file of the largest size allowed.
{
    printf '\1'
    head -c $((16 * 1024 * 1024 - 1)) /dev/zero | tr '\0' x
} >"$input"
bad "endless key" "truncated"

rm -- "$input"
bad "no file" "No such file"
mkdir "$input"
bad "a directory" "shortcuts2json:"

run "$converter"
eq "no argument" 64 "$status"
run "$converter" a b
eq "two arguments" 64 "$status"

if [[ -w /dev/full ]]; then
    document one >"$tmp/sample"
    status=0
    "$converter" "$tmp/sample" >/dev/full 2>"$tmp/err" || status=$?
    eq "cannot write: status" 1 "$status"
fi

finish

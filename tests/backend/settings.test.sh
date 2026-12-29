#!/usr/bin/env bash
# settings.sh: what it takes and refuses, what it keeps, modes, links, two
# writers at once, being killed, and that the key for SteamGridDB shows nowhere.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_sh=$root/backend/settings.sh
export XDG_CONFIG_HOME=$tmp/config
dir=$XDG_CONFIG_HOME/gamesnack
file=$dir/settings.json
key=SeCrEtKeY0123456789abcdef

# set_ JSON [ARGS...]: "set" with that on stdin; sets status, out and err.
set_() {
    local patch=$1
    shift
    status=0
    printf '%s' "$patch" | bash "$settings_sh" --json set "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    out=$(<"$tmp/out")
    err=$(<"$tmp/err")
}

# ok JSON: a change which works; "changed" is in $changed.
ok() {
    set_ "$1"
    eq "set $1: status ($err)" 0 "$status"
    changed=$(jq -r .changed <<<"$out")
}

# refused STATUS KEY JSON: nothing is changed.
refused() {
    local before after
    before=$(state)
    set_ "$3"
    eq "set $3: status" "$1" "$status"
    eq "set $3: answer" "false $1 $2" "$(jq -r '"\(.ok) \(.error.status) \(.error.key)"' <<<"$out")"
    after=$(state)
    eq "set $3: file" "$before" "$after"
}

# The file as it is: content, inode, time and mode.
state() {
    [[ ! -e $file ]] || {
        stat -L -c '%i %y %a' -- "$file"
        cat -- "$file" 2>/dev/null || true
    }
}

# content JQ: of the file.
content() {
    jq -c "$1" "$file"
}

mode_of() {
    stat -c %a -- "$1"
}

no_leftovers() {
    local left
    left=$(find "$tmp" -name '.gamesnack-settings.*' -print)
    [[ -z $left ]] || fail "left behind${1:+ ($1)}: $left"
    eq "temporary files${1:+ ($1)}" "" "$(ls -A "$TMPDIR")"
}

# ------------------------------------------------------------------ a first change

ok '{}'
eq "nothing to change" false "$changed"
[[ ! -e $file ]] || fail "a change of nothing made a file"
ok '{"cardSize": 1.2}'
eq "a first change" true "$changed"
eq "written" '{"cardSize":1.2}' "$(content .)"
eq "modes of a new file and its directory" "700 600" "$(mode_of "$dir") $(mode_of "$file")"
no_leftovers

# ------------------------------------------------------------------ what is kept

printf '{"mine": {"a": [1, 2]}, "output": "HDMI-A-1", "big": 12345678901234567890, "sources": {"gog": false}}\n' >"$file"
chmod 644 "$file"
ok '{"animations": false, "backdrop": 0.25, "autoNavigation": false}'
eq "additions are kept" '{"mine":{"a":[1,2]},"output":"HDMI-A-1","big":12345678901234567890,"sources":{"gog":false},"animations":false,"backdrop":0.25,"autoNavigation":false}' "$(content .)"
eq "tightened" 600 "$(mode_of "$file")"
ok '{"animations": null, "backdrop": null, "autoNavigation": null, "output": null, "onlineArtwork": null}'
eq "removed with null" '{"mine":{"a":[1,2]},"big":12345678901234567890,"sources":{"gog":false}}' "$(content .)"
grep -q 12345678901234567890 "$file" || fail "a number was rounded"

# The entries of the two maps are merged.
ok '{"sources": {"heroic": false, "lutris": false}}'
eq "sources merged" '{"gog":false,"heroic":false,"lutris":false}' "$(content .sources)"
ok '{"sources": {"heroic": true, "lutris": null}}'
eq "true and null remove" '{"gog":false}' "$(content .sources)"
ok '{"sources": {"gog": null}}'
eq "an empty map goes" false "$(content 'has("sources")')"
ok '{"sources": {"heroic": false}}'
ok '{"sources": null}'
eq "all on" false "$(content 'has("sources")')"
ok '{"buttons": {"a": "back", "b": "accept", "lb": ""}}'
eq "a swap" '{"a":"back","b":"accept","lb":""}' "$(content .buttons)"
ok '{"buttons": {"a": "accept", "b": "back"}}'
eq "defaults are not stored" '{"lb":""}' "$(content .buttons)"
ok '{"buttons": {"lb": null, "up": "up"}}'
eq "no differences, no key" false "$(content 'has("buttons")')"
# The key is stored trimmed; "" removes it.
ok "{\"steamGridDbKey\": \"  $key\\n\"}"
eq "trimmed" "\"$key\"" "$(content .steamGridDbKey)"
ok '{"steamGridDbKey": ""}'
eq "removed by \"\"" false "$(content 'has("steamGridDbKey")')"
ok "{\"steamGridDbKey\": \"$key\"}"
ok '{"steamGridDbKey": null}'
eq "removed by null" false "$(content 'has("steamGridDbKey")')"

# ------------------------------------------------------------------ no write without a change

ok '{"cardSize": 1.1, "output": "DP-1"}'
before=$(state)
chmod 640 "$file"
before=$(state)
for patch in '{}' '{"cardSize": 1.1}' '{"output": "DP-1", "backdrop": null}' '{"sources": {"steam": true}}' \
    '{"buttons": {"a": "accept"}}' '{"steamGridDbKey": ""}'; do
    ok "$patch"
    eq "$patch: changed" false "$changed"
    eq "$patch: file" "$before" "$(state)"
done
chmod 600 "$file"

# ------------------------------------------------------------------ what is refused

for patch in '{"output": ""}' '{"output": 1}'; do
    refused 65 output "$patch"
done
for name in autoNavigation onlineArtwork animations; do
    refused 65 "$name" "{\"$name\": \"yes\"}"
    refused 65 "$name" "{\"$name\": 1}"
    ok "{\"$name\": true}"
    ok "{\"$name\": false}"
done
for name in cardSize selectedSize; do
    for value in 0.69 1.51 0 -1 '"1"' 1e999 true '[1]'; do
        refused 65 "$name" "{\"$name\": $value}"
    done
    has "what it must be" "$err" "$name must be a number from 0.7 to 1.5"
    for value in 0.7 1 1.5; do
        ok "{\"$name\": $value}"
        eq "$name $value" "$value" "$(content ".$name")"
    done
done
ok '{"selectedSize": null}'
eq "selectedSize removed with null" false "$(content 'has("selectedSize")')"
for value in -0.1 2.1 '"0"' true '[]'; do
    refused 65 outline "{\"outline\": $value}"
done
has "what it must be" "$err" "outline must be a number from 0 to 2"
for value in 0 0.1 1 2; do
    ok "{\"outline\": $value}"
    eq "outline $value" "$value" "$(content .outline)"
done
ok '{"outline": null}'
eq "outline removed with null" false "$(content 'has("outline")')"
for value in '"pulse"' '"breathe"' '"Circle"' '""' 1 true '[]'; do
    refused 65 light "{\"light\": $value}"
done
has "what it must be" "$err" "light must be circle, glow or still"
for value in glow still circle; do
    ok "{\"light\": \"$value\"}"
    eq "light $value" "\"$value\"" "$(content .light)"
done
ok '{"light": null}'
eq "light removed with null" false "$(content 'has("light")')"
# What older versions have written is read as "glow", and is no error: the next
# change writes it so.
for value in pulse breathe; do
    printf '{"light":"%s","cardSize":1.2}\n' "$value" >"$file"
    ok '{}'
    eq "$value: a change of nothing writes nothing" "false \"$value\"" "$changed $(content .light)"
    ok '{"outline": 0.5}'
    eq "$value: read as glow" '"glow"' "$(content .light)"
done
ok '{"light": null, "outline": null}'
for value in '"neon"' '"DMS"' '""' 1 true '[]'; do
    refused 65 design "{\"design\": $value}"
done
has "what it must be" "$err" "design must be dms, classic or modern"
for value in '"left"' '"Top"' '""' 0 -1 true '[]'; do
    refused 65 cardPosition "{\"cardPosition\": $value}"
done
has "what it must be" "$err" "cardPosition must be bottom or top"
for value in top bottom; do
    ok "{\"cardPosition\": \"$value\"}"
    eq "cardPosition $value" "\"$value\"" "$(content .cardPosition)"
done
ok '{"cardPosition": null}'
eq "cardPosition removed with null" false "$(content 'has("cardPosition")')"
for value in dms modern classic; do
    ok "{\"design\": \"$value\"}"
    eq "design $value" "\"$value\"" "$(content .design)"
done
ok '{"design": null}'
eq "design removed with null" false "$(content 'has("design")')"
for value in -0.1 1.01 '"0"' false '{}'; do
    refused 65 backdrop "{\"backdrop\": $value}"
done
for value in 0 0.5 1; do
    ok "{\"backdrop\": $value}"
done
for value in 5 '"two words"' '"a\"b"' '"a\nb"' "\"$(printf 'x%.0s' {1..201})\"" true '{}'; do
    refused 65 steamGridDbKey "{\"steamGridDbKey\": $value}"
done
for value in '[]' '"heroic"' '{"heroic": "off"}' '{"Heroic": false}' '{"a b": false}' '{"": false}' false; do
    refused 65 sources "{\"sources\": $value}"
done
for value in '{"z": "accept"}' '{"a": "fly"}' '{"a": 1}' '{"up": "down"}' '{"left": ""}' '{"z": null}' '[]' '"a"'; do
    refused 65 buttons "{\"buttons\": $value}"
done
# Nothing to start or leave with, or no way back to the settings.
refused 65 buttons '{"buttons": {"a": "details"}}'
has "which is missing" "$err" "no button would be left for accept"
refused 65 buttons '{"buttons": {"b": "", "x": "accept"}}'
refused 65 buttons '{"buttons": {"a": "", "b": ""}}'
has "both missing" "$err" "accept and back"
refused 65 buttons '{"buttons": {"start": ""}}'
ok '{"buttons": {"a": "details", "x": "accept", "start": "", "back": "settings"}}'
ok '{"buttons": null}'
# A change made of two which are only valid together.
ok '{"buttons": {"a": "back", "b": "accept"}}'
refused 65 buttons '{"buttons": {"a": null}}'
ok '{"buttons": null}'

refused 65 "" '{"cardsize": 1}'
refused 65 "" '{"__proto__": 1}'
refused 65 "" '{"mine": null}'
# One bad value, and nothing of the change happens.
refused 65 cardSize '{"backdrop": 0, "cardSize": 9, "output": "eDP-1"}'
for patch in '' 'null' '[]' '"x"' '{"cardSize": 1' '{} {}' "{\"steamGridDbKey\": \"$key\","; do
    refused 65 "" "$patch"
    [[ $out$err != *"$key"* ]] || fail "the key in an error message"
done
refused 65 "" "{\"output\": \"$(head -c 70000 /dev/zero | tr '\0' a)\"}"
# No message holds a value.
refused 65 steamGridDbKey "{\"steamGridDbKey\": \"$key is not one\"}"
[[ $out$err != *"$key"* ]] || fail "the key in an error message"

# ------------------------------------------------------------------ what is stored but not valid

printf '{"cardSize": 7, "buttons": {"a": "fly"}, "sources": {"heroic": "no", "steam": false}}\n' >"$file"
ok '{"backdrop": 0.5}'
eq "bad values of other keys are kept" '{"cardSize":7,"buttons":{"a":"fly"},"sources":{"heroic":"no","steam":false},"backdrop":0.5}' "$(content .)"
# A change of such a key starts over, or it would have no effect.
ok '{"buttons": {"lb": ""}, "sources": {"lutris": false}}'
eq "started over" '{"lb":""} {"lutris":false}' "$(content .buttons) $(content .sources)"

# ------------------------------------------------------------------ a file which is not valid

rm -f -- "$file"*
for bad in '{"output": "DP-1",}' '["x"]' '{} {}' "{\"steamGridDbKey\": \"$key\""; do
    printf '%s\n' "$bad" >"$file"
    chmod 644 "$file"
    set_ '{"cardSize": 1}'
    eq "invalid ($bad): status" 78 "$status"
    has "invalid: message" "$err" "$file is not valid. Nothing was changed. A copy is in $file.corrupt-"
    [[ $out$err != *"$key"* ]] || fail "the key in the message about an invalid file"
    eq "invalid: not overwritten" "$bad" "$(<"$file")"
done
copies=("$file".corrupt-*)
eq "a copy of each" 4 "${#copies[@]}"
for copy in "${copies[@]}"; do
    eq "a private copy" 600 "$(mode_of "$copy")"
done
set_ '{"cardSize": 1}'
copies=("$file".corrupt-*)
eq "no second copy of the same" 4 "${#copies[@]}"
rm -f -- "$file".corrupt-*
# An empty file holds nothing to lose.
printf '\n' >"$file"
ok '{"cardSize": 1.3}'
eq "over an empty file" '{"cardSize":1.3}' "$(content .)"

# ------------------------------------------------------------------ cannot be written

chmod 400 "$file"
refused 1 "" '{"cardSize": 1}'
has "read-only" "$err" "$file is read-only, nothing was changed"
ok '{"cardSize": 1.3}'
eq "nothing to change on a read-only file" false "$changed"
run bash "$settings_sh" --json check
eq "check: read-only" "false $file is read-only" "$(jq -r '"\(.writable) \(.reason)"' <<<"$out")"
chmod 000 "$file"
refused 1 "" '{"cardSize": 1}'
has "unreadable" "$err" "cannot read $file"
chmod 600 "$file"
chmod 500 "$dir"
refused 1 "" '{"cardSize": 1}'
has "read-only directory" "$err" "cannot write in $dir, nothing was changed"
run bash "$settings_sh" --json check
eq "check: read-only directory" false "$(jq -r .writable <<<"$out")"
chmod 700 "$dir"
run bash "$settings_sh" --json check
eq "check: fine" '0 true ""' "$status $(jq -c '.writable, .reason' <<<"$out" | paste -sd' ')"
printf 'x' >"$file"
run bash "$settings_sh" --json check
eq "check: not valid" "false $file is not valid" "$(jq -r '"\(.writable) \(.reason)"' <<<"$out")"
rm -rf -- "${XDG_CONFIG_HOME:?}"
run bash "$settings_sh" --json check
eq "check: nothing there yet" true "$(jq -r .writable <<<"$out")"
[[ ! -e $XDG_CONFIG_HOME ]] || fail "check made a directory"

# ------------------------------------------------------------------ links

mkdir -p "$dir" "$tmp/dotfiles"
printf '{"output": "DP-1"}\n' >"$tmp/dotfiles/gs.json"
chmod 644 "$tmp/dotfiles/gs.json"
ln -s ../../dotfiles/gs.json "$file"
ok '{"cardSize": 1.2}'
[[ -L $file ]] || fail "the link was replaced"
eq "written through the link" '{"output":"DP-1","cardSize":1.2}' "$(jq -c . "$tmp/dotfiles/gs.json")"
eq "the target's mode" 600 "$(mode_of "$tmp/dotfiles/gs.json")"
eq "nothing else beside the target" gs.json "$(ls -A "$tmp/dotfiles")"
# As NixOS leaves it: a link to a file which cannot be written.
chmod 444 "$tmp/dotfiles/gs.json"
chmod 555 "$tmp/dotfiles"
refused 1 "" '{"cardSize": 1}'
has "a read-only target" "$err" "gs.json is read-only, nothing was changed"
[[ -L $file ]] || fail "the link was replaced"
chmod 755 "$tmp/dotfiles"
chmod 600 "$tmp/dotfiles/gs.json"
# A link whose target is not there yet, and one which leads nowhere.
rm "$tmp/dotfiles/gs.json"
ok '{"cardSize": 1.1}'
eq "the target is made" '{"cardSize":1.1}' "$(jq -c . "$tmp/dotfiles/gs.json")"
[[ -L $file ]] || fail "the link was replaced"
ln -sfn "$tmp/nowhere/at/all.json" "$file"
set_ '{"cardSize": 1}'
eq "a link into nothing" 1 "$status"
[[ -L $file && ! -e $tmp/nowhere ]] || fail "something was made for a link into nothing"
rm -rf -- "${XDG_CONFIG_HOME:?}" "${tmp:?}/dotfiles"

# ------------------------------------------------------------------ two writers at once

pids=()
for i in {1..12}; do
    printf '{"sources": {"s%d": false}}' "$i" | bash "$settings_sh" set >/dev/null 2>"$tmp/w$i" &
    pids+=($!)
done
for patch in '{"cardSize": 1.2}' '{"backdrop": 0.5}' '{"animations": false}' '{"output": "DP-9"}'; do
    printf '%s' "$patch" | bash "$settings_sh" set >/dev/null 2>&1 &
    pids+=($!)
done
for pid in "${pids[@]}"; do
    wait "$pid" || fail "a concurrent change failed: $(cat "$tmp"/w*)"
done
eq "none lost" '[12,1.2,0.5,false,"DP-9"]' \
    "$(content '[(.sources | length), .cardSize, .backdrop, .animations, .output]')"
no_leftovers "after concurrent writers"

exec 8<"$dir"
flock 8
export GAMESNACK_LOCK_WAIT=0.2
refused 75 "" '{"cardSize": 1}'
has "locked" "$err" "another change is still running"
unset GAMESNACK_LOCK_WAIT
exec 8<&-

# ------------------------------------------------------------------ killed at any point

# Each of these stands in for a tool, and can kill the script before or after it
# has done its work. All note their arguments, as "ps" would show them.
mkdir "$tmp/bin"
for tool in jq head mkdir flock rm sync mktemp mv cmp cp stat readlink; do
    cat >"$tmp/bin/$tool" <<EOF
#!/usr/bin/env bash
printf '%s ' "$tool" "\$@" >>"$tmp/argv"
echo >>"$tmp/argv"
victim=\$PPID
# In a pipeline or a \$(...) the parent is a subshell of the script.
while [[ -r /proc/\$victim/stat ]] && read -r _ _ _ above _ </proc/\$victim/stat &&
    [[ \$(tr '\0' ' ' </proc/\$above/cmdline) == *settings.sh* ]]; do
    victim=\$above
done
[[ \${KILL_BEFORE-} != "$tool" ]] || kill -KILL "\$victim"
$(command -v "$tool") "\$@"
status=\$?
[[ \${KILL_AFTER-} != "$tool" ]] || kill -KILL "\$victim"
exit "\$status"
EOF
    chmod +x "$tmp/bin/$tool"
done

rm -rf -- "${XDG_CONFIG_HOME:?}"
ok "{\"steamGridDbKey\": \"$key\", \"cardSize\": 1}"
old=$(jq -cS . "$file")
new=$(jq -cS '.cardSize = 1.2' "$file")
for point in BEFORE AFTER; do
    for tool in head jq mkdir flock rm sync mktemp mv; do
        jq -n --arg key "$key" '{steamGridDbKey: $key, cardSize: 1}' >"$file"
        status=0
        # In a subshell, or bash reports the killed job.
        (printf '{"cardSize": 1.2}' |
            env "KILL_$point=$tool" PATH="$tmp/bin:$PATH" bash "$settings_sh" set >"$tmp/out") 2>/dev/null || status=$?
        ((status != 0)) || fail "not killed ${point,,} $tool"
        now=$(jq -cS . "$file" 2>/dev/null) || fail "half a file, killed ${point,,} $tool"
        [[ $now == "$old" || $now == "$new" ]] || fail "killed ${point,,} $tool: $now"
        eq "mode, killed ${point,,} $tool" 600 "$(mode_of "$file")"
        # What is left is private, and the next change removes it.
        eq "others can read nothing, killed ${point,,} $tool" "" \
            "$(find "$XDG_CONFIG_HOME" "$TMPDIR" -type f -perm /077)"
        ok '{"backdrop": 0.5}'
        no_leftovers "after being killed ${point,,} $tool"
    done
done

# And at whatever moment the clock picks.
for delay in 0 0.002 0.005 0.008 0.01 0.013 0.016 0.02 0.025 0.03 0.04 0.05 0.07; do
    jq -n --arg key "$key" '{steamGridDbKey: $key, cardSize: 1}' >"$file"
    printf '{"cardSize": 1.2}' | bash "$settings_sh" set >/dev/null 2>&1 &
    pid=$!
    sleep "$delay"
    kill -KILL "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    now=$(jq -cS . "$file" 2>/dev/null) || fail "half a file, killed after $delay s"
    [[ $now == "$old" || $now == "$new" ]] || fail "killed after $delay s: $now"
done
ok '{"backdrop": 0.5}'
no_leftovers "after being killed"

# Stopped by TERM, as when GameSnack ends: nothing is left at all.
jq -n '{cardSize: 1}' >"$file"
printf '{"cardSize": 1.2}' | env PATH="$tmp/bin:$PATH" bash -c '
    sync() { kill -TERM $$; }
    export -f sync
    exec bash "$0" set' "$settings_sh" >/dev/null 2>&1 && fail "TERM did not end it"
eq "after TERM" '{"cardSize":1}' "$(content .)"
no_leftovers "after TERM"

# ------------------------------------------------------------------ the key shows nowhere

rm -rf -- "${XDG_CONFIG_HOME:?}" "${tmp:?}/argv"
seen=""
# traced PATCH: with every tool noting its arguments, and tracing asked for.
traced() {
    local status=0
    printf '%s' "$1" | env SHELLOPTS=xtrace PATH="$tmp/bin:$PATH" bash -x "$settings_sh" --json set \
        >"$tmp/out" 2>"$tmp/err" || status=$?
    # The line which switches tracing off is all of it.
    seen+=$(<"$tmp/out")$(<"$tmp/err")
}
traced "{\"steamGridDbKey\": \"$key\"}"
eq "stored" "\"$key\"" "$(content .steamGridDbKey)"
traced '{"cardSize": 1.1}'
traced "{\"steamGridDbKey\": \"$key-2\", \"cardSize\": 9}"
traced "{\"steamGridDbKey\": \"$key-3\", \"nonsense\": 1}"
traced "{\"steamGridDbKey\": \"$key-4\""
chmod 400 "$file"
traced "{\"steamGridDbKey\": \"$key-5\"}"
chmod 600 "$file"
run bash "$settings_sh" set "{\"steamGridDbKey\": \"$key-6\"}"
eq "a change as an argument" 64 "$status"
seen+=$out$err
run bash "$settings_sh" "$key-7"
seen+=$out$err
run bash "$settings_sh" --json "--$key-8"
seen+=$out$err
[[ -s $tmp/argv ]] || fail "no tool noted its arguments"
[[ $seen != *"$key"* ]] || fail "the key in the output: $seen"
! grep -qF "$key" "$tmp/argv" || fail "the key in an argument list: $(grep -F "$key" "$tmp/argv")"
left=$(grep -rlF "$key" "$tmp" | grep -vxF -e "$file" -e "$tmp/out" -e "$tmp/err" || true)
eq "files which hold the key" "" "$left"

# ------------------------------------------------------------------ defaults and usage

run bash "$settings_sh" --json defaults
eq "defaults: status" 0 "$status"
eq "defaults" '["DP-2",true,true,"","dms",1,0.5,true,{},"accept","back"]' \
    "$(jq -c '.defaults | [.output, .autoNavigation, .onlineArtwork, .steamGridDbKey, .design, .cardSize, .backdrop,
        .animations, .sources, .buttons.a, .buttons.b]' <<<"$out")"
eq "designs" '["dms","classic","modern"]' "$(jq -c .designs <<<"$out")"
eq "lights" '["circle","glow","still"]' "$(jq -c .lights <<<"$out")"
eq "new defaults" '[null,1,"bottom","circle"]' "$(jq -c '.defaults | [.selectedSize, .outline, .cardPosition, .light]' <<<"$out")"
eq "positions" '["bottom","top"]' "$(jq -c .positions <<<"$out")"
eq "ranges" '{"cardSize":[0.7,1.5],"selectedSize":[0.7,1.5],"outline":[0,2],"backdrop":[0,1]}' \
    "$(jq -c .ranges <<<"$out")"
run bash "$settings_sh"
eq "no command" 64 "$status"
run bash "$settings_sh" set check
eq "two commands" 64 "$status"
run bash "$settings_sh" --help
eq "help" 0 "$status"

finish

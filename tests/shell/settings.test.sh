#!/usr/bin/env bash
# The settings in the running shell, inside a nested niri: each one changed and
# back, by the page's change() and by hand, bad values, many quick changes, a
# writer which fails, and a file which comes and goes. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype"
enter_nested "$@"

export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
key=SeCrEtKeY0123456789abcdef

# Stands in for settings.sh: notes how it was called, then does what the mode
# says.
export FAKE_DIR=$work/fake REAL_SETTINGS=$root/backend/settings.sh
export GAMESNACK_SETTINGS_SCRIPT=$work/settings.sh
mkdir "$FAKE_DIR"
calls=$FAKE_DIR/calls
: >"$calls"
cat >"$GAMESNACK_SETTINGS_SCRIPT" <<'EOF'
printf '%s\n' "${@: -1}" >>"$FAKE_DIR/calls"
# As "ps" shows this run.
{ tr '\0' ' ' <"/proc/$$/cmdline"; echo; } >>"$FAKE_DIR/cmdlines"
mode=$(<"$FAKE_DIR/mode")
[[ ${@: -1} == set ]] || mode=real
case $mode in
    real) exec bash "$REAL_SETTINGS" "$@" ;;
    held)
        # Until the test lets it go, and not for ever.
        for _ in {1..500}; do
            [[ ! -e $FAKE_DIR/go ]] || break
            sleep 0.02
        done
        exec bash "$REAL_SETTINGS" "$@"
        ;;
    refuse)
        cat >/dev/null
        echo '{"ok":false,"warnings":[],"error":{"status":1,"message":"the disk is made of cheese","key":""}}'
        exit 1
        ;;
    crash)
        cat >/dev/null
        kill -KILL $$
        ;;
    garbage)
        cat >/dev/null
        echo "no JSON at all"
        ;;
esac
EOF

# writer MODE: of the writes from now on.
writer() {
    printf '%s' "$1" >"$FAKE_DIR/mode"
}
writer real

writes() {
    grep -cx set "$calls" || true
}

# A pad which presses what is written into a fifo.
mkfifo "$FAKE_DIR/pad.fifo"
exec 8<>"$FAKE_DIR/pad.fifo"
export GAMESNACK_PAD=$work/pad
cat >"$GAMESNACK_PAD" <<'EOF'
#!/usr/bin/env bash
exec 3<>"$FAKE_DIR/pad.fifo"
while IFS= read -r -t 0.05 -u 3 _; do :; done
echo "connected 1"
echo ready
while IFS= read -r -u 3 line; do printf '%s\n' "$line"; done
EOF
chmod +x "$GAMESNACK_PAD"

game() {
    jq -nc --arg id "$1" --arg title "$2" --argjson last "$3" \
        '{id: $id, source: ($id | split(":")[0]), title: $title, lastPlayed: $last, playtimeMin: 0,
          cover: "", hero: "", logo: "", launch: ["true"]}'
}
# Two launchers, whose games the scanner finds.
unset GAMESNACK_NO_SCAN
export FAKE_GAMES=$FAKE_DIR
{
    game alpha:1 "Anchor" 900
    game alpha:2 "Boulder" 800
} | jq -s . >"$FAKE_DIR/alpha.json"
game beta:1 "Cobalt" 700 | jq -s . >"$FAKE_DIR/beta.json"
for name in alpha beta; do
    printf 'echo %s >>"$FAKE_GAMES/runs"\ncat "$FAKE_GAMES/%s.json"\n' "$name" "$name" \
        >"$GAMESNACK_ADAPTERS_DIR/$name.sh"
done
: >"$FAKE_DIR/runs"

s() {
    qs ipc --path "$root/shell" call gamesnack-settings "$@"
}

# got JQ-FILTER: of the settings in effect.
got() {
    local reply
    reply=$(s get 2>/dev/null) && jq -e "$1" <<<"$(grep -m1 '^[{[]' <<<"$reply")" >/dev/null
}

expect_got() {
    local deadline=$((SECONDS + 10))
    until got "$2"; do
        ((SECONDS < deadline)) || die "$1: $(s get)"
        sleep 0.02
    done
}

report() {
    debug report | grep -m1 '^{'
}

shows() {
    local reply
    reply=$(report 2>/dev/null) && jq -e "$1" <<<"$reply" >/dev/null
}

expect_shown() {
    local deadline=$((SECONDS + 10))
    until shows "$2"; do
        ((SECONDS < deadline)) || die "$1: $(report)"
        sleep 0.02
    done
}

stat_of() {
    s get | grep -m1 '^{' | jq "$1"
}

# change PATCH...: as the page does, then waits until it is saved.
change() {
    local before reply
    before=$(stat_of .saved)
    reply=$(s change "{\"patches\": [$(paste -sd, <(printf '%s\n' "$@"))]}")
    [[ $reply == *true* && $reply != *false* ]] || die "change $*: $reply $(s get)"
    expect_got "saving $*" ".saved > $before and (.busy | not) and .error == \"\""
}

# failing PATCH: it is not saved; the error is in $error.
failing() {
    local before
    before=$(stat_of .failed)
    s change "$1" >/dev/null
    expect_got "the failure of $1" ".failed > $before and (.busy | not)"
    error=$(s get | grep -m1 '^{' | jq -r .error)
}

in_file() {
    jq -e "$1" "$settings" >/dev/null || die "not in the file: $1: $(cat "$settings")"
}

# by_hand JSON: the file, written beside its place and renamed into it.
by_hand() {
    printf '%s\n' "$1" >"$settings.tmp"
    mv "$settings.tmp" "$settings"
}

printf '{"output":"winit","autoNavigation":false,"mine":[1,2]}\n' >"$settings"
start
wait_for "the surface" surface_up
wait_for "the games" status_is '.games == 3'
expect_got "the defaults" '.output == "winit" and (.autoNavigation | not) and .onlineArtwork and .cardSize == 1
    and .backdrop == 0.5 and .animations and .design == "dms" and .theme.design == "dms" and .sources == {} and (.hasArtworkKey | not) and .ignored == []
    and .selectedSize == 1 and (.selectedSizeSet | not) and .cardPosition == "bottom" and (.theme.turned | not) and .light == "circle"
    and .theme.selectedSize == 1 and .theme.light == "circle" and .theme.awake and .outline == 1 and .theme.outline == 1
    and .fileError == "" and .writable and (.busy | not) and .error == ""
    and .buttons.a == "accept" and .pad == .buttons and .theme.move == 170
    and (.outputs | length == 1 and .[0].name == "winit" and (.[0] | has("model")))'
# The same rules on both sides.
[[ $(s rules | grep -m1 '^{' | jq -Sc .) == "$(bash "$REAL_SETTINGS" --json defaults |
    jq -Sc '{defaults, designs, lights, positions, ranges, actions, fixed, required}')" ]] ||
    die "the shell and settings.sh disagree: $(s rules) $(bash "$REAL_SETTINGS" --json defaults)"

# ------------------------------------------------------------------ each one, and back

# The size of the covers.
plain=$(report | jq '.cards[-1].hit.w')
change '{"cardSize": 1.3}'
in_file '.cardSize == 1.3 and .mine == [1,2]'
expect_shown "larger covers" ".cards[-1].hit.w > $plain * 1.2"
change '{"cardSize": 0.8}'
expect_shown "smaller covers" ".cards[-1].hit.w < $plain * 0.85"
change '{"cardSize": null}'
expect_shown "as before" ".cards[-1].hit.w == $plain"
in_file 'has("cardSize") | not'
# The selected cover follows that size until it has one of its own.
chosen=$(report | jq '.selected as $s | .cards[] | select(.index == $s) | .hit.w')
own='.selected as $s | .cards[] | select(.index == $s) | .hit.w'
change '{"cardSize": 0.8}'
expect_got "it follows" '.selectedSize == 0.8 and (.selectedSizeSet | not)'
expect_shown "it follows on screen" "($own) < $chosen * 0.85"
change '{"selectedSize": 1.2}'
expect_got "its own" '.selectedSize == 1.2 and .selectedSizeSet and .cardSize == 0.8 and .theme.selectedSize == 1.2'
expect_shown "larger alone" "($own) > $chosen * 1.1 and .cards[-1].hit.w < $plain * 0.85"
in_file '.selectedSize == 1.2'
change '{"selectedSize": null, "cardSize": null}'
expect_got "it follows again" '.selectedSize == 1 and (.selectedSizeSet | not)'
expect_shown "as before again" "($own) == $chosen and .cards[-1].hit.w == $plain"
in_file 'has("selectedSize") | not'

# The ring round the selected cover.
change '{"outline": 0}'
expect_got "no outline" '.outline == 0 and .theme.outline == 0'
in_file '.outline == 0'
change '{"outline": null}'
expect_got "the usual outline" '.outline == 1 and .theme.outline == 1'
in_file 'has("outline") | not'

# Where the covers are.
usual=$(report | jq '[.cards[].hit.y] | min')
change '{"cardPosition": "top"}'
expect_got "on top" '.cardPosition == "top" and .theme.turned'
expect_shown "the covers on top" "([.cards[].hit.y] | min) < $usual / 2"
in_file '.cardPosition == "top"'
change '{"cardPosition": null}'
expect_got "below" '.cardPosition == "bottom" and (.theme.turned | not)'
expect_shown "where they were" "([.cards[].hit.y] | min) == $usual"
in_file 'has("cardPosition") | not'

# The light of "modern".
change '{"light": "breathe"}'
expect_got "the light" '.light == "breathe" and .theme.light == "breathe"'
change '{"light": null}'
expect_got "the usual light" '.light == "circle"'
in_file 'has("light") | not'

# The backdrop: without it there is no art, here the gradient of a game without.
expect_shown "art" '.art == "gradient"'
change '{"backdrop": 0}'
expect_shown "no art" '.art == ""'
expect_got "theme" '.theme.backdrop == 0'
change '{"backdrop": 0.75}'
expect_shown "art again" '.art == "gradient"'
change '{"backdrop": null}'
expect_got "the default" '.backdrop == 0.5 and .theme.backdrop == 0.5'

change '{"animations": false}'
expect_got "no animations" '(.animations | not) and (.theme.animations | not) and .theme.move == 0'
# The art still changes.
debug select 1 >/dev/null
expect_shown "another game" '.shown == .selectedId and .art == "gradient"'
change '{"animations": true}'
expect_got "animations" '.theme.move == 170'

# The output: the surface moves, here away and back.
change '{"output": "no-such-output"}'
wait_for "no surface" no_surface
status_is '.output == "no-such-output" and (.visible | not)' || die "another output: status"
change '{"output": "winit"}'
wait_for "the surface" surface_up

change '{"autoNavigation": true}'
wait_for "automatic mode" status_is '.nav'
change '{"autoNavigation": false}'
wait_for "no mode" status_is '.nav | not'
logged "nav off: setting" || die "not ended by the setting"

# The launchers. The games of one which is off are gone; what the user marked
# comes back with them.
debug toggleFavorite beta:1 >/dev/null
debug setHidden alpha:2 true >/dev/null
debug toggleFavorite alpha:2 >/dev/null
marks='[.favorites, .hidden] == [["beta:1","alpha:2"], ["alpha:2"]]'
marked() {
    jq -e "$marks" "$state" >/dev/null
}
wait_for "the marks" marked
: >"$FAKE_DIR/runs"
change '{"sources": {"beta": false}}'
wait_for "beta gone" status_is '.games == 1'
expect_got "off" '.sources == {beta: false}'
[[ $(<"$FAKE_DIR/runs") == alpha ]] || die "ran: $(<"$FAKE_DIR/runs")"
marked || die "the marks are gone: $(cat "$state")"
change '{"sources": {"alpha": false}}'
wait_for "all gone" status_is '.games == 0'
expect_shown "an empty library" '.empty and .count == 0'
marked || die "the marks are gone: $(cat "$state")"
change '{"sources": {"alpha": true, "beta": true}}'
wait_for "all back" status_is '.games == 2'
expect_view "with their marks" '.favorites == ["beta:1","alpha:2"] and .hidden == ["alpha:2"]
    and (.ids | sort) == ["alpha:1","beta:1"]'

# A change of the file by hand starts a scan as well; one which leaves the
# launchers as they are does not.
by_hand '{"output":"winit","autoNavigation":false,"sources":{"beta":false}}'
wait_for "beta gone" status_is '.games == 1'
: >"$FAKE_DIR/runs"
change '{"cardSize": 1.1}'
change '{"sources": {"gamma": true}}'
sleep 1
[[ ! -s $FAKE_DIR/runs ]] || die "a scan for nothing"

# A file which cannot be used never empties the library.
by_hand '{"sources": {"alpha": false, "beta": false}'
wait_for "the complaint" logged "$settings is not valid JSON, using defaults"
expect_got "everything on" '.sources == {} and .fileError == "is not valid JSON"'
# "output" is the default now, so nothing is shown; the scan runs all the same.
library=$XDG_CACHE_HOME/gamesnack/library.json
both_back() {
    (($(jq length "$library") == 3))
}
wait_for "every game" both_back
failing '{"cardSize": 1.2}'
[[ $error == *"is not valid. Nothing was changed. A copy is in"* ]] || die "over an invalid file: $error"
expect_got "not writable" '(.writable | not) and (.writeProblem | test("is not valid"))'
rm -f -- "$settings".corrupt-*
by_hand '{"output":"winit","autoNavigation":false}'
wait_for "the surface" surface_up
expect_got "writable again" '.writable and .writeProblem == "" and .fileError == ""'
# One of the three is hidden.
wait_for "the games" status_is '.games == 2'

# ------------------------------------------------------------------ the pad's buttons

press_pad() {
    printf 'press %s\nrelease %s\n' "$1" "$1" >&8
}
favorites_are() {
    expect_view "favorites $1" ".favorites == $1"
}
debug toggleFavorite beta:1 >/dev/null
debug setHidden alpha:2 false >/dev/null
debug toggleFavorite alpha:2 >/dev/null
favorites_are '[]'
debug setCategory all >/dev/null
debug select 0 >/dev/null
nav_on
listening() {
    local reply
    reply=$(debug pad 2>/dev/null) && jq -e '.ready and .mayAct' <<<"$(grep -m1 '^{' <<<"$reply")" >/dev/null
}
wait_for "the pad" listening
change '{"buttons": {"lb": "favorite"}}'
expect_got "the map" '.buttons.lb == "favorite" and .pad.lb == "favorite"'
press_pad lb
favorites_are '["alpha:1"]'
# Its old button does nothing when it is told so.
change '{"buttons": {"y": ""}}'
press_pad y
sleep 0.3
favorites_are '["alpha:1"]'
change '{"buttons": null}'
expect_got "the defaults" '.buttons.lb == "previousCategory" and .pad.y == "favorite"'
press_pad y
favorites_are '[]'
press_pad rb
expect_view "a category on" '.category != "all"'
# A and B swapped: B plays, A leaves.
debug setCategory all >/dev/null
change '{"buttons": {"a": "back", "b": "accept"}}'
failing '{"buttons": {"a": "details"}}'
[[ $error == "no button would be left for back" ]] || die "no way back: $error"
expect_got "still swapped" '.pad.a == "back" and .pad.b == "accept"'
press_pad a
nav_ended escape
change '{"buttons": null}'

# ------------------------------------------------------------------ bad values

: >"$log"
bad='{"output":"winit","autoNavigation":"perhaps","onlineArtwork":"never","cardSize":"HUGE-VALUE",'
bad+='"selectedSize":1.6,"outline":2.5,"light":"DISCO-VALUE","cardPosition":"UP-VALUE","backdrop":0.4,"animations":false,"sources":{"beta":false},"buttons":{"a":"FLY-VALUE"},'
bad+='"steamGridDbKey":"'$key' with spaces"}'
by_hand "$bad"
# The good ones count.
expect_got "one bad value costs itself" '.output == "winit" and .autoNavigation and (.onlineArtwork | not)
    and .cardSize == 1 and .selectedSize == 1 and .outline == 1 and .cardPosition == "bottom" and .light == "circle" and .backdrop == 0.4 and (.animations | not) and .sources == {beta: false}
    and .buttons.a == "accept" and (.hasArtworkKey | not) and .fileError == ""
    and .ignored == ["autoNavigation","onlineArtwork","steamGridDbKey","cardSize","selectedSize","outline","cardPosition",
        "light","buttons"]'
wait_for "automatic mode, the default" status_is '.nav'
for name in autoNavigation onlineArtwork cardSize selectedSize outline cardPosition light buttons steamGridDbKey; do
    (($(lines "$log" "has an invalid \"$name\"") == 1)) || die "expected one line about $name"
done
(($(lines "$log" "gamesnack: settings: ") == 9)) || die "other lines about the settings"
! grep -qE "HUGE-VALUE|FLY-VALUE|DISCO-VALUE|UP-VALUE|$key|perhaps|never" "$log" || die "a value in the log"
# The same file again, and a new one with one of them put right.
by_hand "$bad "
sleep 0.5
(($(lines "$log" "has an invalid") == 9)) || die "said again"
change '{"cardSize": 1.2, "autoNavigation": false, "selectedSize": null, "outline": null, "cardPosition": null, "light": null}'
expect_got "put right" '.cardSize == 1.2 and .ignored == ["onlineArtwork","steamGridDbKey","buttons"]'
change '{"buttons": {"x": "details"}, "onlineArtwork": null, "steamGridDbKey": null}'
expect_got "all right" '.ignored == []'
by_hand '{"output":"","autoNavigation":false,"cardSize":1.1}'
expect_got "a bad output" '.output == "DP-2" and .cardSize == 1.1 and (.autoNavigation | not) and .ignored == ["output"]'
by_hand '{"output":"winit","autoNavigation":false}'
wait_for "the surface" surface_up

# ------------------------------------------------------------------ many quick changes

# A slider: all of them one write, or nearly.
before=$(writes)
patches=()
for i in {1..30}; do
    patches+=("{\"cardSize\": $(jq -n "0.8 + $i * 0.01")}")
done
change "${patches[@]}" '{"sources": {"beta": false}}' '{"sources": {"alpha": false}}' '{"backdrop": 0.6}' \
    '{"sources": {"alpha": true}}'
(($(writes) - before == 1)) || die "$(($(writes) - before)) writes"
in_file '.cardSize == 1.1 and .backdrop == 0.6 and .sources == {beta: false}'
expect_got "the last value" '.cardSize > 1.09 and .cardSize < 1.11'
# Removing all of a map and then adding to it takes two.
before=$(writes)
change '{"sources": null}' '{"sources": {"alpha": false}}'
in_file '.sources == {alpha: false}'
(($(writes) - before == 2)) || die "null and entries: $(($(writes) - before)) writes"
# One call after another, while writes are on their way.
# The file is written before the write counts as saved.
expect_got "at rest" '.busy | not'
writer held
before=$(writes)
saved=$(stat_of .saved)
s change '{"cardSize": 0.9}' >/dev/null
written_since() { (($(writes) > before)); }
wait_for "the write" written_since
expect_got "busy" '.busy'
for value in 1 1.05 1.15 1.25; do
    s change "{\"cardSize\": $value}" >/dev/null
done
s change '{"sources": null}' >/dev/null
: >"$FAKE_DIR/go"
expect_got "written after it" "(.busy | not) and .saved == $saved + 2 and .cardSize == 1.25 and .sources == {}"
(($(writes) - before == 2)) || die "while one was running: $(($(writes) - before)) writes"
writer real

# ------------------------------------------------------------------ a writer which fails

for mode in refuse crash garbage; do
    writer "$mode"
    failing '{"cardSize": 1}'
    case $mode in
        refuse) [[ $error == "the disk is made of cheese" ]] || die "$mode: $error" ;;
        crash) [[ $error == "settings.sh failed (exit status -1)" ]] || die "$mode: $error" ;;
        garbage) [[ $error == "settings.sh failed (exit status 0)" ]] || die "$mode: $error" ;;
    esac
    expect_got "$mode: as before" '.cardSize == 1.25 and (.busy | not)'
done
writer real
change '{"cardSize": 1}'
# Refused before anything is written.
before=$(writes)
for patch in '{"cardSize": 5}' '{"nonsense": 1}' '{"sources": {"a b": false}}' '{"buttons": {"up": "down"}}'; do
    [[ $(s change "$patch") == "[false]" ]] || die "$patch was taken"
done
sleep 0.5
(($(writes) == before)) || die "a bad value reached the script"
chmod 400 "$settings"
failing '{"cardSize": 1.2}'
[[ $error == *"is read-only, nothing was changed" ]] || die "read-only: $error"
expect_got "not writable" '(.writable | not) and (.writeProblem | test("read-only"))'
chmod 600 "$settings"
change '{"cardSize": 1.2}'
expect_got "writable" '.writable and .error == ""'

# ------------------------------------------------------------------ the key

: >"$log"
change "{\"steamGridDbKey\": \"$key\"}"
in_file ".steamGridDbKey == \"$key\""
expect_got "there is a key" '.hasArtworkKey and .onlineArtwork'
[[ $(s get) != *"$key"* ]] || die "the key is given out"
! grep -qF "$key" "$log" || die "the key in the log"
! grep -qF "$key" "$FAKE_DIR/cmdlines" "$calls" || die "the key in a command line"
[[ -s $FAKE_DIR/cmdlines ]] || die "no command lines noted"
change '{"steamGridDbKey": ""}'
expect_got "no key" '.hasArtworkKey | not'
log_clean "gamesnack: settings: "
stop

# ------------------------------------------------------------------ a file which comes and goes

rm -rf -- "${XDG_CONFIG_HOME:?}"
start
expect_got "without a file" '.output == "DP-2" and .fileError == "" and .writable'
# Made by hand, later.
mkdir -p "${settings%/*}"
by_hand '{"output":"winit","autoNavigation":false,"cardSize":1.2}'
wait_for "the surface" surface_up
expect_got "read" '.cardSize == 1.2'
# The directory goes, and comes back.
rm -r "$XDG_CONFIG_HOME"
wait_for "no surface" no_surface
wait_for "a new directory" test -d "${settings%/*}"
by_hand '{"output":"winit","autoNavigation":false,"cardSize":0.9}'
wait_for "the surface" surface_up
expect_got "read again" '.cardSize == 0.9'
# Made by the page.
rm -r "$XDG_CONFIG_HOME"
wait_for "no surface" no_surface
change '{"output": "winit", "autoNavigation": false}'
wait_for "the surface" surface_up
[[ $(stat -c %a -- "${settings%/*}" "$settings" | paste -sd' ') == "700 600" ]] ||
    die "modes: $(stat -c '%a %n' -- "${settings%/*}" "$settings")"
change '{"cardSize": 1.1}'
expect_got "read" '.cardSize == 1.1'
stop

# A link, as a dotfile manager leaves it.
mkdir "$work/dotfiles"
mv "$settings" "$work/dotfiles/gs.json"
ln -s "$work/dotfiles/gs.json" "$settings"
start
wait_for "the surface" surface_up
expect_got "through the link" '.cardSize == 1.1'
change '{"cardSize": 1.2}'
[[ -L $settings ]] || die "the link was replaced"
jq -e '.cardSize == 1.2' "$work/dotfiles/gs.json" >/dev/null || die "not written to the target"
expect_got "in effect" '.cardSize == 1.2'
# Changed at the target, in place and by rename.
printf '{"output":"winit","autoNavigation":false,"cardSize":1.3}\n' >"$work/dotfiles/gs.json"
expect_got "changed in place" '.cardSize == 1.3'
printf '{"output":"winit","autoNavigation":false,"cardSize":0.85}\n' >"$work/dotfiles/new.json"
mv "$work/dotfiles/new.json" "$work/dotfiles/gs.json"
expect_got "replaced" '.cardSize > 0.84 and .cardSize < 0.86'
stop

logged "Configuration Loaded" || die "no sign of a loaded configuration"

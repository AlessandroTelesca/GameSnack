#!/usr/bin/env bash
# Starting games, inside a nested niri. The "games" are a script made here which
# records its arguments and opens a probe window. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep gcc wayland-scanner pkg-config"
if [[ ${1-} != --* ]] && command -v pkg-config >/dev/null; then
    pkg-config --exists wayland-client || skip "wayland-client headers not found (wayland-devel)"
fi
enter_nested "$@"

protocol=$root/tests/nested/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$protocol" "$work/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$protocol" "$work/protocol.c"
# shellcheck disable=SC2046  # several words
gcc -Wall -Wextra -Werror -I"$work" -o "$work/vpointer" "$root/tests/nested/vpointer.c" "$work/protocol.c" \
    $(pkg-config --cflags --libs wayland-client)

# How long a start counts as on its way; 15 s otherwise, see auto.test.sh.
export GAMESNACK_LAUNCH_WAIT_MS=4000
# How long the message of a failed start stays; 10 s otherwise.
export GAMESNACK_NOTICE_MS=4000
# GameSnack tells where its button is.
export GAMESNACK_DEBUG=1
export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
printf '{"output":"winit"}\n' >"$settings"

# The programs are started by niri, which knows nothing of this test.
cat >"$work/game" <<EOF
#!/usr/bin/env bash
(LC_ALL=C; printf '%q\n' "\$@") >>"\$0.argv"
echo "\$\$" >>"\$0.pids"
[[ ! -e '$work/delay' ]] || sleep "\$(<'$work/delay')"
exec qs --path '$root/tests/shell/probe' >>'$probe_log' 2>&1
EOF
chmod +x "$work/game"
cp "$work/game" "$work/other"
: >"$work/game.pids"
: >"$work/other.pids"

# They are no children of this shell: stop the ones that are still there.
stop_games() {
    local pid
    for pid in $(cat "$work/game.pids" "$work/other.pids"); do
        if grep -qaF -e "$root/tests/shell/probe" -e "$work/" "/proc/$pid/cmdline" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
        fi
    done
}
trap 'stop_games; cleanup' EXIT

# Arguments that would not survive a shell, or a careless command line.
args=("two words" 'a "double" quote' "a 'single' quote" -n --help -- 'back\slash' "\$HOME"
    "\$(touch $work/pwned)" "\`touch $work/pwned\`" "; touch $work/pwned; & | < >" '*' '~' 'a=b' '' $'two\nlines'
    'ünïcode ☃' --)
(LC_ALL=C; printf '%q\n' "${args[@]}") >"$work/expected"

mkdir -p "$XDG_CACHE_HOME/gamesnack"
printf '%s\0' "${args[@]}" | jq -Rs --arg game "$work/game" --arg other "$work/other" '
    def entry($id; $played; $launch):
        {id: $id, source: "test", title: "-rf \"$(false)\" \($id)", lastPlayed: $played, launch: $launch};
    split("\u0000")[:-1] as $args
    | [entry("test:game"; 30; [$game] + $args), entry("test:empty"; 20; []), entry("test:other"; 10; [$other])]' \
    >"$XDG_CACHE_HOME/gamesnack/library.json"

started() {
    wc -l <"$work/$1.pids"
}

started_is() {
    (($(started "$1") == $2))
}

# wait_started NAME COUNT
wait_started() {
    wait_for "$2 starts of $1" started_is "$1" "$2"
}

pid_of() {
    tail -n 1 "$work/$1.pids"
}

launches() {
    lines "$log" "gamesnack: launch $1"
}

keyboards() {
    lines "$log" "nav has the keyboard"
}

# came_on SEEN: navigation mode has turned itself on again since.
came_on() {
    wait_for "automatic mode to get the keyboard" more_than "$1" "$log" "nav has the keyboard"
    status_is '.nav' || die "automatic mode is not on"
}

# stays_off SECONDS WHAT
stays_off() {
    local end=$((${EPOCHREALTIME/[.,]/} + $1 * 1000000))
    while ((${EPOCHREALTIME/[.,]/} < end)); do
        status_is '.nav | not' || die "$2: navigation mode came on"
        sleep 0.05
    done
}

# new_window: before something that opens one.
new_window() {
    typed=""
    : >"$probe_log"
}

# has_the_keys: the window of a game is there, and typing arrives in it.
has_the_keys() {
    wait_for "the window of the game" probe_focused
    status_is '.nav | not' || die "navigation mode with a window open"
    types hello
    press Right
    typed+="<Right>"
    wait_for "Right to reach the game" probe_has "$typed"
}

# close_games: their windows, after which navigation mode is back.
close_games() {
    local seen
    seen=$(keyboards)
    stop_games
    wait_for "the windows to close" probe_gone
    came_on "$seen"
}

# selected_is ID
selected_is() {
    wait_for "$1 to be selected" status_is ".selectedId == \"$1\""
}

# select_game ID: by id, as launches change the order of the games.
select_game() {
    local index
    index=$(debug view | grep -m1 '^{' | jq --arg id "$1" '.ids | index($id)')
    [[ $index == [0-9]* ]] || die "$1 is not listed: $(debug view)"
    debug select "$index" >/dev/null
    selected_is "$1"
}

# toast_is JQ-FILTER [JQ-ARGS...]: of the message on the shelf, null without one.
toast_is() {
    local reply filter=$1
    shift
    reply=$(debug report 2>/dev/null | grep -m1 '^{') && jq -e "$@" ".toast | $filter" <<<"$reply" >/dev/null
}

# expect_failure TITLE REASON: the message about a start which failed.
expect_failure() {
    wait_for "the message that $1 did not start ($2)" toast_is \
        '.text == "Could not start " + $title and .reason == $reason and .undo == null and .list == null' \
        --arg title "$1" --arg reason "$2"
}

# not_recorded ID: no launch of it is in the history.
not_recorded() {
    [[ ! -e $state ]] || jq -e --arg id "$1" '.history[$id] == null' "$state" >/dev/null ||
        die "a launch of $1 was recorded: $(<"$state")"
}

# recorded_once ID
recorded_once() {
    [[ -e $state ]] && jq -e --arg id "$1" '.history[$id].count == 1' "$state" >/dev/null
}

# The games on offer, in order.
listed() {
    debug view | grep -m1 '^{' | jq -c .ids
}

# Between two runs of GameSnack. Which game comes first after a restart depends
# on the launches before it, and between two games on the seconds they fell into.
# Without the history it is the order of the library: game, empty, other.
forget_launches() {
    rm -f -- "$state"
}

start
wait_for "the surface" surface_up
came_on 0
status_is '.games == 3 and .selected == 0 and .selectedId == "test:game"' || die "status: $("$cli" status)"

# A double Enter, and another one while the game is on its way: one start.
echo 1.5 >"$work/delay"
new_window
press Return Return
nav_ended activated
wait_for "the line about the launch" logged "gamesnack: launch test:game"
nav_on
press Return
nav_ended activated
wait_for "the second activation to be noticed" logged "gamesnack: already starting test:game"
has_the_keys
(($(launches test:game) == 1 && $(started game) == 1)) || die "started more than once"
cmp -s "$work/expected" "$work/game.argv" ||
    die "arguments changed: $(diff "$work/expected" "$work/game.argv")"
[[ ! -e $work/pwned ]] || die "an argument was run by a shell"
wait_for "the launch to be recorded once" recorded_once test:game
toast_is '. == null' || die "a message after a start which worked"
pid=$(pid_of game)
[[ $(awk '{ sub(/.*\) /, ""); print $2 }' "/proc/$pid/stat") != "$app" ]] || die "the game is a child of GameSnack"
close_games

# Once a window has opened, the same game may be started again at once.
rm "$work/delay"
for run in 2 3; do
    new_window
    press Return
    nav_ended activated
    wait_started game "$run"
    has_the_keys
    ((run == 3)) || close_games
done
(($(launches test:game) == 3)) || die "expected three launches"

# The game keeps running when GameSnack stops, also by force, and starts again.
pid=$(pid_of game)
for signal in TERM KILL; do
    kill -"$signal" "$app"
    wait "$app" || true
    kill -0 "$pid" 2>/dev/null || die "the game ended with GameSnack (SIG$signal)"
    start
    wait_for "the surface" surface_up
    # The only game launched so far.
    selected_is test:game
    stays_off 1 "started beside a game"
    kill -0 "$pid" 2>/dev/null || die "the game ended when GameSnack started (SIG$signal)"
    probe_focused || die "the game lost the keyboard"
    types "$signal"
done
close_games

# A game that takes longer than a launch counts: navigation mode comes back
# meanwhile, and the window gets the keyboard from it all the same.
echo 7 >"$work/delay"
new_window
press Return
nav_ended activated
stays_off 3 "while the game starts"
seen=$(keyboards)
came_on "$seen"
wait_started game 4
probe_window >/dev/null && die "the window came too early to prove anything"
wait_for "the window of the game" probe_focused
nav_ended "desktop left"
has_the_keys
close_games

# Another game while one is on its way.
echo 1.5 >"$work/delay"
new_window
press Return
nav_ended activated
nav_on
press Right Right
wait_for "the other game" status_is '.selectedId == "test:other"'
press Return
nav_ended activated
wait_started game 5
wait_started other 1
(($(launches test:other) == 1)) || die "the other game was not launched"
wait_for "a window" probe_focused
both() { niri msg --json windows | jq -e 'length == 2' >/dev/null; }
wait_for "both windows" both
close_games
rm "$work/delay"

# An entry without a command: one line, and navigation mode stays.
stop
forget_launches
seen=$(keyboards)
start
wait_for "the surface" surface_up
came_on "$seen"
select_game test:empty
on=$(lines "$log" "gamesnack: nav ")
press Return
wait_for "the complaint" logged "gamesnack: cannot launch test:empty: no command"
press Right
wait_for "the keys still to work" status_is '.selected == 2 and .selectedId == "test:other"'
status_is '.nav' || die "an empty entry ended navigation mode"
(($(lines "$log" "gamesnack: nav ") == on)) || die "an empty entry touched navigation mode"
(($(lines "$log" "cannot launch test:empty") == 1)) || die "expected one line about the empty entry"
(($(started game) == 5 && $(started other) == 1)) || die "an empty entry started something"
select_game test:game
log_clean "gamesnack: cannot launch test:empty"
stop

# A double click on the button, at rest.
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
play_is_there() {
    local reply
    reply=$(qs ipc --path "$root/shell" call gamesnack-debug report 2>/dev/null | grep -m1 '^{') &&
        read -r x y < <(jq -r '.play | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"' <<<"$reply")
}
: >"$log"
echo 1.5 >"$work/delay"
forget_launches
start
wait_for "the surface" surface_up
# The button plays the selected game.
selected_is test:game
wait_for "the button" play_is_there
new_window
"$work/vpointer" "$width" "$height" move "$x" "$y" click click
wait_for "the second click" logged "gamesnack: already starting test:game"
(($(lines "$log" "gamesnack: activate ") == 2)) || die "expected two activations"
wait_for "the window of the game" probe_focused
types clicked
(($(launches test:game) == 1 && $(started game) == 6)) || die "a double click started it twice"
log_clean
stop
stop_games
wait_for "the windows to close" probe_gone
rm "$work/delay"

# niri fails or hangs: one warning, no start to wait for, and the next activation
# tries again. A fake stands in GameSnack's PATH.
mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
[[ "$1 $2 $3" == "msg action spawn" ]] || exec "$REAL_NIRI" "$@"
[[ $(<"$FAKE_DIR/mode") != hang ]] || exec -a "$FAKE_DIR/hung" sleep 30
echo "Error: no such luck" >&2
exit 1
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake REAL_NIRI
REAL_NIRI=$(command -v niri)
printf '{"output":"winit"}\n' >"$settings"
echo fail >"$work/fake/mode"
: >"$log"
app_path=$work/fake:$PATH
forget_launches
start
wait_for "the surface" surface_up
came_on 0
selected_is test:game

failures() {
    lines "$log" "gamesnack: cannot launch test:game"
}
for attempt in 1 2; do
    seen=$(keyboards)
    since=${EPOCHREALTIME/[.,]/}
    press Return
    nav_ended activated
    wait_for "the warning" more_than $((attempt - 1)) "$log" "gamesnack: cannot launch test:game"
    expect_failure '-rf "$(false)" test:game' "niri did not answer"
    came_on "$seen"
    ((${EPOCHREALTIME/[.,]/} - since < 3000000)) || die "navigation mode waited for a failed launch"
done
(($(failures) == 2)) || die "expected one warning for each attempt"
logged "cannot launch test:game: niri msg failed: Error: no such luck" || die "no reason in the warning"

echo hang >"$work/fake/mode"
seen=$(keyboards)
press Return
nav_ended activated
wait_for "the warning about a hang" logged "cannot launch test:game: niri did not answer"
came_on "$seen"
not_hung() { ! pgrep -f "$work/fake/hung" >/dev/null; }
wait_for "the hung call to end" not_hung
(($(failures) == 3 && $(launches test:game) == 0 && $(started game) == 6)) || die "after a hang"
expect_failure '-rf "$(false)" test:game' "niri did not answer"
not_recorded test:game
[[ $(listed) == '["test:game","test:empty","test:other"]' ]] || die "a failed start moved the games: $(listed)"
expect_ui "a failed start left a start on its way" '.launching == ""'
selected_is test:game

# The settings page is opened before the start has failed: the message waits
# under it, also longer than it would stay.
seen=$(keyboards)
press Return
nav_ended activated
expect 0 "" settings
wait_for "the keyboard" more_than "$seen" "$log" "nav has the keyboard"
wait_for "the warning behind the page" more_than 3 "$log" "gamesnack: cannot launch test:game"
toast_is '. == null' || die "a message over the settings page"
sleep 4.5
press Escape
wait_for "the page to close" status_is '.settings | not'
expect_failure '-rf "$(false)" test:game' "niri did not answer"
log_clean "gamesnack: cannot launch test:game"
stop

# No niri at all.
mkdir "$work/bare"
for tool in bash env qs readlink dirname flock mkdir setpriv; do
    ln -s "$(command -v "$tool")" "$work/bare/$tool"
done
printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
: >"$log"
app_path=$work/bare
forget_launches
start
wait_for "the surface" surface_up
wait_for "the library" status_is '.games == 3'
selected_is test:game
nav_on
press Return
wait_for "the warning" logged "gamesnack: cannot launch test:game: niri not found"
(($(failures) == 1)) || die "no niri: expected one warning"
expect_failure '-rf "$(false)" test:game' "niri did not answer"
not_recorded test:game
log_clean "gamesnack: cannot launch test:game" "gamesnack: no event stream from niri" \
    "gamesnack: nav: niri msg could not"
stop

# A program which cannot be run: a message, nothing recorded, the game keeps its
# place and may be tried again at once. niri itself would not tell.
: >"$work/plain"
mkdir "$work/folder" "$work/nirionly"
# Found by niri alone, once its configuration says so below.
cat >"$work/nirionly/gamesnack-niri-only" <<'EOF'
#!/bin/sh
echo ran >>"$1"
EOF
chmod +x "$work/nirionly/gamesnack-niri-only"
jq -n --arg work "$work" '
    def entry($id; $title; $played; $launch):
        {id: ("test:" + $id), source: "test", title: $title, lastPlayed: $played, launch: $launch};
    [entry("gone"; "Gone"; 90; ["/nonexistent/program", "--flag"]),
     entry("plain"; "Plain File"; 80; [$work + "/plain"]),
     entry("folder"; "Folder"; 70; [$work + "/folder/"]),
     entry("bare"; "Bare Name"; 60; ["gamesnack-no-such-program", "x"]),
     entry("home"; "At Home"; 50; ["~/gamesnack-no-such-program"]),
     entry("relative"; "Relative"; 40; ["./gamesnack-no-such-program"]),
     entry("markup"; "<b>Bold</b> &amp;\u0007\n\u009btail"; 30; ["/nonexistent/<i>prog\u001b"]),
     entry("touch"; "In The Path"; 20; ["touch", $work + "/touched"]),
     entry("only"; "Only Niri"; 10; ["gamesnack-niri-only", $work + "/only.ran"])]' \
    >"$XDG_CACHE_HOME/gamesnack/library.json"
all=$(jq -c 'map(.id)' "$XDG_CACHE_HOME/gamesnack/library.json")

# warned ID COUNT
warned() {
    wait_for "warning $2 about $1" more_than $(($2 - 1)) "$log" "gamesnack: cannot launch $1:"
}

# fails ID TITLE REASON: two attempts, one right after the other.
fails() {
    local attempt seen
    select_game "$1"
    for attempt in 1 2; do
        seen=$(keyboards)
        press Return
        nav_ended activated
        warned "$1" "$attempt"
        expect_failure "$2" "$3"
        came_on "$seen"
        expect_ui "a failed start left a start on its way" '.launching == ""'
        selected_is "$1"
    done
    [[ $(listed) == "$all" ]] || die "a failed start of $1 moved the games: $(listed)"
    not_recorded "$1"
    (($(launches "$1") == 0 && $(lines "$log" "already starting $1") == 0)) || die "$1 counted as started"
}

printf '{"output":"winit"}\n' >"$settings"
: >"$log"
app_path=""
forget_launches
start
wait_for "the surface" surface_up
came_on 0
selected_is test:gone

fails test:gone "Gone" "program is not installed"
logged "cannot launch test:gone: program is not installed" || die "no reason in the warning"
fails test:plain "Plain File" "plain cannot be run"
fails test:folder "Folder" "folder cannot be run"
fails test:bare "Bare Name" "gamesnack-no-such-program is not installed"
fails test:home "At Home" "gamesnack-no-such-program is not installed"
fails test:relative "Relative" "gamesnack-no-such-program is not installed"
# Plain text, without control characters.
fails test:markup "<b>Bold</b> &amp;   tail" "<i>prog  is not installed"
fails test:only "Only Niri" "gamesnack-niri-only is not installed"

# From the results of a search: they go once the start has failed, the selection
# stays and the message shows.
select_game test:gone
press slash
enter folder
press Return
expect_view "the search" '.ids == ["test:folder"]'
seen=$(keyboards)
press Return
warned test:folder 3
expect_failure "Folder" "folder cannot be run"
came_on "$seen"
expect_ui "the search is over" '.search == "" and (.searching | not)'
selected_is test:folder
[[ $(listed) == "$all" ]] || die "not all games again: $(listed)"

# The message goes by itself.
toast_is '. != null' || die "no message to wait for"
wait_for "the message to go" toast_is '. == null'

# Its close button.
read -r width height < <(niri msg --json outputs | jq -r '.winit.logical | "\(.width) \(.height)"')
select_game test:gone
seen=$(keyboards)
press Return
warned test:gone 3
expect_failure "Gone" "program is not installed"
came_on "$seen"
read -r x y < <(debug report | grep -m1 '^{' |
    jq -r '.toast.close | "\(.x + .w / 2 | floor) \(.y + .h / 2 | floor)"')
"$work/vpointer" "$width" "$height" move "$x" "$y" click
wait_for "the close button to close it" toast_is '. == null'

# H hides with the details open only.
hide_selected() {
    press i h Escape
    expect_ui "the details to close" '.details | not'
}
# Beside the offer to undo hiding: the failure shows first, "U" still works, and
# the offer is there again afterwards.
offered() {
    toast_is '.text == "Hidden: " + $title and .undo != null and .reason == null' --arg title "$1"
}
without() {
    jq -c --arg id "$1" '. - [$id]' <<<"$all"
}
is_listed() {
    [[ $(listed) == "$1" ]]
}
select_game test:plain
hide_selected
wait_for "the offer" offered "Plain File"
select_game test:gone
seen=$(keyboards)
press Return
warned test:gone 4
expect_failure "Gone" "program is not installed"
came_on "$seen"
wait_for "the offer again" offered "Plain File"
seen=$(keyboards)
press Return
warned test:gone 5
expect_failure "Gone" "program is not installed"
came_on "$seen"
press u
wait_for "the game to come back" is_listed "$all"

# What is hidden after a failure takes its place.
select_game test:gone
seen=$(keyboards)
press Return
warned test:gone 6
expect_failure "Gone" "program is not installed"
came_on "$seen"
select_game test:plain
hide_selected
wait_for "the offer instead" offered "Plain File"
[[ $(listed) == "$(without test:plain)" ]] || die "not hidden: $(listed)"
press u
wait_for "the game to come back" is_listed "$all"

# A name found in GameSnack's own PATH.
select_game test:touch
seen=$(keyboards)
press Return
wait_for "the program in the PATH" test -e "$work/touched"
wait_for "it to be recorded" recorded_once test:touch
# No window comes of it: navigation mode is back once the start no longer counts.
came_on "$seen"

# A program which niri alone finds is started: the configuration of the nested
# niri, a copy of its own, gets a PATH.
pid=${NIRI_SOCKET%.sock}
config=$(tr '\0' '\n' <"/proc/${pid##*.}/cmdline" | grep -m1 -A1 -x -e -c | tail -n 1)
[[ $config == */gamesnack-nested.*/config.kdl ]] || die "not the nested niri's configuration: $config"
printf '\nenvironment {\n    PATH "%s"\n}\n' "$work/nirionly:$PATH" >>"$config"
niri_has_it() {
    niri msg action spawn -- /bin/sh -c 'command -v gamesnack-niri-only >/dev/null && : >"$1"' sh "$work/reloaded"
    [[ -e $work/reloaded ]]
}
wait_for "niri to read its configuration" niri_has_it
on=$(lines "$log" "cannot launch test:only:")
# The launches above held the games in their places.
select_game test:only
press Return
wait_for "the program only niri has" test -s "$work/only.ran"
wait_for "the line about the launch" logged "gamesnack: launch test:only"
wait_for "it to be recorded" recorded_once test:only
(($(lines "$log" "cannot launch test:only:") == on)) || die "a program niri finds was refused"
(($(lines "$work/only.ran" ran) == 1)) || die "started more than once"
[[ -z $(compgen -G "$XDG_RUNTIME_DIR/gamesnack-found.*") ]] || die "answers of niri were left behind"
log_clean "gamesnack: cannot launch"
stop

# niri fails or hangs while it is asked about a name: the same message as ever,
# and nothing stays behind.
app_path=$work/fake:$PATH
for mode in fail hang; do
    echo "$mode" >"$work/fake/mode"
    : >"$log"
    forget_launches
    start
    wait_for "the surface" surface_up
    select_game test:bare
    press Return
    warned test:bare 1
    expect_failure "Bare Name" "niri did not answer"
    wait_for "the hung calls to end" not_hung
    not_recorded test:bare
    log_clean "gamesnack: cannot launch test:bare"
    stop
done

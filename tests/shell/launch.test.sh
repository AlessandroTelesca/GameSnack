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

# The programs are started by the user's systemd, which knows nothing of this
# test but what GameSnack tells it. The game notes what it was given.
cat >"$work/game" <<EOF
#!/usr/bin/env bash
(LC_ALL=C; printf '%q\n' "\$@") >>"\$0.argv"
echo "\$\$" >>"\$0.pids"
env -0 >"\$0.env"
pwd >"\$0.cwd"
read -r cgroup </proc/self/cgroup
echo "\${cgroup##*/}" >>'$work/units'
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
# By their exact names, and only those of this test: a game in a session of its
# own shares the unit of the test itself.
stop_units() {
    local unit
    for unit in $(cat "$work/units" 2>/dev/null); do
        [[ $unit != app-gamesnack-test_*.service ]] || systemctl --user stop "$unit" 2>/dev/null || true
    done
}
: >"$work/units"
trap 'stop_games; stop_units; cleanup' EXIT

# Arguments that would not survive a shell, or a careless command line.
args=("two words" 'a "double" quote' "a 'single' quote" -n --help -- 'back\slash' 'trailing\' "\$HOME"
    '${X}' '$X' '$$' '%h' '%%' '%' ';' $'a\ttab\x01'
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

# play_failing: Enter, for a start which fails at once. That it ended navigation
# mode is read from the log: the mode can be back before one "status" is
# answered, so nav_ended might never see it off.
play_failing() {
    local ended
    ended=$(lines "$log" "gamesnack: nav off: activated")
    press Return
    wait_for "the start to end navigation mode" more_than "$ended" "$log" "gamesnack: nav off: activated"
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

# env_of NAME: as the game was given it; status 1 without it.
env_of() {
    local entry
    while IFS= read -r -d '' entry; do
        [[ $entry != "$1="* ]] || {
            printf '%s' "${entry#*=}"
            return
        }
    done <"$work/game.env"
    return 1
}

# env_is NAME VALUE
env_is() {
    local got
    got=$(env_of "$1") || die "the game did not get $1"
    [[ $got == "$2" ]] || die "the game got $1=$(printf '%q' "$got"), not $(printf '%q' "$2")"
}

# env_without NAME...
env_without() {
    local name
    for name; do
        ! env_of "$name" >/dev/null || die "the game got $name=$(env_of "$name")"
    done
}

# What systemd or bin/gamesnack give GameSnack's own process.
private=(INVOCATION_ID=gs-private JOURNAL_STREAM=gs-private NOTIFY_SOCKET=/gs-private SYSTEMD_EXEC_PID=gs-private
    MANAGERPID=gs-private MANAGERPIDFDID=gs-private MEMORY_PRESSURE_WATCH=gs-private
    MEMORY_PRESSURE_WRITE=gs-private LISTEN_FDS=gs-private WATCHDOG_USEC=gs-private)
no_private() {
    local entry got
    for entry in "${private[@]}"; do
        got=$(env_of "${entry%%=*}") || continue
        [[ $got != *gs-private* ]] || die "the game got GameSnack's own ${entry%%=*}"
    done
    env_without QS_DISABLE_CRASH_HANDLER QS_GS_OWN __QS_GS_OWN GAMESNACK_USER_QPA
}

# What is the user's: values which a careless command line would change, names
# like those of the launch script, and one which systemd does not take.
odd=$'two\nlines, $HOME ${X} %h %% "q" \\ \xc3\xbc'
export GS_ODD=$odd p=user-p f=user-f name=user-name unit=user-unit GS_EMPTY="" GS_BINARY=$'\xff\xfe'

for entry in "${private[@]}"; do
    export "${entry?}"
done
export QS_GS_OWN=gs-private __QS_GS_OWN=gs-private
# A value of the user's own, which GameSnack does not keep for itself.
QT_QPA_PLATFORM="wayland;xcb" start
for entry in "${private[@]}"; do
    unset "${entry%%=*}"
done
unset QS_GS_OWN __QS_GS_OWN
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

# A unit of its own, under the name in the log.
unit=$(tail -n 1 "$work/units")
[[ $unit == app-gamesnack-test_game-+([0-9])-+([0-9]).service ]] || die "not in a unit of its own: $unit"
logged "gamesnack: launch test:game (systemd unit $unit)" || die "the unit is not in the log"
unit_shows() {
    local got
    got=$(systemctl --user show --property="$1" --value "$unit")
    [[ $got == "$2" ]] || die "$1 of the unit is $got, not $2"
}
unit_shows Description 'GameSnack: -rf "$(false)" test:game'
unit_shows Slice app.slice
unit_shows Type exec
unit_shows ExitType cgroup
unit_shows OOMPolicy continue

# This session, not the one the user manager knows; nothing of GameSnack's own.
env_is WAYLAND_DISPLAY "$WAYLAND_DISPLAY"
env_is XDG_RUNTIME_DIR "$XDG_RUNTIME_DIR"
env_is NIRI_SOCKET "$NIRI_SOCKET"
env_is XDG_CONFIG_HOME "$XDG_CONFIG_HOME"
env_is PATH "$PATH"
env_is QT_QPA_PLATFORM "wayland;xcb"
env_without DISPLAY GS_BINARY
env_is GS_ODD "$odd"
env_is GS_EMPTY ""
for name in p f name unit; do
    env_is "$name" "user-$name"
done
no_private
[[ $(<"$work/game.cwd") == "$HOME" ]] || die "started in $(<"$work/game.cwd")"
unset GS_ODD p f name unit GS_EMPTY GS_BINARY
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

# systemd fails or hangs: one warning, no start to wait for, and the next
# activation tries again. Never the other way instead: the first may have worked.
mkdir "$work/fake" "$work/nomanager" "$work/stuck"
cat >"$work/fake/systemd-run" <<'FAKE'
#!/usr/bin/env bash
[[ $(<"$FAKE_DIR/mode") != hang ]] || exec -a "$FAKE_DIR/hung" sleep 30
echo "Error: no such luck" >&2
exit 1
FAKE
printf '#!/bin/sh\nexit 1\n' >"$work/nomanager/systemctl"
printf '#!/usr/bin/env bash\nexec -a %q sleep 30\n' "$work/fake/hung" >"$work/stuck/systemctl"
chmod +x "$work/fake/systemd-run" "$work/nomanager/systemctl" "$work/stuck/systemctl"
export FAKE_DIR=$work/fake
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
    play_failing
    wait_for "the warning" more_than $((attempt - 1)) "$log" "gamesnack: cannot launch test:game"
    expect_failure '-rf "$(false)" test:game' "game could not be started"
    came_on "$seen"
    ((${EPOCHREALTIME/[.,]/} - since < 3000000)) || die "navigation mode waited for a failed launch"
done
(($(failures) == 2)) || die "expected one warning for each attempt"
grep -qE 'cannot launch test:game: systemd unit app-gamesnack-test_game-[0-9-]+\.service failed: Error: no such luck' \
    "$log" || die "no reason in the warning"

echo hang >"$work/fake/mode"
seen=$(keyboards)
press Return
nav_ended activated
wait_for "the warning about a hang" logged "cannot launch test:game: no answer within 3 s (systemd unit"
came_on "$seen"
not_hung() { ! pgrep -f "$work/fake/hung" >/dev/null; }
wait_for "the hung call to end" not_hung
(($(failures) == 3 && $(launches test:game) == 0 && $(started game) == 6)) || die "after a hang"
expect_failure '-rf "$(false)" test:game' "starting game took too long"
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
expect_failure '-rf "$(false)" test:game' "starting game took too long"
log_clean "gamesnack: cannot launch test:game"
stop

# No user manager to talk to, or one which does not answer: a session of its own,
# without GameSnack's descriptors. The game keeps running and does not hold the
# lock. A fake systemctl stands in GameSnack's PATH.
lock_free() {
    bash "$root/systemd/check-free.sh" 2>/dev/null
}
session_of() {
    awk '{ sub(/.*\) /, ""); print $4 }' "/proc/$1/stat"
}
alone() {
    local fd pid=$1
    [[ $(session_of "$pid") == "$pid" ]] || die "the game is not in a session of its own"
    for fd in "/proc/$pid/fd/"*; do
        [[ $(readlink "$fd") != */gamesnack.*.lock ]] || die "the game holds the lock"
    done
}
# Fewer than the units recorded before: the game was in none of its own.
units_before=$(grep -c '^app-gamesnack-' "$work/units")
runs=6
for manager in nomanager stuck; do
    : >"$log"
    app_path=$work/$manager:$PATH
    printf '{"output":"winit","autoNavigation":false}\n' >"$settings"
    forget_launches
    for entry in "${private[@]}"; do
        export "${entry?}"
    done
    export QS_GS_OWN=gs-private __QS_GS_OWN=gs-private GS_ODD=$odd
    QT_QPA_PLATFORM="wayland;xcb" start
    for entry in "${private[@]}"; do
        unset "${entry%%=*}"
    done
    unset QS_GS_OWN __QS_GS_OWN GS_ODD
    wait_for "the surface" surface_up
    wait_for "the library" status_is '.games == 3'
    selected_is test:game
    nav_on
    new_window
    : >"$work/game.argv"
    press Return
    wait_for "the line about the fallback" logged "gamesnack: launch test:game (setsid, no systemd user manager)"
    runs=$((runs + 1))
    wait_started game "$runs"
    wait_for "the window of the game" probe_focused
    types "$manager"
    cmp -s "$work/expected" "$work/game.argv" ||
        die "arguments changed: $(diff "$work/expected" "$work/game.argv")"
    env_is WAYLAND_DISPLAY "$WAYLAND_DISPLAY"
    env_is QT_QPA_PLATFORM "wayland;xcb"
    env_is GS_ODD "$odd"
    env_without DISPLAY
    no_private
    [[ $(<"$work/game.cwd") == "$HOME" ]] || die "started in $(<"$work/game.cwd")"
    pid=$(pid_of game)
    alone "$pid"
    for signal in TERM KILL; do
        kill -"$signal" "$app"
        wait "$app" || true
        kill -0 "$pid" 2>/dev/null || die "the game ended with GameSnack (SIG$signal)"
        lock_free || die "the lock is held after SIG$signal"
        start
        wait_for "the surface" surface_up
    done
    stop
    stop_games
    wait_for "the windows to close" probe_gone
    (($(grep -c '^app-gamesnack-' "$work/units") == units_before)) || die "a unit after all"
    log_clean "gamesnack: cannot launch test:game"
done
wait_for "the hung calls to end" not_hung

# Neither systemd-run nor niri.
mkdir "$work/bare"
for tool in bash env qs readlink dirname flock mkdir setpriv setsid timeout; do
    ln -s "$(command -v "$tool")" "$work/bare/$tool"
done
: >"$log"
app_path=$work/bare
forget_launches
start
wait_for "the surface" surface_up
wait_for "the library" status_is '.games == 3'
selected_is test:game
nav_on
new_window
press Return
wait_for "the line about the fallback" logged "gamesnack: launch test:game (setsid, no systemd user manager)"
wait_started game $((runs + 1))
wait_for "the window of the game" probe_focused
wait_for "it to be recorded" recorded_once test:game
log_clean "gamesnack: no event stream from niri" "gamesnack: nav: niri msg could not"
stop
stop_games
wait_for "the windows to close" probe_gone

# A program which cannot be run: a message, nothing recorded, the game keeps its
# place and may be tried again at once.
: >"$work/plain"
mkdir "$work/folder" "$work/own" "$work/home"
# Executable, but nothing can execute it.
printf '#!/nonexistent/interpreter\n' >"$work/interp"
# Found in GameSnack's PATH alone; the user manager does not know it.
cat >"$work/own/gamesnack-own-only" <<'EOF'
#!/bin/sh
echo ran >>"$1"
EOF
# In the home directory, reached with "~/" and by a relative path.
cat >"$work/home/tool" <<'EOF'
#!/bin/sh
pwd >"$1"
EOF
# What it was given, without opening a window.
cat >"$work/envdump" <<EOF
#!/bin/sh
env -0 >'$work/game.env'
: >'$work/dumped'
EOF
# Like a launcher which hands over and exits: the rest must go on.
cat >"$work/forks" <<EOF
#!/usr/bin/env bash
read -r cgroup </proc/self/cgroup
echo "\${cgroup##*/}" >>'$work/units'
sleep 60 &
echo "\$!" >>'$work/forked'
exit "\$1"
EOF
chmod +x "$work/interp" "$work/own/gamesnack-own-only" "$work/home/tool" "$work/envdump" "$work/forks"
: >"$work/forked"
odd_id=$'test:../a b@c%h$x\'"\n-\xc3\xbc'
jq -n --arg work "$work" --arg odd "$odd_id" '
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
     entry("interp"; "No Interpreter"; 19; [$work + "/interp"]),
     entry("only"; "Own Path"; 18; ["gamesnack-own-only", $work + "/only.ran"]),
     entry("tilde"; "Tilde"; 17; ["~/tool", $work + "/tilde.cwd"]),
     entry("dot"; "Dot"; 16; ["./tool", $work + "/dot.cwd"]),
     entry("dump"; "Dump"; 15; [$work + "/envdump"]),
     entry("forks"; "Forks"; 14; [$work + "/forks", "0"]),
     entry("broken"; "Forks and Fails"; 13; [$work + "/forks", "1"]),
     entry("odd"; "Odd\n\u0001 %h $HOME end\\"; 12; ["touch", $work + "/odd"]) | if .id == "test:odd" then .id = $odd else . end]' \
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
        play_failing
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
app_path=$work/own:$PATH
forget_launches
# With an X11 display, and no QT_QPA_PLATFORM of the user's own.
unset QT_QPA_PLATFORM
HOME=$work/home DISPLAY=:987 start
export QT_QPA_PLATFORM=wayland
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
fails test:interp "No Interpreter" "interp could not be started"
grep -qE 'cannot launch test:interp: systemd unit app-gamesnack-test_interp-[0-9-]+\.service failed: exit status' \
    "$log" || die "no unit to look up in the warning"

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

# started_one ID: by the selection, and recorded. back_again: navigation mode
# returns, as no window comes of it.
started_one() {
    select_game "$1"
    seen=$(keyboards)
    press Return
    nav_ended activated
    wait_for "the launch of $1" logged "gamesnack: launch $1 (systemd unit "
    wait_for "it to be recorded" recorded_once "$1"
}
back_again() {
    came_on "$seen"
}

# The launches above held the games in their places.
started_one test:only
wait_for "the program only GameSnack's PATH has" test -s "$work/only.ran"
(($(lines "$work/only.ran" ran) == 1)) || die "started more than once"
back_again
for name in tilde dot; do
    started_one "test:$name"
    wait_for "the program in the home directory" test -s "$work/$name.cwd"
    [[ $(<"$work/$name.cwd") == "$work/home" ]] || die "$name started in $(<"$work/$name.cwd")"
    back_again
done

started_one test:dump
wait_for "what it was given" test -e "$work/dumped"
env_is DISPLAY :987
env_is HOME "$work/home"
env_is PATH "$work/own:$PATH"
env_without QT_QPA_PLATFORM GAMESNACK_USER_QPA QS_DISABLE_CRASH_HANDLER
back_again

# The process which was started has ended, well or not; what it left goes on.
forks=0
for name in forks broken; do
    started_one "test:$name"
    forks=$((forks + 1))
    wait_for "the process left behind" more_than $((forks - 1)) "$work/forked" ""
    child=$(tail -n 1 "$work/forked")
    sleep 1
    kill -0 "$child" 2>/dev/null || die "$name: what the launcher left behind was killed"
    unit=$(tail -n 1 "$work/units")
    systemctl --user is-active --quiet "$unit" || die "$name: the unit is over: $unit"
    systemctl --user stop "$unit"
    back_again
done

# An id with all sorts of characters: a unit name of its own all the same.
select_game_odd() {
    local index
    index=$(debug view | grep -m1 '^{' | jq --arg id "$odd_id" '.ids | index($id)')
    [[ $index == [0-9]* ]] || die "the odd id is not listed: $(debug view)"
    debug select "$index" >/dev/null
    wait_for "it to be selected" status_is ".selectedId == $(jq -nc --arg id "$odd_id" '$id')"
}
select_game_odd
press Return
nav_ended activated
wait_for "the program of the odd id" test -e "$work/odd"
wait_for "its unit in the log" logged "(systemd unit app-gamesnack-test_a_b_c_h_x_-"
log_clean "gamesnack: cannot launch"
stop

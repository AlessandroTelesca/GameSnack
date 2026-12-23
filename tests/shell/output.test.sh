#!/usr/bin/env bash
# Making the configured output the active one for navigation mode, and going
# back. The nested niri has one output, so a fake "niri" in GameSnack's PATH
# claims there is another and records what it is asked. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "${self%/*}/lib.sh"
needs="wtype pgrep"
enter_nested "$@"

mkdir "$work/fake"
cat >"$work/fake/niri" <<'FAKE'
#!/usr/bin/env bash
# Games are not started here.
[[ "$1 $2 $3" != "msg action spawn" ]] || exit 0
# The event stream is real.
[[ $* != "msg --json event-stream" ]] || exec "$REAL_NIRI" "$@"
mode=$(<"$FAKE_DIR/mode")
call=$(printf '%s|' "$@")
printf '%s\n' "$call" >>"$FAKE_DIR/calls"
[[ $mode != slow ]] || sleep 0.6
if [[ $* == "msg --json focused-output" ]]; then
    case $mode in
        here) echo '{"name":"winit"}' ;;
        away | movefail | slow) echo '{"name":"OTHER-1"}' ;;
        garbage) echo nonsense ;;
        hang) exec sleep 5 ;;
        fail) exit 1 ;;
    esac
else
    [[ $mode != movefail ]] || exit 1
fi
FAKE
chmod +x "$work/fake/niri"
export FAKE_DIR=$work/fake REAL_NIRI
REAL_NIRI=$(command -v niri)

query='msg|--json|focused-output|'
move='msg|action|focus-monitor|winit|'
back='msg|action|focus-monitor|OTHER-1|'
calls=$work/fake/calls

# mode NAME: how the fake behaves from now on, with an empty record.
mode() {
    printf '%s' "$1" >"$FAKE_DIR/mode"
    : >"$calls"
}

calls_are() {
    [[ $(<"$calls") == "$(printf '%s\n' "$@")" ]]
}

# called LINE...: waits until exactly these calls have been made, in this order.
called() {
    wait_for "the calls $* (got: $(<"$calls"))" calls_are "$@"
}

keys_work() {
    local seen
    seen=$("$cli" status | jq .selected)
    if ((seen < 4)); then
        press Right
        wait_for "Right" status_is ".selected == $((seen + 1))"
    else
        press Left
        wait_for "Left" status_is ".selected == $((seen - 1))"
    fi
}

escape() {
    press Escape
    nav_ended escape
}

complaints() {
    lines "$log" "gamesnack: nav: niri msg could not"
}

mode here
app_path=$work/fake:$PATH
start
wait_for "the surface" surface_up

# Already there: nothing to move.
nav_on
keys_work
escape
nav_on
escape
called "$query" "$query"

# On another output: there for the keys, and back on Escape or "nav off".
mode away
nav_on
keys_work
called "$query" "$move"
escape
called "$query" "$move" "$back"
nav_on
expect 0 "" nav on
expect 0 "" nav off
nav_ended command
called "$query" "$move" "$back" "$query" "$move" "$back"

# After an activation, stay. A return would show up before the next question.
mode away
nav_on
press Return
nav_ended activated
nav_on
escape
called "$query" "$move" "$query" "$move" "$back"

# Also when the user has focused something else.
mode away
nav_on
start_probe
nav_ended "focus lost"
stop_probe
nav_on
escape
called "$query" "$move" "$query" "$move" "$back"

# niri fails: one line each time, and the keys are taken anyway.
for broken in fail garbage hang; do
    mode "$broken"
    before=$(complaints)
    nav_on
    keys_work
    escape
    called "$query"
    (($(complaints) == before + 1)) || die "$broken: expected one line in the log"
done
mode movefail
before=$(complaints)
nav_on
keys_work
escape
nav_on
escape
called "$query" "$move" "$query" "$move"
(($(complaints) == before + 2)) || die "movefail: expected one line each time"

# Changes of mind while niri is slow to answer.
# The fake is a child of GameSnack for as long as a call lasts.
answered() { ! pgrep -P "$app" -f focused-output >/dev/null; }
mode slow
expect 0 "" nav on
expect 0 "" nav off
wait_for "the answer" answered
printf here >"$FAKE_DIR/mode"
nav_on
escape
called "$query" "$query"
# On again before the answer: it is still good.
mode slow
expect 0 "" nav on
expect 0 "" nav off
nav_on
escape
called "$query" "$move" "$back"
mode slow
moving() { grep -qxF -- "$move" "$calls"; }
expect 0 "" nav on
wait_for "the move" moving
expect 0 "" nav off
called "$query" "$move" "$back"
no_key_surface || die "off during the move: key surface"
mode slow
expect 0 "" nav on
wait_for "the move" moving
expect 0 "" nav off
nav_on
called "$query" "$move"
keys_work
escape
called "$query" "$move" "$back"

# A crash in navigation mode leaves nothing that holds the lock.
mode here
nav_on
kill -KILL "$app"
wait "$app" || true
start
wait_for "the surface" surface_up
stop
wait_for "the surface to go away" no_surface
log_clean "gamesnack: nav: niri msg could not"

# No niri at all. A scan cannot work with these tools either.
mkdir "$work/bare"
for tool in bash env qs readlink dirname flock mkdir setpriv; do
    ln -s "$(command -v "$tool")" "$work/bare/$tool"
done
: >"$log"
app_path=$work/bare
unset GAMESNACK_NO_SCAN
start
wait_for "the surface" surface_up
nav_on
keys_work
escape
wait_for "the failed scan" logged "gamesnack: scan failed"
(($(lines "$log" "gamesnack: scan") == 1)) || die "no niri: expected one line about the scan"
status_is '.games == 5' || die "no niri: the list is gone"
(($(complaints) == 1)) || die "no niri: expected one line in the log"
stop
(($(lines "$log" "gamesnack: no event stream from niri") == 1)) || die "no niri: expected one line about the stream"
log_clean "gamesnack: nav: niri msg could not" "gamesnack: no event stream from niri" "gamesnack: scan failed"

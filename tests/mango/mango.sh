#!/usr/bin/env bash
# Runs a command inside a throwaway Mango (mangowm) on its headless backend,
# so that nothing shows on your desktop. It has its own HOME, config and runtime
# directory, and a virtual keyboard, as a headless one has none.
#
#   mango.sh -- COMMAND [ARGS...]
#
# Mango is taken from GAMESNACK_MANGO, a directory with usr/bin/mango and
# usr/bin/mmsg (and usr/lib64, if it was unpacked rather than installed), or
# else from PATH. MANGO_OUTPUTS says how many monitors (1); they are called
# HEADLESS-1, HEADLESS-2, ... and are 1920x1080. MANGO_EXTRA holds further lines
# for the config.
#
# Mango imports variables into the user's systemd and stops
# graphical-session.target when it ends, which would end the session this runs
# in, unless DBUS_SESSION_BUS_ADDRESS is unset. It is therefore started with an
# environment of its own only, checked here, and otherwise not at all.
#
# COMMAND gets WAYLAND_DISPLAY and MANGO_INSTANCE_SIGNATURE of that Mango, and
# nothing of the session this runs in.
#
# Exit codes of the script itself: 64 usage, 70 session not available, 77 Mango
# is missing.
set -euo pipefail

die() {
    printf 'mango.sh: %s\n' "$1" >&2
    exit "${2:-70}"
}

[[ ${1-} == -- && $# -ge 2 ]] || die "usage: mango.sh -- COMMAND [ARGS...]" 64
shift

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
timeout_s=${MANGO_TIMEOUT:-20}
outputs=${MANGO_OUTPUTS:-1}
[[ $outputs =~ ^[1-4]$ ]] || die "MANGO_OUTPUTS must be 1 to 4" 64

library=""
path=/usr/local/bin:/usr/bin:/bin
if [[ -n ${GAMESNACK_MANGO-} ]]; then
    bin=$GAMESNACK_MANGO/usr/bin
    [[ -x $bin/mango && -x $bin/mmsg ]] || die "no usr/bin/mango and mmsg in GAMESNACK_MANGO=$GAMESNACK_MANGO" 77
    [[ ! -d $GAMESNACK_MANGO/usr/lib64 ]] || library=$GAMESNACK_MANGO/usr/lib64
    path=$bin:$path
else
    found=$(command -v mango) && command -v mmsg >/dev/null ||
        die "mango not found; GAMESNACK_MANGO may name a directory with an unpacked one" 77
    path=${found%/*}:$path
fi
for tool in wtype ccorral; do
    command -v "$tool" >/dev/null || die "$tool not found" 77
done
[[ -n ${XDG_RUNTIME_DIR-} ]] || die "XDG_RUNTIME_DIR is not set"

run=""
launcher=""

# The processes of this run: all which have its runtime directory.
our_pids() {
    local file pid
    [[ -n $run ]] || return 0
    for file in /proc/[0-9]*/environ; do
        if { tr '\0' '\n' <"$file" | grep -qxF -- "XDG_RUNTIME_DIR=$run/run"; } 2>/dev/null; then
            pid=${file#/proc/}
            pid=${pid%/*}
            if [[ $pid != "$$" && $pid != "$BASHPID" ]] && kill -0 "$pid" 2>/dev/null; then
                echo "$pid"
            fi
        fi
    done
}

cleanup() {
    local status=$? pids i
    trap - EXIT
    trap '' INT TERM HUP
    set +e
    pids=$(our_pids)
    if [[ -n $pids ]]; then
        kill -TERM $pids 2>/dev/null
        for ((i = 0; i < 100; i++)); do
            pids=$(our_pids)
            [[ -n $pids ]] || break
            sleep 0.05
        done
        [[ -z $pids ]] || kill -KILL $pids 2>/dev/null
    fi
    [[ -z $launcher ]] || wait "$launcher" 2>/dev/null
    [[ -z $run ]] || rm -rf --one-file-system -- "${run:?}"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

run=$(mktemp -d "$XDG_RUNTIME_DIR/gs-mango.XXXXXX")
mkdir -m 700 "$run/run"
mkdir -p "$run/home/.config/mango"
config=$run/home/.config/mango/config.conf
{
    cat "$here/config.conf"
    for ((i = 1; i <= outputs; i++)); do
        printf 'monitor_rule=name:^HEADLESS-%d$,width:1920,height:1080,refresh:60,custom:1,x:%d,y:0\n' "$i" $(((i - 1) * 1920))
    done
    [[ -z ${MANGO_EXTRA-} ]] || printf '%s\n' "$MANGO_EXTRA"
} >"$config"

# All that Mango and what it starts are told. Nothing else, and in particular
# no way to the user's D-Bus or systemd.
environment=(
    "HOME=$run/home" "XDG_RUNTIME_DIR=$run/run" "PATH=$path" "LANG=C.UTF-8"
    "XDG_CONFIG_HOME=$run/home/.config" "XDG_CACHE_HOME=$run/home/.cache"
    "XDG_STATE_HOME=$run/home/.state" "XDG_DATA_HOME=$run/home/.data"
)
[[ -z $library ]] || environment+=("LD_LIBRARY_PATH=$library")

# The guard: asked of the very environment which Mango gets.
env -i "${environment[@]}" sh -c '[ -z "${DBUS_SESSION_BUS_ADDRESS+set}" ] && [ ! -e "$XDG_RUNTIME_DIR/bus" ] \
    && [ ! -e "$XDG_RUNTIME_DIR/systemd" ]' || die "refusing to start mango: it could reach the user's session"

# Mango runs the command after "-s" once it is up: that is how we learn its
# display and socket.
ccorral -- env -i "${environment[@]}" \
    WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS="$outputs" WLR_LIBINPUT_NO_DEVICES=1 \
    mango -s "env | grep -E '^(WAYLAND_DISPLAY|MANGO_INSTANCE_SIGNATURE|XDG_CURRENT_DESKTOP)=' >'$run/env.tmp'; mv '$run/env.tmp' '$run/env'" \
    >"$run/mango.log" 2>&1 </dev/null &
launcher=$!

fail_start() {
    sed 's/^/  mango: /' "$run/mango.log" >&2
    die "$1"
}

deadline=$((SECONDS + timeout_s))
until [[ -s $run/env ]]; do
    kill -0 "$launcher" 2>/dev/null || fail_start "mango exited during startup"
    ((SECONDS < deadline)) || fail_start "timed out waiting for mango"
    sleep 0.05
done
mapfile -t theirs <"$run/env"
environment+=("${theirs[@]}")

# Of the Mango started here: its socket is in the runtime directory of this run.
display="" socket=""
for entry in "${theirs[@]}"; do
    case $entry in
        WAYLAND_DISPLAY=*) display=${entry#*=} ;;
        MANGO_INSTANCE_SIGNATURE=*) socket=${entry#*=} ;;
    esac
done
[[ -n $display && $display != /* && -S $run/run/$display ]] || fail_start "no display of its own: $display"
[[ $socket == "$run/run"/mango-*.sock && -S $socket ]] || fail_start "no socket of its own: $socket"

# A headless Mango has no keyboard, and without one nothing can have the
# keyboard focus. One which stays.
env -i "${environment[@]}" wtype -s 3600000 -k F13 </dev/null >/dev/null 2>&1 &
sleep 0.2

# In the background, so that signals are handled while it runs. MANGO_LOG is
# what Mango says.
env -i "${environment[@]}" MANGO_LOG="$run/mango.log" MANGO_CONFIG_FILE="$config" \
    GAMESNACK_MANGO="${GAMESNACK_MANGO-}" TERM="${TERM-dumb}" "$@" <&0 &
command_pid=$!
status=0
wait "$command_pid" || status=$?
exit "$status"

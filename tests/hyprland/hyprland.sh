#!/usr/bin/env bash
# Runs a command inside a throwaway Hyprland, so that nothing shows on your
# desktop. It is a window of a niri, itself a window of a sway without a screen:
# Hyprland has a graphics device only from the compositor it is in, and needs a
# newer xdg_wm_base than sway offers. All three have their own HOME, config and
# runtime directory, and Hyprland a virtual keyboard, as it has none.
#
#   hyprland.sh -- COMMAND [ARGS...]
#
# HYPRLAND_OUTPUTS says how many monitors (1): WAYLAND-1, then HEADLESS-2, ...,
# all 1920x1080. HYPRLAND_EXTRA holds further lines for the config (Lua).
# GAMESNACK_HYPRLAND may name another Hyprland binary.
#
# A Hyprland which has a seat of its own imports variables into the user's
# systemd and stops graphical-session.target when it ends, which would end the
# session this runs in. It is therefore started without a way to a seat, to
# D-Bus or to systemd, checked here, and otherwise not at all.
#
# COMMAND gets WAYLAND_DISPLAY and HYPRLAND_INSTANCE_SIGNATURE of that Hyprland,
# and nothing of the session this runs in.
#
# Exit codes of the script itself: 64 usage, 70 session not available, 77
# Hyprland, niri or sway is missing.
set -euo pipefail

die() {
    printf 'hyprland.sh: %s\n' "$1" >&2
    exit "${2:-70}"
}

[[ ${1-} == -- && $# -ge 2 ]] || die "usage: hyprland.sh -- COMMAND [ARGS...]" 64
shift

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
timeout_s=${HYPRLAND_TIMEOUT:-20}
outputs=${HYPRLAND_OUTPUTS:-1}
[[ $outputs =~ ^[1-4]$ ]] || die "HYPRLAND_OUTPUTS must be 1 to 4" 64

hyprland=${GAMESNACK_HYPRLAND-}
[[ -n $hyprland ]] || hyprland=$(command -v Hyprland) || die "Hyprland not found" 77
for tool in hyprctl sway niri wtype ccorral jq; do
    command -v "$tool" >/dev/null || die "$tool not found" 77
done
[[ -n ${XDG_RUNTIME_DIR-} ]] || die "XDG_RUNTIME_DIR is not set"

run=""
sway=""
niri=""
launcher=""

# The processes of this run: all which have its runtime directory, and those
# which were told a file of it. sway has a file capability, which hides its
# environment.
our_pids() {
    local file pid
    [[ -n $run ]] || return 0
    for file in /proc/[0-9]*; do
        pid=${file#/proc/}
        [[ $pid != "$$" && $pid != "$BASHPID" ]] || continue
        if { tr '\0' '\n' <"$file/environ" | grep -qxF -- "XDG_RUNTIME_DIR=$run"; } 2>/dev/null ||
            { tr '\0' '\n' <"$file/cmdline" | grep -qF -- "$run/"; } 2>/dev/null; then
            if kill -0 "$pid" 2>/dev/null; then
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
    [[ -z $niri ]] || wait "$niri" 2>/dev/null
    [[ -z $sway ]] || wait "$sway" 2>/dev/null
    [[ -z $run ]] || rm -rf --one-file-system -- "${run:?}"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# It is XDG_RUNTIME_DIR for all of them, and short: Hyprland's sockets are up to
# 84 bytes below it, and a socket's path ends at 107. So not below the directory
# which tests/run.sh made.
run=$(mktemp -d "${XDG_RUNTIME_DIR%/gs-test.*}/gh.XXXXX")
mkdir -p "$run/home/.config"

# All that the compositors and what they start are told. Nothing else, and in
# particular no way to the user's D-Bus, systemd or seat.
environment=(
    "HOME=$run/home" "XDG_RUNTIME_DIR=$run" "PATH=/usr/local/bin:/usr/bin:/bin" "LANG=C.UTF-8"
    "XDG_CONFIG_HOME=$run/home/.config" "XDG_CACHE_HOME=$run/home/.cache"
    "XDG_STATE_HOME=$run/home/.state" "XDG_DATA_HOME=$run/home/.data"
    "DBUS_SYSTEM_BUS_ADDRESS=unix:path=$run/no-bus"
    # No backend of libseat has this name: no seat, so no DRM and no input, and
    # a Hyprland without a seat leaves systemd alone.
    "LIBSEAT_BACKEND=none"
    "HYPRLAND_NO_SD_VARS=1" "HYPRLAND_NO_SD_NOTIFY=1" "HYPRLAND_NO_SD_TARGET=1"
    "HYPRLAND_NO_CRASHREPORTER=1" "MANAGERPID=1"
    # For what the tests write; the caller's, so that it need not be in memory.
    "TMPDIR=${TMPDIR:-$run}"
)

# The guard: asked of the very environment which they get.
guard() {
    # shellcheck disable=SC2016  # for the inner shell
    env -i "${environment[@]}" sh -c '[ -z "${DBUS_SESSION_BUS_ADDRESS+set}" ] \
        && [ ! -e "$XDG_RUNTIME_DIR/bus" ] && [ ! -e "$XDG_RUNTIME_DIR/systemd" ] \
        && [ "$LIBSEAT_BACKEND" = none ] && [ "$HYPRLAND_NO_SD_VARS$HYPRLAND_NO_SD_TARGET$HYPRLAND_NO_SD_NOTIFY" = 111 ] \
        && [ -z "${WAYLAND_DISPLAY+set}${DISPLAY+set}${HYPRLAND_INSTANCE_SIGNATURE+set}" ] \
        && case "$HOME$XDG_CONFIG_HOME" in "$1"/*"$1"/*) true ;; *) false ;; esac' guard "$run"
}
guard || die "refusing to start Hyprland: it could reach the user's session"

deadline=$((SECONDS + timeout_s))

cat >"$run/sway.conf" <<CONF
xwayland disable
default_border none
output * resolution 1920x1080
exec printf '%s' "\$WAYLAND_DISPLAY" >"$run/sway.tmp" && mv -- "$run/sway.tmp" "$run/sway.display"
CONF
ccorral -- env -i "${environment[@]}" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
    sway -c "$run/sway.conf" >"$run/sway.log" 2>&1 </dev/null &
sway=$!

fail_sway() {
    sed 's/^/  sway: /' "$run/sway.log" >&2
    die "$1"
}
until [[ -s $run/sway.display ]]; do
    kill -0 "$sway" 2>/dev/null || fail_sway "headless sway exited during startup"
    ((SECONDS < deadline)) || fail_sway "timed out waiting for headless sway"
    sleep 0.05
done
parent=$run/$(<"$run/sway.display")
[[ -S $parent ]] || fail_sway "headless display is not a socket: $parent"

cat >"$run/niri.kdl" <<KDL
xwayland-satellite { off; }
hotkey-overlay { skip-at-startup; }
window-rule { open-fullscreen true; }
KDL
ccorral -- env -i "${environment[@]}" WAYLAND_DISPLAY="$parent" \
    niri -c "$run/niri.kdl" -- sh -c "printf '%s' \"\$WAYLAND_DISPLAY\" >'$run/niri.tmp' && mv '$run/niri.tmp' '$run/niri.display'" \
    >"$run/niri.log" 2>&1 </dev/null &
niri=$!
until [[ -s $run/niri.display ]]; do
    kill -0 "$niri" 2>/dev/null || {
        sed 's/^/  niri: /' "$run/niri.log" >&2
        die "niri exited during startup"
    }
    ((SECONDS < deadline)) || die "timed out waiting for niri"
    sleep 0.05
done
parent=$run/$(<"$run/niri.display")
[[ -S $parent ]] || die "niri's display is not a socket: $parent"

{
    cat "$here/config.lua"
    # Once it is up, this is how we learn its display and signature.
    cat <<LUA
hl.on("hyprland.start", function()
    hl.exec_cmd("env | grep -E '^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|XDG_CURRENT_DESKTOP)=' >'$run/env.tmp'; mv '$run/env.tmp' '$run/env'")
end)
LUA
    [[ -z ${HYPRLAND_EXTRA-} ]] || printf '%s\n' "$HYPRLAND_EXTRA"
} >"$run/hypr.lua"

ccorral -- env -i "${environment[@]}" WAYLAND_DISPLAY="$parent" \
    "$hyprland" --config "$run/hypr.lua" >"$run/hyprland.log" 2>&1 </dev/null &
launcher=$!

fail_start() {
    sed 's/^/  hyprland: /' "$run/hyprland.log" | tail -n 60 >&2
    die "$1"
}

until [[ -s $run/env ]]; do
    kill -0 "$launcher" 2>/dev/null || fail_start "Hyprland exited during startup"
    ((SECONDS < deadline)) || fail_start "timed out waiting for Hyprland"
    sleep 0.05
done
mapfile -t theirs <"$run/env"
environment+=("${theirs[@]}")

# Of the Hyprland started here: its sockets are in the runtime directory of this
# run.
display="" signature=""
for entry in "${theirs[@]}"; do
    case $entry in
        WAYLAND_DISPLAY=*) display=${entry#*=} ;;
        HYPRLAND_INSTANCE_SIGNATURE=*) signature=${entry#*=} ;;
    esac
done
[[ -n $display && $display != /* && -S $run/$display && $run/$display != "$parent" ]] ||
    fail_start "no display of its own: $display"
[[ -n $signature && -S $run/hypr/$signature/.socket2.sock ]] || fail_start "no sockets of its own: $signature"

hypr() {
    env -i "${environment[@]}" hyprctl "$@"
}
for ((i = 2; i <= outputs; i++)); do
    [[ $(hypr output create headless "HEADLESS-$i") == ok ]] || fail_start "no output HEADLESS-$i"
done

# Without a keyboard nothing can have the keyboard focus. One which stays.
env -i "${environment[@]}" wtype -s 3600000 -k F13 </dev/null >/dev/null 2>&1 &
sleep 0.2

# In the background, so that signals are handled while it runs. HYPRLAND_LOG is
# what Hyprland says.
env -i "${environment[@]}" HYPRLAND_LOG="$run/hyprland.log" TERM="${TERM-dumb}" "$@" <&0 &
command_pid=$!
status=0
wait "$command_pid" || status=$?
exit "$status"

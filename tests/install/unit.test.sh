#!/usr/bin/env bash
# The generated unit: odd checkout paths, systemd-analyze, and the start
# condition against the lock of "gamesnack run".
set -euo pipefail
# shellcheck source=tests/install/lib.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

analyze=$(command -v systemd-analyze) || analyze=""
# shellcheck disable=SC2016  # literal "$"
for name in "plain" "with space" 'per%cent %h' 'dol$lar ${HOME} $$' "quo'te =; &"; do
    co="$tmp/odd/$name"
    checkout "$co"
    rm -f "$link" "$unit"
    installer --install --yes
    check "$name: install" [ "$status" = 0 ]
    escaped=${co//%/%%}
    escaped=${escaped//\$/\$\$}
    check "$name: ExecStart" grep -qxF "ExecStart=/usr/bin/env bash \"$escaped/bin/gamesnack\" run" "$unit"
    check "$name: link" [ "$link" -ef "$co/bin/gamesnack" ]
    if [[ -n $analyze ]]; then
        status=0
        out=$("$analyze" --user verify "$co/build/gamesnack.service" 2>&1) || status=$?
        # Only what is said about this unit: others on the system are not ours.
        check "$name: verify" [ "$status:$(grep -c gamesnack <<<"$out")" = 0:0 ]
    fi
done

for name in 'double"quote' 'back\slash' $'new\nline'; do
    co="$tmp/refused/$name"
    checkout "$co"
    rm -f "$link" "$unit"
    installer --install --yes
    check "$name: refused" [ "$status" = 1 ]
    check "$name: says why" has "Move the checkout"
    check "$name: nothing written" absent "$unit"
    check "$name: nothing run" unlogged '^(meson|systemctl)'
done

# condition: exit status of the ExecCondition script.
condition() {
    status=0
    out=$(PATH=$tmp/bin bash "$repo/systemd/check-free.sh" 2>&1) || status=$?
}
export WAYLAND_DISPLAY=wayland-test
condition
check "free" [ "$status" = 0 ]
# The real "gamesnack run", with a qs that stays.
fake qs 'echo "crash handler off: ${QS_DISABLE_CRASH_HANDLER-no}" >>"$LOG"; exec sleep 30'
PATH=$tmp/bin bash "$repo/bin/gamesnack" run >/dev/null 2>&1 &
running=$!
for ((i = 0; i < 100; i++)); do
    grep -q '^qs ' "$LOG" && break
    sleep 0.05
done
condition
check "held: skipped" [ "$status" = 1 ]
# A crash has to end it, whatever Quickshell was built with.
check "no crash handler" logged "crash handler off: 1"
WAYLAND_DISPLAY=$XDG_RUNTIME_DIR/wayland-test condition
check "held, full display path" [ "$status" = 1 ]
WAYLAND_DISPLAY=wayland-other condition
check "another session" [ "$status" = 0 ]
kill "$running"
wait "$running" || true
condition
check "free again" [ "$status" = 0 ]

# Under which desktops systemd would start it (systemd-analyze judges the
# conditions by its own environment, so none of the user's units are touched).
[[ -n $analyze ]] || exit "$fails"
mapfile -t conditions < <(grep '^Condition' "$repo/systemd/gamesnack.service.in")
check "the unit has conditions" [ "${#conditions[@]}" -gt 1 ]
# starts yes|no WHAT VARIABLE=VALUE...: whether they hold with those alone.
starts() {
    local want=$1 what=$2 got=yes
    shift 2
    out=$(env -i "$@" "$analyze" condition "${conditions[@]}" 2>&1) || got=no
    status=$got
    check "unit: $what" [ "$got" = "$want" ]
}
starts yes "niri" WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET=/x
starts yes "mango" WAYLAND_DISPLAY=wayland-0 MANGO_INSTANCE_SIGNATURE=/x
starts yes "Hyprland" WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=abc
starts no "GNOME" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=GNOME
starts no "KDE" WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=KDE
starts no "sway" WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=sway SWAYSOCK=/x
starts no "no display" NIRI_SOCKET=/x

exit "$fails"

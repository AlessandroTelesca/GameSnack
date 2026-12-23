#!/usr/bin/env bash
# ExecCondition of gamesnack.service: exit status 1 while another GameSnack, such
# as a "gamesnack run" in a terminal, holds the lock of this session. systemd
# then skips the start, so there is no failure and no restart loop.
set -euo pipefail

[[ -n ${WAYLAND_DISPLAY-} && -n ${XDG_RUNTIME_DIR-} ]] || exit 0
display=${WAYLAND_DISPLAY#"$XDG_RUNTIME_DIR/"}
# The same name as in bin/gamesnack.
exec {fd}>>"$XDG_RUNTIME_DIR/gamesnack.${display//\//_}.lock"
status=0
flock -n "$fd" || status=$?
# Only a held lock: anything else is left for "gamesnack run" to report.
((status == 1)) || exit 0
echo "gamesnack: already running in this session, not started" >&2
exit 1

#!/usr/bin/env bash
# gamesnack-pad against SDL's virtual joysticks, with an injected clock: every
# button, labels, stick, repeat, held at connect, two pads, disconnect, wheels
# and other devices that are ignored.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
build_harness

status=0
timeout 60 "$tmp/harness" scenarios || status=$?
eq "scenarios" 0 "$status"
finish

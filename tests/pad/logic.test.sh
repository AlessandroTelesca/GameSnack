#!/usr/bin/env bash
# Deadzone, dominant axis, repeat and the held-at-start rule of gamesnack-pad,
# with an injected clock. Needs no SDL.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"
compile "$tmp/logic" "$root/tests/pad/logic.c" "$root/native/padlogic.c"

status=0
"$tmp/logic" || status=$?
eq "logic" 0 "$status"
finish

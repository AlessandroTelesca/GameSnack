#!/usr/bin/env bash
# controls.test.sh with the smallest covers: its checks of where everything is,
# in all its shapes of window, hold at that end of "cardSize" too. Exit code 77:
# skipped.
set -euo pipefail
export GAMESNACK_TEST_SETTINGS='"cardSize":0.8,"design":"classic"'
exec bash "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/controls.test.sh"

#!/usr/bin/env bash
# controls.test.sh with the design "classic": where everything is has to hold in it as
# in the default, "dms". Exit code 77: skipped.
set -euo pipefail
export GAMESNACK_TEST_SETTINGS='"design":"classic"'
exec bash "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/controls.test.sh"

#!/usr/bin/env bash
# controls.test.sh with the design "modern": where everything is has to hold in it
# too. Exit code 77: skipped.
set -euo pipefail
export GAMESNACK_TEST_SETTINGS='"design":"modern"'
exec bash "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/controls.test.sh"

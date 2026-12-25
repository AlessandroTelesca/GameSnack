#!/usr/bin/env bash
# alone.test.sh with the design "classic". The test itself has the default,
# "dms", which also looks for the files of DankMaterialShell: none are there.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
export GAMESNACK_TEST_SETTINGS='"design":"classic"'
exec bash "${self%/*}/alone.test.sh" "$@"

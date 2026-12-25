#!/usr/bin/env bash
# alone.test.sh with the design "dms", which also follows the files of
# DankMaterialShell. None are there, so it keeps looking for them.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
export GAMESNACK_TEST_SETTINGS='"design":"dms"'
exec bash "${self%/*}/alone.test.sh" "$@"

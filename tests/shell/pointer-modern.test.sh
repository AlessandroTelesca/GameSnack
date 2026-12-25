#!/usr/bin/env bash
# pointer.test.sh with the design "modern": cards of other shapes, and a row
# which reflows while the pointer rests on it. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
export GAMESNACK_TEST_SETTINGS='"design":"modern"'
exec bash "${self%/*}/pointer.test.sh" "$@"

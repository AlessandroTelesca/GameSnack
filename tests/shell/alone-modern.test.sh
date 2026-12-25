#!/usr/bin/env bash
# alone.test.sh with the design "modern": no frame at rest, also with the still
# glow of what is selected. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
export GAMESNACK_TEST_SETTINGS='"design":"modern"'
exec bash "${self%/*}/alone.test.sh" "$@"

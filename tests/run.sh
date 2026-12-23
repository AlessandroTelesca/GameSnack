#!/usr/bin/env bash
# Runs every tests/**/*.test.sh. Optional argument: only paths containing it.
set -euo pipefail

cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.."
filter=${1-}
total=0
failed=0

while IFS= read -r -d '' file; do
    [[ $file == *"$filter"* ]] || continue
    total=$((total + 1))
    if output=$(bash "$file" 2>&1 </dev/null); then
        printf 'PASS %s\n' "$file"
    else
        failed=$((failed + 1))
        printf 'FAIL %s\n' "$file"
        printf '%s\n' "$output" | sed 's/^/     /'
    fi
done < <(find tests -type f -name '*.test.sh' -print0 | sort -z)

if ((total == 0)); then
    echo "no tests found" >&2
    exit 1
fi
printf '%d test file(s), %d failed\n' "$total" "$failed"
((failed == 0))

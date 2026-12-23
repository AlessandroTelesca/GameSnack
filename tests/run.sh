#!/usr/bin/env bash
# Runs every tests/**/*.test.sh. Optional argument: only paths containing it.
# A test that exits with 77 was skipped.
set -euo pipefail

cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.."
filter=${1-}
total=0
failed=0
skipped=0

while IFS= read -r -d '' file; do
    [[ $file == *"$filter"* ]] || continue
    total=$((total + 1))
    status=0
    output=$(bash "$file" 2>&1 </dev/null) || status=$?
    case $status in
        0) printf 'PASS %s\n' "$file" ;;
        77)
            skipped=$((skipped + 1))
            printf 'SKIP %s\n' "$file"
            printf '%s\n' "$output" | sed 's/^/     /'
            ;;
        *)
            failed=$((failed + 1))
            printf 'FAIL %s\n' "$file"
            printf '%s\n' "$output" | sed 's/^/     /'
            ;;
    esac
done < <(find tests -type f -name '*.test.sh' -print0 | sort -z)

if ((total == 0)); then
    echo "no tests found" >&2
    exit 1
fi
printf '%d test file(s), %d failed, %d skipped\n' "$total" "$failed" "$skipped"
((failed == 0))

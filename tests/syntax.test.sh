#!/usr/bin/env bash
# bash -n on every shell script: *.sh, and files with a sh or bash shebang.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
checked=0
fails=0

while IFS= read -r -d '' file; do
    [[ -f $file ]] || continue
    if [[ $file != *.sh ]]; then
        first=""
        IFS= read -r first <"$file" 2>/dev/null || true
        [[ $first =~ ^'#!'.*[/[:space:]](ba)?sh([[:space:]]|$) ]] || continue
    fi
    checked=$((checked + 1))
    bash -n "$file" || fails=1
done < <(git ls-files -z --cached --others --exclude-standard)

((checked > 0)) || { echo "no shell scripts found"; exit 1; }
exit "$fails"

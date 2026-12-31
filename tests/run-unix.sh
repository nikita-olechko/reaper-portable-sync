#!/usr/bin/env bash
# Runs every macOS and Linux test file at the same time. Needs git, git-lfs and lua.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

logs="$(mktemp -d)"
trap 'rm -rf "$logs"' EXIT
pids=() names=() status=0
for file in *.test.sh; do
    bash "$file" > "$logs/$file" 2>&1 &
    pids+=("$!") names+=("$file")
done
for i in "${!pids[@]}"; do
    result=passed
    wait "${pids[i]}" || { result=FAILED; status=1; }
    echo "== ${names[i]}: $result"
    if [[ $result == FAILED ]]; then cat "$logs/${names[i]}"; else grep -E '^(ok|skipped) - ' "$logs/${names[i]}"; fi
done
exit $status

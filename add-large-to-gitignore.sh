#!/usr/bin/env bash
# Adds files over a size limit to a repository's .gitignore.
# Usage: add-large-to-gitignore.sh [repo folder] [size in GB, default 2]
set -euo pipefail

folder="${1:-.}"
limit_gb="${2:-2}"

if ! root="$(git -C "$folder" rev-parse --show-toplevel 2>/dev/null)"; then
    echo "[ERROR] Not a git repository: $folder" >&2
    exit 1
fi
limit_bytes="$(awk -v gb="$limit_gb" 'BEGIN { printf "%d", gb * 1024 * 1024 * 1024 }')"
ignore_file="$root/.gitignore"

added=0
while IFS= read -r file; do
    entry="${file#./}"
    [[ -f "$ignore_file" ]] && tr -d '\r' < "$ignore_file" | grep -qxF -- "$entry" && continue
    [[ $added -gt 0 ]] || printf '\n# Auto-added large files over %s GB\n' "$limit_gb" >> "$ignore_file"
    printf '%s\n' "$entry" >> "$ignore_file"
    echo "  - $entry"
    added=$((added + 1))
done < <(cd "$root" && find . -name .git -prune -o -type f -size +"${limit_bytes}c" -print | sort)

echo "[INFO] Added $added file(s) over $limit_gb GB to $ignore_file"

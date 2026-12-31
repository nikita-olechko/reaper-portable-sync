#!/usr/bin/env bash
# Adds a block to <REAPER>/Scripts/__startup.lua that runs this repository's startup.lua when REAPER starts.
# An existing block is replaced and everything else is kept.
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
startup_file="$(dirname "$repo_dir")/__startup.lua"
temp="$startup_file.tmp"

other=""
if [[ -f "$startup_file" ]]; then
    other="$(sed '/^-- reaper-portable-sync: start/,/^-- reaper-portable-sync: end/d' "$startup_file")"
fi
{
    if [[ -n "$other" ]]; then printf '%s\n\n' "$other"; fi
    sed "s|{{FOLDER}}|$(basename "$repo_dir")|" "$repo_dir/lib/startup-block.lua.template"
} > "$temp"

if [[ -f "$startup_file" ]] && cmp -s "$temp" "$startup_file"; then
    rm "$temp"
else
    mv "$temp" "$startup_file"
    echo "[SETUP] Registered actions to load on REAPER start ($startup_file)"
fi

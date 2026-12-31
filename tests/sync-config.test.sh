#!/usr/bin/env bash
# Tests for sync-config.sh, started through its REAPER action where possible.
set -euo pipefail
# shellcheck source=tests/sandbox.sh
source "$(dirname "${BASH_SOURCE[0]}")/sandbox.sh"

first="$(new_machine first)" second="$(new_machine second)" third="$(new_machine third)"
for scripts in "$first" "$second" "$third"; do bash "$scripts/bootstrap.sh" >/dev/null; done

sync_config() {
    printf '%s\n' "${@:2}" | run_action "$1/sync-config.lua" "$(dirname "$(dirname "$1")")" OSX64 || true
}

output="$(sync_config "$first" 1)"
check "an empty mapping is reported" grep -q "No valid mappings found" <<< "$output"

# CRLF line endings come from a config folder edited on Windows
printf 'FXChains: %s\r\nTrackTemplates: %s\r\n' "$(new_remote fx)" "$(new_remote templates)" >> "$first/config/sync-mappings.txt"
mkdir "$root/first/REAPER/FXChains"
echo chain > "$root/first/REAPER/FXChains/vocal.RfxChain"
output="$(sync_config "$first" 1)"
check "a new empty remote is synced" grep -q "Sync complete" <<< "$output"
check "existing files are pushed" remote_has fx vocal.RfxChain

cp "$first/config/sync-mappings.txt" "$second/config/"
output="$(sync_config "$second" 3 "2, 1 9")"
check "chosen sections are synced" grep -q "Sync complete" <<< "$output"
check "files reach another machine" test -f "$root/second/REAPER/FXChains/vocal.RfxChain"

cp "$first/config/sync-mappings.txt" "$third/config/"
mkdir "$root/third/REAPER/FXChains"
echo drums > "$root/third/REAPER/FXChains/drums.RfxChain"
output="$(sync_config "$third" 1)"
check "an existing folder is merged" test -f "$root/third/REAPER/FXChains/vocal.RfxChain"
check "merged files are pushed" remote_has fx drums.RfxChain

echo bass > "$root/second/REAPER/FXChains/bass.RfxChain"
git -C "$root/second/REAPER/FXChains" add .
git -C "$root/second/REAPER/FXChains" commit -qm "Unpushed commit"
output="$(sync_config "$second" 2)"
check "concurrent sync completes" grep -q "Sync complete" <<< "$output"
check "diverged folders are merged" remote_has fx bass.RfxChain

echo "Missing: file://$root/remotes/missing.git" >> "$first/config/sync-mappings.txt"
output="$(sync_config "$first" 1)"
check "a failed folder is reported" grep -q "\[FAILED\] Missing" <<< "$output"
check "the other folders still sync" test -f "$root/first/REAPER/FXChains/bass.RfxChain"

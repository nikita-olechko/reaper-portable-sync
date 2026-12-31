#!/usr/bin/env bash
# Tests for bootstrap.sh, startup.lua, add-project.lua and add-large-to-gitignore.sh.
set -euo pipefail
# shellcheck source=tests/sandbox.sh
source "$(dirname "${BASH_SOURCE[0]}")/sandbox.sh"

scripts="$(new_machine mac)"
reaper="$root/mac/REAPER"
startup="$reaper/Scripts/__startup.lua"

echo "-- existing startup code" > "$startup"
bash "$scripts/bootstrap.sh"
bash "$scripts/bootstrap.sh"
check "config is created" test -f "$scripts/config/sync-mappings.txt"
check "existing startup code is kept" grep -q "existing startup code" "$startup"
check "startup block is added once" test "$(grep -c 'sync: start' "$startup")" -eq 1

output="$(run_action "$startup" "$reaper" macOS-arm64)"
check "all actions are registered" test "$(grep -c '^ACTION: ' <<< "$output")" -eq 3
check "startup prints no errors" test -z "$(grep CONSOLE <<< "$output" || true)"

output="$(run_action "$scripts/add-project.lua" "$reaper" OSX64 my-song)"
check "project is created" grep -q "DIALOG: Project created\." <<< "$output"
check "project has no warnings" test -z "$(grep "Needs attention" <<< "$output" || true)"
check "project is pushed" remote_has reaper-projects-my-song .gitattributes
check "project is mapped" grep -q "^reaper-projects-my-song: file:" "$scripts/config/project-mappings.txt"

output="$(run_action "$scripts/add-project.lua" "$reaper" OSX64 my-song)"
check "duplicate name is rejected" grep -q "PROMPT: Name already in use" <<< "$output"

project="$reaper/Projects/reaper-projects-my-song"
printf '%02000d' 0 > "$project/big take.wav"
output="$(bash "$scripts/add-large-to-gitignore.sh" "$project" 0.000001)"
bash "$scripts/add-large-to-gitignore.sh" "$project" 0.000001 >/dev/null
check "large file is ignored once" test "$(grep -cx 'big take.wav' "$project/.gitignore")" -eq 1

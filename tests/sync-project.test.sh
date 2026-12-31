#!/usr/bin/env bash
# Tests for sync-project.sh, started through its REAPER action.
set -euo pipefail
# shellcheck source=tests/sandbox.sh
source "$(dirname "${BASH_SOURCE[0]}")/sandbox.sh"

first="$(new_machine first)" second="$(new_machine second)"
first_projects="$root/first/REAPER/Projects" second_projects="$root/second/REAPER/Projects"

sync_project() {
    printf '%s\n' "${@:2}" | run_action "$1/sync-project.lua" "$(dirname "$(dirname "$1")")" OSX64 || true
}

bash "$first/bootstrap.sh" >/dev/null
output="$(sync_project "$first" 1)"
check "an empty mapping is reported" grep -q "No projects found" <<< "$output"

config_url="$(new_remote config)"
echo "reaper-projects-song: $(new_remote reaper-projects-song)" >> "$first/config/project-mappings.txt"
git -C "$first/config" init --quiet
git -C "$first/config" add .
git -C "$first/config" commit --quiet -m "Add config"
git -C "$first/config" remote add origin "$config_url"
git -C "$first/config" push --quiet -u origin main
bash "$second/bootstrap.sh" "$config_url" >/dev/null 2>&1

output="$(sync_project "$first" "")"
check "the menu lists projects before the first sync" grep -q "1\. reaper-projects-song$" <<< "$output"
check "a new empty repository is synced" grep -q "Sync complete" <<< "$output"

head -c 300 /dev/urandom > "$first_projects/reaper-projects-song/take.wav"
output="$(sync_project "$first" 1)"
check "the last project is marked" grep -q "reaper-projects-song (last used)" <<< "$output"
check "audio is stored in Git LFS" grep -q git-lfs <(git -C "$root/remotes/reaper-projects-song.git" show main:take.wav)
output="$(sync_project "$second" 1)"
check "audio reaches another machine" cmp "$first_projects/reaper-projects-song/take.wav" "$second_projects/reaper-projects-song/take.wav"

mkdir "$first_projects/Album"
mv "$first_projects/reaper-projects-song" "$first_projects/Album/"
output="$(sync_project "$first" 1)"
check "a moved project keeps syncing" grep -q "Sync complete for Album/reaper-projects-song" <<< "$output"
check "the new path is shared" grep -q '^Album\\reaper-projects-song: file:' <(git -C "$root/remotes/config.git" show main:project-mappings.txt)

output="$(sync_project "$second" y 1)"
check "the other machine offers the move" grep -q "MOVE SUGGESTED" <<< "$output"
check "files are copied to the new folder" test -f "$second_projects/Album/reaper-projects-song/take.wav"
check "the moved copy syncs" grep -q "Sync complete for Album/reaper-projects-song" <<< "$output"

output="$(sync_project "$first" 7)"
check "an invalid choice is rejected" grep -q "Invalid selection" <<< "$output"

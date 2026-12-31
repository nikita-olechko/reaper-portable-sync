#!/usr/bin/env bash
# End-to-end tests for macOS and Linux: bootstrap.sh, startup.lua and add-project.lua.
# Usage: tests/smoke.sh   (needs git, git-lfs and lua)
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT

reaper="$root/REAPER"
scripts="$reaper/Scripts/reaper-portable-sync"
mkdir -p "$scripts" "$root/remotes" "$root/bin"
touch "$reaper/reaper.ini"
(cd "$repo_root" && tar --exclude ./.git --exclude ./config -cf - .) | tar -xf - -C "$scripts"

export GIT_CONFIG_GLOBAL="$root/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GH_STUB_ROOT="$root/remotes"
git config --global user.name "Smoke Test"
git config --global user.email "smoke@example.com"
cp "$repo_root/tests/gh-stub.sh" "$root/bin/gh"
chmod +x "$root/bin/gh"
export PATH="$root/bin:$PATH"

check() {
    local name="$1"
    shift
    if "$@" >/dev/null; then echo "ok - $name"; else echo "FAILED - $name"; exit 1; fi
}

echo "-- existing startup code" > "$reaper/Scripts/__startup.lua"
bash "$scripts/bootstrap.sh"
bash "$scripts/bootstrap.sh"
check "config is created" test -f "$scripts/config/sync-mappings.txt"
check "existing startup code is kept" grep -q "existing startup code" "$reaper/Scripts/__startup.lua"
check "startup block is added once" test "$(grep -c 'sync: start' "$reaper/Scripts/__startup.lua")" -eq 1

output="$(lua "$repo_root/tests/run-action.lua" "$reaper/Scripts/__startup.lua" "$reaper" OSX64)"
check "only add-project is registered" test "$output" = "ACTION: add-project.lua"

output="$(lua "$repo_root/tests/run-action.lua" "$scripts/add-project.lua" "$reaper" OSX64 my-song)"
echo "$output"
check "project is created" grep -q "DIALOG: Project created\." <<< "$output"
check "project has no warnings" test -z "$(grep "Needs attention" <<< "$output" || true)"
check "project is pushed" git -C "$root/remotes/reaper-projects-my-song.git" rev-parse --verify main
check "project is mapped" grep -q "^reaper-projects-my-song: file:" "$scripts/config/project-mappings.txt"

output="$(lua "$repo_root/tests/run-action.lua" "$scripts/add-project.lua" "$reaper" OSX64 my-song)"
check "duplicate name is rejected" grep -q "PROMPT: Name already in use" <<< "$output"

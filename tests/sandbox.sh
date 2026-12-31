# shellcheck shell=bash
# Builds throwaway REAPER folders and local bare repositories for the macOS and Linux tests.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="$(mktemp -d)"
# Spaces and parentheses in every path catch missing quotes
root="$root/sand (box)"
trap 'cleanup' EXIT

cleanup() {
    [[ -z "${server_pid:-}" ]] || kill "$server_pid" 2>/dev/null || true
    rm -rf "$(dirname "$root")"
}

mkdir -p "$root/remotes" "$root/bin"
export GIT_CONFIG_GLOBAL="$root/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GH_STUB_ROOT="$root/remotes"
git config --global user.name "Smoke Test"
git config --global user.email "smoke@example.com"
git config --global init.defaultBranch main
cp "$repo_root/tests/gh-stub.sh" "$root/bin/gh"
# shellcheck disable=SC2016
# Stands in for "open -a Terminal <script>"
printf '#!/usr/bin/env bash\nexec bash "$3"\n' > "$root/bin/open"
chmod +x "$root/bin/gh" "$root/bin/open"
export PATH="$root/bin:$PATH"

check() {
    local name="$1"
    shift
    if "$@" >/dev/null; then
        echo "ok - $name"
    else
        echo "FAILED - $name"
        [[ -z "${output:-}" ]] || printf '%s\n' "$output"
        exit 1
    fi
}

# Prints the scripts folder of a new REAPER folder
new_machine() {
    local scripts="$root/$1/REAPER/Scripts/reaper-portable-sync"
    mkdir -p "$scripts"
    touch "$root/$1/REAPER/reaper.ini"
    (cd "$repo_root" && tar --exclude ./.git --exclude ./config --exclude ./last-project.txt -cf - .) | tar -xf - -C "$scripts"
    printf '%s' "$scripts"
}

# Prints the URL of a new empty remote
new_remote() {
    git init --bare --quiet "$root/remotes/$1.git"
    printf 'file://%s/remotes/%s.git' "$root" "$1"
}

run_action() {
    lua "$repo_root/tests/run-action.lua" "$@" 2>&1
}

remote_has() {
    git -C "$root/remotes/$1.git" ls-tree -r --name-only main | grep -qxF "$2"
}

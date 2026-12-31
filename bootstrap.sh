#!/usr/bin/env bash
# Prepares a macOS machine: checks tools, creates or clones the config folder and registers the REAPER actions.
# Usage: ./bootstrap.sh [config-repo-url]
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scripts_dir="$(dirname "$repo_dir")"
reaper_root="$(dirname "$scripts_dir")"
config_dir="$repo_dir/config"
startup_file="$scripts_dir/__startup.lua"

fail() {
    echo "[ERROR] $1" >&2
    exit 1
}

check_requirements() {
    local tool
    for tool in git git-lfs; do
        command -v "$tool" >/dev/null || fail "Missing required tool: $tool. See the README for download links."
    done
    command -v gh >/dev/null || echo "[WARNING] GitHub CLI (gh) was not found. It is only needed to add new projects."

    if [[ "$(basename "$scripts_dir")" != "Scripts" || ! -f "$reaper_root/reaper.ini" ]]; then
        fail "This repository must be cloned into <REAPER>/Scripts. No reaper.ini was found in $reaper_root."
    fi
    echo "[OK] REAPER found at $reaper_root"
}

init_config() {
    local config_repo="$1" example target
    if [[ -n "$config_repo" ]]; then
        if [[ -d "$config_dir" ]]; then
            echo "[OK] Keeping the existing config folder ($config_dir)"
            return
        fi
        git clone "$config_repo" "$config_dir"
    fi

    mkdir -p "$config_dir"
    for example in "$repo_dir"/examples/*.example; do
        target="$config_dir/$(basename "$example" .example)"
        [[ -e "$target" ]] && continue
        cp "$example" "$target"
        echo "[SETUP] Created config/$(basename "$target")"
    done
}

# Replaces this repository's block in __startup.lua and keeps everything else
install_startup() {
    local other=""
    if [[ -f "$startup_file" ]]; then
        other="$(sed '/^-- reaper-portable-sync: start/,/^-- reaper-portable-sync: end/d' "$startup_file")"
    fi
    {
        if [[ -n "$other" ]]; then printf '%s\n\n' "$other"; fi
        sed "s|{{FOLDER}}|$(basename "$repo_dir")|" "$repo_dir/lib/startup-block.lua.template"
    } > "$startup_file.tmp"
    mv "$startup_file.tmp" "$startup_file"
    echo "[SETUP] Registered actions to load on REAPER start ($startup_file)"
}

check_requirements
init_config "${1:-}"
install_startup
echo "[DONE] Restart REAPER to load the actions."

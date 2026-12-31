#!/usr/bin/env bash
# Pulls and pushes every folder listed in config/sync-mappings.txt.
set -uo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$repo_dir/lib/common.sh"
# shellcheck source=lib/config-repo.sh
source "$repo_dir/lib/config-repo.sh"
# shellcheck source=lib/repo-sync.sh
source "$repo_dir/lib/repo-sync.sh"

mapping_file="$config_dir/sync-mappings.txt"
selected=()
failed=()

# Turns a folder that already has files into a repository and merges the remote into it
connect_existing_folder() {
    local target="$1" url="$2" path="$3" branch
    echo "Folder already contains files - connecting it to $url"
    git -C "$target" init --quiet || { error "git init failed for $target"; return 1; }
    git -C "$target" remote add origin "$url" || { error "git remote add failed for $target"; return 1; }
    if ! git -C "$target" fetch origin; then
        error "git fetch failed for $target"
        rm -rf "$target/.git"
        return 1
    fi

    branch="$(git -C "$target" ls-remote --symref origin HEAD | sed -n 's|^ref: refs/heads/\([^[:space:]]*\).*|\1|p')"
    branch="${branch:-main}"
    git -C "$target" symbolic-ref HEAD "refs/heads/$branch" ||
        { error "Failed to select branch $branch in $target"; return 1; }
    remote_is_empty "$target" && return 0

    # Attributes from the remote decide which local files go through LFS
    [[ -e "$target/.gitattributes" ]] ||
        git -C "$target" checkout "origin/$branch" -- .gitattributes >/dev/null 2>&1
    git -C "$target" add .
    git -C "$target" commit -m "Existing local files before sync" >/dev/null 2>&1

    if ! git -C "$target" merge "origin/$branch" --allow-unrelated-histories \
        -m "Merge remote $path history into existing local files"; then
        error "Failed to merge existing remote history into $target - resolve conflicts manually"
        return 1
    fi
    git -C "$target" branch --set-upstream-to="origin/$branch" "$branch" ||
        { error "Failed to set upstream tracking branch for $target"; return 1; }
}

sync_folder() {
    local path="$1" url="$2" target="$reaper_root/$1" lfs_pending=0
    echo "[SYNC] $path"

    # LFS objects are fetched separately so an unreachable LFS server cannot block git
    export GIT_LFS_SKIP_SMUDGE=1
    mkdir -p "$target" || { error "Failed to create folder: $target"; return 1; }
    if [[ ! -e "$target/.git" ]]; then
        if [[ -z "$(ls -A "$target")" ]]; then
            clone_repo "$target" "$url" || return 1
        else
            connect_existing_folder "$target" "$url" "$path" || return 1
        fi
    fi
    pull_repo "$target" "$url" --no-rebase --no-edit || return 1
    unset GIT_LFS_SKIP_SMUDGE

    run_lfs Configure "$target" "$url"
    run_lfs Download "$target" "$url"
    commit_changes "$target" "Sync $path files $(date '+%Y-%m-%d %H:%M:%S')" || return 1
    run_lfs Upload "$target" "$url"
    push_repo "$target" || return 1

    [[ $lfs_pending -eq 0 ]] && return 0
    warn "Commits were pushed, but LFS files did not fully sync for $path."
    return 1
}

run_sequential() {
    local i
    for i in "${selected[@]}"; do
        if ! sync_folder "${map_paths[i]}" "${map_urls[i]}"; then
            warn "Sync failed for ${map_paths[i]} - continuing with next section"
            failed+=("${map_paths[i]}")
        fi
        echo
    done
}

# Each folder writes to its own log, shown when it finishes
run_concurrent() {
    local logs i n pids=()
    logs="$(mktemp -d)"
    # Several login prompts at once would be unreadable
    export GIT_TERMINAL_PROMPT=0
    for i in "${selected[@]}"; do
        echo "[LAUNCH] ${map_paths[i]}"
        sync_folder "${map_paths[i]}" "${map_urls[i]}" > "$logs/$i" 2>&1 < /dev/null &
        pids+=("$!")
    done
    echo

    n=0
    for i in "${selected[@]}"; do
        wait "${pids[n]}" || failed+=("${map_paths[i]}")
        cat "$logs/$i"
        echo
        n=$((n + 1))
    done
    rm -rf "$logs"
}

select_all() {
    local i
    for ((i = 0; i < map_count; i++)); do selected+=("$i"); done
}

choose_sections() {
    local i input number chosen=" "
    echo "Available sections:"
    for ((i = 0; i < map_count; i++)); do echo "  [$((i + 1))] ${map_paths[i]}"; done
    echo
    read -r -p "Enter section numbers (comma or space separated): " input
    for number in ${input//,/ }; do
        [[ "$number" =~ ^[1-9][0-9]*$ && "$number" -le $map_count && "$chosen" != *" $number "* ]] || continue
        chosen+="$number "
        selected+=("$((number - 1))")
    done
    [[ ${#selected[@]} -gt 0 ]]
}

choose_mode() {
    local mode
    echo
    echo "Select mode for selected sections:"
    echo "  [1] Sequential"
    echo "  [2] Concurrent"
    read -r -p "Enter mode (1 or 2): " mode
    echo
    if [[ "$mode" == 2 ]]; then run_concurrent; else run_sequential; fi
}

show_summary() {
    local path
    if [[ ${#failed[@]} -eq 0 ]]; then
        echo "Sync complete."
        return 0
    fi
    echo "${red}SYNC COMPLETED WITH ERRORS"
    echo "The following sections failed to sync:"
    for path in "${failed[@]}"; do echo "  [FAILED] $path"; done
    printf '%s' "$reset"
    return 1
}

find_reaper || die "Sync was not started."
[[ -f "$mapping_file" ]] || die "Mapping file not found: $mapping_file. Run bootstrap.sh to create it."

echo "Found REAPER at: $reaper_root"
echo "Using mappings from: $mapping_file"
echo
pull_config || warn "Continuing with the local mappings"
echo

load_mappings "$mapping_file"
if [[ $map_count -eq 0 ]]; then
    echo "[INFO] No valid mappings found."
    pause
    exit 0
fi

# Register this repository's actions to load when REAPER starts
bash "$repo_dir/install-startup.sh" || warn "Could not update Scripts/__startup.lua"

echo "Select sync option:"
echo "  [1] Update all sections sequentially"
echo "  [2] Update all sections concurrently"
echo "  [3] Choose sections by number, then pick sequential or concurrent"
read -r -p "Enter option (1, 2 or 3): " option
echo
case "$option" in
    1) select_all; run_sequential ;;
    2) select_all; run_concurrent ;;
    3)
        if ! choose_sections; then
            echo "[INFO] No sections selected."
            pause
            exit 0
        fi
        choose_mode
        ;;
    *) die "Invalid option." ;;
esac

show_summary
status=$?
pause
exit $status

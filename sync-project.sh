#!/usr/bin/env bash
# Pulls and pushes one project from config/project-mappings.txt.
set -uo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$repo_dir/lib/common.sh"
# shellcheck source=lib/config-repo.sh
source "$repo_dir/lib/config-repo.sh"
# shellcheck source=lib/repo-sync.sh
source "$repo_dir/lib/repo-sync.sh"

mapping_file="$config_dir/project-mappings.txt"
last_project_file="$repo_dir/last-project.txt"

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Offers to copy a project into the subfolder another machine moved it to
offer_move() {
    local old="$1" new="$2" answer
    [[ -d "$projects_root/$old" ]] || return 0
    echo
    echo "[MOVE SUGGESTED] $(basename "$new")"
    echo "Mapping moved from: $old"
    echo "Mapping moved to  : $new"
    read -r -p "Copy all files from old folder into new subdirectory location? [y/N]: " answer
    [[ "$(lower "$answer")" == y ]] || return 0

    if ! { mkdir -p "$projects_root/$new" && cp -a "$projects_root/$old/." "$projects_root/$new/"; }; then
        error "Failed to copy files to $projects_root/$new"
        return 1
    fi
    echo "[INFO] Copy completed."
    echo "[IMPORTANT] Please delete the old folder manually when REAPER is not using it:"
    echo "  $projects_root/$old"
}

# Compares the mappings from before the pull with the current ones
handle_moves() {
    local old_paths=("${map_paths[@]+"${map_paths[@]}"}") old_count=$map_count i j
    load_mappings "$mapping_file"
    for ((i = 0; i < map_count; i++)); do
        [[ "${map_paths[i]}" == */* ]] || continue
        for ((j = 0; j < old_count; j++)); do
            [[ "$(lower "${old_paths[j]}")" == "$(lower "$(basename "${map_paths[i]}")")" ]] || continue
            offer_move "${old_paths[j]}" "${map_paths[i]}" || return 1
        done
    done
}

# Prints the only folder with this name below Projects, or nothing
find_project_folder() {
    local name="$1" matches
    matches="$(find "$projects_root" -name .git -prune -o -type d -iname "$name" -print)"
    [[ -n "$matches" ]] || return 0
    if [[ "$matches" == *$'\n'* ]]; then
        warn "Multiple folders named $name found under $projects_root. Keeping the mapped path." >&2
        return 0
    fi
    printf '%s' "${matches#"$projects_root"/}"
}

# Rewrites one path in the mapping file. Backslashes keep the file readable for the Windows scripts.
update_mapping() {
    local old="$1" new="$2" line temp="$mapping_file.tmp"
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" != \#* && "$line" == *:* && "$(normalize_path "$(trim "${line%%:*}")")" == "$old" ]]; then
            line="${new//\//\\}:${line#*:}"
        fi
        printf '%s\n' "$line"
    done < "$mapping_file" > "$temp"
    mv "$temp" "$mapping_file"
}

# Follows projects that were moved into another folder on this machine
resolve_moved_projects() {
    local i found changed=0
    for ((i = 0; i < map_count; i++)); do
        [[ -d "$projects_root/${map_paths[i]}" ]] && continue
        found="$(find_project_folder "$(basename "${map_paths[i]}")")"
        [[ -n "$found" && "$found" != "${map_paths[i]}" ]] || continue
        echo "[INFO] Updated mapping: ${map_paths[i]} > $found"
        update_mapping "${map_paths[i]}" "$found" || return 1
        map_paths[i]="$found"
        changed=1
    done
    [[ $changed -eq 0 ]] || push_config "Update project mappings $(date '+%Y-%m-%d %H:%M:%S')"
}

# Fills order with mapping indexes: projects in Projects itself first, then by path
sort_projects() {
    local i group
    order=()
    while IFS='|' read -r _ _ i; do order+=("$i"); done < <(
        for ((i = 0; i < map_count; i++)); do
            group=0
            [[ "${map_paths[i]}" == */* ]] && group=1
            printf '%s|%s|%s\n' "$group" "${map_paths[i]}" "$i"
        done | sort -f
    )
}

show_menu() {
    local n path folder current="" last="" suffix
    [[ -f "$last_project_file" ]] && last="$(normalize_path "$(trim "$(cat "$last_project_file")")")"
    echo "Select a project to sync:"
    for ((n = 0; n < map_count; n++)); do
        path="${map_paths[order[n]]}"
        folder=Root
        [[ "$path" == */* ]] && folder="${path%/*}"
        if [[ "$folder" != "$current" ]]; then
            echo
            echo "  [$folder]"
            current="$folder"
        fi
        suffix=""
        [[ "$path" == "$last" ]] && suffix=" (last used)"
        echo "  $((n + 1)). $(basename "$path")$suffix"
    done
    echo
}

track_media() {
    local target="$1" extension
    echo "Tracking WAV/MP4/MOV/GIF files with Git LFS in: $target"
    if ! git -C "$target" lfs install --local; then
        error "Failed to initialize Git LFS for $target. Ensure Git LFS is installed."
        return 1
    fi
    for extension in wav mp4 mov gif; do
        git -C "$target" lfs track "*.$extension" && continue
        error "Failed to configure Git LFS tracking for $extension files in $target"
        return 1
    done
}

sync_project() {
    local path="$1" url="$2" target="$projects_root/$1" lfs_pending=0
    echo "[SYNC] $path"

    # LFS objects are fetched separately so an unreachable LFS server cannot block git
    export GIT_LFS_SKIP_SMUDGE=1
    mkdir -p "$target" || { error "Failed to create folder: $target"; return 1; }
    if [[ ! -e "$target/.git" ]]; then clone_repo "$target" "$url" || return 1; fi
    pull_repo "$target" "$url" --ff-only || return 1
    unset GIT_LFS_SKIP_SMUDGE

    track_media "$target" || return 1
    run_lfs Configure "$target" "$url"
    run_lfs Download "$target" "$url"
    commit_changes "$target" "Sync $path files $(date '+%Y-%m-%d %H:%M:%S')" || return 1
    run_lfs Upload "$target" "$url"
    push_repo "$target" || return 1

    [[ $lfs_pending -eq 0 ]] && return 0
    echo
    warn "Commits were pushed, but LFS files did not fully sync for $path."
    warn "Sync this project again to retry. Other machines will not get those files until then."
}

find_reaper || die "Sync was not started."
projects_root="$reaper_root/Projects"
[[ -f "$mapping_file" ]] || die "Project mapping file not found: $mapping_file. Run bootstrap.sh to create it."
mkdir -p "$projects_root" || die "Failed to create Projects folder: $projects_root"

load_mappings "$mapping_file"
pull_config || die "Sync was not started."
handle_moves || die "Failed while handling project move to subdirectory."
resolve_moved_projects || die "Failed to save the updated project mappings."
[[ $map_count -gt 0 ]] || die "No projects found in $mapping_file"

echo "Found REAPER at: $reaper_root"
echo
sort_projects
show_menu
read -r -p "Enter number [1]: " choice
choice="${choice:-1}"
[[ "$choice" =~ ^[1-9][0-9]*$ && "$choice" -le $map_count ]] || die "Invalid selection."
index="${order[choice - 1]}"
project="${map_paths[index]}"

echo
sync_project "$project" "${map_urls[index]}" || die "Sync failed for $project"
printf '%s\n' "$project" > "$last_project_file"
push_config "Update config $(date '+%Y-%m-%d %H:%M:%S')" || die "The config folder was not pushed."

echo
echo "Sync complete for $project."
pause

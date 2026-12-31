# shellcheck shell=bash
# Git steps shared by the config and project sync. Needs common.sh.

run_lfs() {
    bash "$repo_dir/lfs/lfs-server.sh" "$1" "$2" "$3" || lfs_pending=1
}

# Only a remote that answers without any branch counts as empty; an unreachable one fails in the pull instead
remote_is_empty() {
    git -C "$1" ls-remote --heads --exit-code origin >/dev/null 2>&1
    [[ $? -eq 2 ]]
}

clone_repo() {
    local target="$1" url="$2"
    echo "Cloning $url into $target"
    git clone "$url" "$target" && return 0
    error "git clone failed for $target"
    return 1
}

# Usage: pull_repo <folder> <url> [git pull options]
pull_repo() {
    local target="$1" url="$2"
    shift 2
    if remote_is_empty "$target"; then
        echo "Remote is empty - the first push will create its branch: $url"
        return 0
    fi
    echo "Pulling latest changes in: $target"
    git -C "$target" pull "$@" && return 0
    error "git pull failed for $target"
    return 1
}

commit_changes() {
    local target="$1" message="$2"
    echo "Staging changes in: $target"
    git -C "$target" add . || { error "git add failed for $target"; return 1; }
    if git -C "$target" diff --cached --quiet; then
        echo "No local changes to commit in: $target"
        return 0
    fi
    echo "Committing changes: $message"
    git -C "$target" commit -m "$message" && return 0
    error "git commit failed for $target"
    return 1
}

push_repo() {
    local target="$1"
    if ! git -C "$target" rev-parse --verify --quiet HEAD >/dev/null; then
        echo "Nothing to push yet in: $target"
        return 0
    fi
    # LFS is handled separately; --no-verify stops its pre-push hook from blocking the commits
    echo "Pushing changes in: $target"
    git -C "$target" push --no-verify -u origin HEAD && return 0
    error "git push failed for $target"
    return 1
}

# shellcheck shell=bash
# Pulls or pushes the config folder when it is a git repository with an origin remote. Needs common.sh.

has_config_remote() {
    if [[ ! -e "$config_dir/.git" ]]; then
        echo "[INFO] The config folder is not a git repository - mappings stay on this machine."
        return 1
    fi
    git -C "$config_dir" remote get-url origin >/dev/null 2>&1 && return 0
    echo "[INFO] The config repository has no origin remote - mappings stay on this machine."
    return 1
}

pull_config() {
    has_config_remote || return 0
    echo "Pulling latest config in: $config_dir"
    git -C "$config_dir" pull --rebase --autostash && return 0
    error "git pull failed for the config repository: $config_dir"
    return 1
}

push_config() {
    local message="$1"
    has_config_remote || return 0
    git -C "$config_dir" add . || { error "git add failed for the config repository: $config_dir"; return 1; }
    if ! git -C "$config_dir" diff --cached --quiet; then
        echo "Committing config changes: $message"
        git -C "$config_dir" commit -m "$message" ||
            { error "git commit failed for the config repository: $config_dir"; return 1; }
    fi
    git -C "$config_dir" push && return 0
    error "git push failed for the config repository: $config_dir"
    return 1
}

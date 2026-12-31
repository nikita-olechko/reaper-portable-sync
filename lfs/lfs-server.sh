#!/usr/bin/env bash
# Moves a repo's Git LFS objects to and from their server.
# Uses the repo's own remote (GitHub) by default, or the Gitea server set in config/settings.ini.
#   Configure: enables LFS and, with a Gitea server, points .lfsconfig at it (local only, no network)
#   Download:  fetches LFS objects for the current checkout
#   Upload:    uploads every local LFS object the server is missing
# Usage: lfs-server.sh <Configure|Download|Upload> <repo folder> <repo name or URL>
# Exit 1 means LFS objects did not transfer. Git commits can still be pushed.
set -uo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
source "$repo_dir/lib/common.sh"

action="$1" target="$2" repo="$(trim "$3")"
settings="$config_dir/settings.ini"
server="" owner=""
if [[ -f "$settings" ]]; then
    server="$(git config -f "$settings" --get lfs.server)"
    owner="$(git config -f "$settings" --get lfs.owner)"
fi
if [[ -n "$server" && -z "$owner" ]]; then
    warn "lfs.server is set but lfs.owner is not. Add your Gitea user name to $settings."
    exit 1
fi
server="${server%/}"
repo="${repo%/}"
repo_name="$(basename "${repo##*[/\\]}" .git)"
lfs_url="$server/$owner/$repo_name.git/info/lfs"
api_url="$server/api/v1"

configure() {
    local file="$target/.lfsconfig"
    git -C "$target" lfs install --local >/dev/null
    [[ -n "$server" ]] || return 0
    [[ -f "$file" && "$(git config -f "$file" --get lfs.url)" == "$lfs_url" ]] && return 0
    git config -f "$file" lfs.url "$lfs_url"
    echo "[LFS] Using $lfs_url"
}

# Prints the HTTP status, or 000 without an answer. The login goes in on stdin to stay out of the process list.
api_status() {
    local token="$1"
    shift
    printf 'header = "Authorization: Basic %s"\n' "$token" |
        curl -s -o /dev/null -m 15 -w '%{http_code}' -K - "$@"
}

# Git LFS needs an empty Gitea repo of the same name to store objects under
ensure_gitea_repo() {
    local host="${server#*://}" credential user pass token status
    credential="$(printf 'protocol=%s\nhost=%s\n\n' "${server%%://*}" "${host%%/*}" | git credential fill)"
    if [[ -z "$credential" ]]; then
        warn "No Gitea login available."
        return 1
    fi
    user="$(sed -n 's/^username=//p' <<< "$credential")"
    pass="$(sed -n 's/^password=//p' <<< "$credential")"
    token="$(printf '%s:%s' "$user" "$pass" | base64 | tr -d '\r\n')"

    status="$(api_status "$token" "$api_url/repos/$owner/$repo_name")"
    if [[ "$status" == 404 ]]; then
        echo "[LFS] Creating Gitea repo $owner/$repo_name"
        status="$(api_status "$token" -H 'Content-Type: application/json' \
            -d "{\"name\":\"$repo_name\",\"private\":true,\"auto_init\":false}" "$api_url/user/repos")"
    fi

    case "$status" in
        2??) printf '%s\n\n' "$credential" | git credential approve ;;
        401)
            printf '%s\n\n' "$credential" | git credential reject
            warn "Gitea rejected the login. It will be asked for again on the next sync."
            return 1
            ;;
        *)
            warn "Could not prepare Gitea repo $owner/$repo_name (HTTP $status)."
            return 1
            ;;
    esac
}

transfer() {
    case "$action" in
        Download) git -C "$target" lfs pull ;;
        # Older objects may exist only on another machine, so missing ones must not block the rest
        Upload) git -C "$target" -c lfs.allowincompletepush=true lfs push --all origin ;;
        *) error "Unknown LFS action: $action"; return 1 ;;
    esac
}

if [[ "$action" == Configure ]]; then
    configure
    exit 0
fi

[[ -n "$(git -C "$target" lfs ls-files 2>/dev/null)" ]] || exit 0

if [[ -n "$server" ]]; then
    if ! curl -sf -m 5 -o /dev/null "$api_url/version"; then
        warn "LFS $action skipped: $server is unreachable."
        exit 1
    fi
    ensure_gitea_repo || exit 1
fi

transfer && exit 0
warn "LFS $action did not finish for $repo_name."
exit 1

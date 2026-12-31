# shellcheck shell=bash
# Shared helpers for the macOS sync scripts. Sourced after repo_dir is set.

# Apps started from Finder do not have Homebrew on their PATH
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

config_dir="$repo_dir/config"

if [[ -t 1 ]]; then
    red=$'\033[91m' yellow=$'\033[93m' reset=$'\033[0m'
else
    red='' yellow='' reset=''
fi

error() { echo "${red}[ERROR] $1${reset}" >&2; }
warn() { echo "${yellow}[WARNING] $1${reset}"; }

# Keeps the Terminal window open until a key is pressed
pause() {
    [[ -t 0 ]] || return 0
    read -r -n 1 -s -p "Press any key to continue . . . "
    echo
}

die() {
    error "$1"
    pause
    exit 1
}

trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    printf '%s' "${value%"${value##*[![:space:]]}"}"
}

# Mappings are shared with Windows, so paths may use backslashes
normalize_path() {
    local value="${1//\\//}"
    while [[ "$value" == /* ]]; do value="${value#/}"; done
    while [[ "$value" == */ ]]; do value="${value%/}"; done
    printf '%s' "$value"
}

# Sets reaper_root to the REAPER resource folder that contains this repository, unless REAPER_ROOT names another one
find_reaper() {
    reaper_root="${REAPER_ROOT:-$(cd "$repo_dir/../.." && pwd)}"
    [[ -f "$reaper_root/reaper.ini" ]] && return 0
    error "No REAPER install found at: $reaper_root"
    error "Clone this repository into the Scripts folder of a REAPER install, or set REAPER_ROOT."
    return 1
}

# Fills map_paths, map_urls and map_count from a mapping file
# shellcheck disable=SC2034
load_mappings() {
    local line path url
    map_paths=() map_urls=() map_count=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == \#* || "$line" != *:* ]] && continue
        path="$(normalize_path "$(trim "${line%%:*}")")"
        url="$(trim "${line#*:}")"
        [[ -n "$path" && -n "$url" ]] || continue
        map_paths[map_count]="$path"
        map_urls[map_count]="$url"
        map_count=$((map_count + 1))
    done < "$1"
}

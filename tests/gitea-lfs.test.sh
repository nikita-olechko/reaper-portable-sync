#!/usr/bin/env bash
# Tests Git LFS storage on a real, throwaway Gitea server. Skipped unless GITEA_BIN names a gitea executable.
set -euo pipefail
if [[ -z "${GITEA_BIN:-}" ]]; then
    echo "skipped - GITEA_BIN is not set"
    exit 0
fi
# shellcheck source=tests/sandbox.sh
source "$(dirname "${BASH_SOURCE[0]}")/sandbox.sh"

port="${GITEA_PORT:-30999}" server="http://127.0.0.1:${GITEA_PORT:-30999}"
data="$(dirname "$root")/gitea"
mkdir -p "$data"
command -v cygpath >/dev/null && data="$(cygpath -m "$data")"
cat > "$data/app.ini" <<INI
RUN_MODE = prod
WORK_PATH = $data
[server]
HTTP_ADDR = 127.0.0.1
HTTP_PORT = $port
ROOT_URL = $server/
LFS_START_SERVER = true
DISABLE_SSH = true
OFFLINE_MODE = true
[database]
DB_TYPE = sqlite3
PATH = $data/gitea.db
[security]
INSTALL_LOCK = true
[log]
LEVEL = Error
INI
gitea() { "$GITEA_BIN" "$@" --config "$data/app.ini"; }
gitea migrate >/dev/null
gitea admin user create --username studio --password 'Test-pass-1' --email studio@example.com --admin --must-change-password=false >/dev/null

first="$(new_machine first)" second="$(new_machine second)"
song="$root/first/REAPER/Projects/reaper-projects-song"
for scripts in "$first" "$second"; do bash "$scripts/bootstrap.sh" >/dev/null; done
echo "reaper-projects-song: $(new_remote reaper-projects-song)" >> "$first/config/project-mappings.txt"
printf '[lfs]\n\tserver = %s/\n\towner = studio\n' "$server" > "$first/config/settings.ini"
cp "$first"/config/* "$second/config/"

store="$(dirname "$root")/credentials"
git config --global credential.helper "store --file='$store'"
sync_project() { bash "$1/sync-project.sh" 2>&1 <<< 1 || true; }

sync_project "$first" >/dev/null
head -c 5000 /dev/urandom > "$song/take.wav"
output="$(sync_project "$first")"
check "an unreachable server only warns" grep -q "is unreachable" <<< "$output"
check "commits are pushed without the server" remote_has reaper-projects-song take.wav

"$GITEA_BIN" web --config "$data/app.ini" >/dev/null 2>&1 &
server_pid=$!
for _ in $(seq 60); do curl -sf -o /dev/null "$server/api/v1/version" && break; sleep 0.5; done

echo "http://studio:wrong@127.0.0.1:$port" > "$store"
output="$(sync_project "$first")"
check "a wrong login is reported" grep -q "Gitea rejected the login" <<< "$output"
check "a wrong login is forgotten" test -z "$(cat "$store")"

echo "http://studio:Test-pass-1@127.0.0.1:$port" > "$store"
output="$(sync_project "$first")"
check "the Gitea repository is created" grep -q "Creating Gitea repo studio/reaper-projects-song" <<< "$output"
check "the missed audio is uploaded" test -z "$(grep WARNING <<< "$output" || true)"

output="$(sync_project "$second")"
check "audio comes back from Gitea" cmp "$song/take.wav" "$root/second/REAPER/Projects/reaper-projects-song/take.wav"

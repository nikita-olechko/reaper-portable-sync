#!/usr/bin/env bash
# Stand-in for the GitHub CLI that keeps bare repositories in $GH_STUB_ROOT.
# Supports: --version, repo view <name> [--json url ...], repo create <name> ...
set -euo pipefail

[[ "${1:-}" == "--version" ]] && { echo "gh version 0.0.0"; exit 0; }
repo="$GH_STUB_ROOT/$3"
case "$2" in
    view)
        [[ -d "$repo.git" ]] || exit 1
        echo "file://$repo"
        ;;
    create) git init --bare --quiet --initial-branch=main "$repo.git" ;;
    *) exit 2 ;;
esac

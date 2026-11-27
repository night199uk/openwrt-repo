#!/bin/sh
# Serve a generated repository for local router testing.
#
# Usage:
#   scripts/serve-repo.sh [repo-directory]
#
# The default port is 8000; override with PORT.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
REPO_DIR=${1:-"$ROOT_DIR/repo"}
PORT=${PORT:-8000}

[ -d "$REPO_DIR" ] || {
	echo "error: repository directory not found: $REPO_DIR" >&2
	echo "run scripts/make-repo.sh first" >&2
	exit 1
}

command -v python3 >/dev/null 2>&1 || {
	echo 'error: python3 is required to serve the repository' >&2
	exit 1
}

printf 'Serving %s on http://0.0.0.0:%s/\n' "$REPO_DIR" "$PORT"
printf 'landing page: %s\n' "http://<router-visible-host>:$PORT/"
printf 'apk feed:     %s\n' "http://<router-visible-host>:$PORT/snapshot/apk/packages.adb"
printf 'opkg feed:    %s\n' "http://<router-visible-host>:$PORT/24.10/opkg"
cd "$REPO_DIR"
exec python3 -m http.server "$PORT" --bind 0.0.0.0

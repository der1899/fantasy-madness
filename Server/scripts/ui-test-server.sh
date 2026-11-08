#!/bin/zsh
# Starts a throwaway server for the app's UI tests on port 8081, with its own
# database (Server/ui-tests.sqlite, git-ignored). Never touches the everyday
# server on 8080 or fantasy-madness.sqlite.
#
#   Server/scripts/ui-test-server.sh          # start (Ctrl-C to stop)
#   Server/scripts/ui-test-server.sh --fresh  # delete the test database first
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

if lsof -nP -iTCP:8081 -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port 8081 is already in use; stop that process first." >&2
    exit 1
fi
if [[ "${1:-}" == "--fresh" ]]; then
    rm -f ui-tests.sqlite ui-tests.sqlite-shm ui-tests.sqlite-wal
fi

swift build
DATABASE_PATH=ui-tests.sqlite SIMULATION_MODE=true exec "$(swift build --show-bin-path)/App" serve --hostname 127.0.0.1 --port 8081

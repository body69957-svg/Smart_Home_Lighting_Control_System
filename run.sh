#!/usr/bin/env bash
#
# LumaHome - Smart Home Lighting Control System
# Launcher for SWI-Prolog HTTP server + GUI
#
set -euo pipefail

# 1. Detect project directory (directory containing this script)
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$SCRIPT_DIR"

PORT="${PORT:-8080}"
SERVER_FILE="$SCRIPT_DIR/Prolog/server.pl"

echo "======================================================================"
echo " LumaHome - Smart Home Lighting Control System"
echo "======================================================================"
echo "Project directory : $SCRIPT_DIR"
echo "Prolog server     : $SERVER_FILE"
echo "Port              : $PORT"
echo

if ! command -v swipl >/dev/null 2>&1; then
  echo "ERROR: SWI-Prolog (swipl) is not installed or not in PATH." >&2
  echo "Install it on Ubuntu with:" >&2
  echo "  sudo apt update && sudo apt install swi-prolog" >&2
  exit 1
fi

if [[ ! -f "$SERVER_FILE" ]]; then
  echo "ERROR: Prolog server file not found: $SERVER_FILE" >&2
  exit 1
fi

if [[ ! -f "$SCRIPT_DIR/GUI/index.html" ]]; then
  echo "ERROR: GUI entry point not found: $SCRIPT_DIR/GUI/index.html" >&2
  exit 1
fi

if command -v ss >/dev/null 2>&1 && ss -ltnH "sport = :${PORT}" | grep -q .; then
  echo "ERROR: Port $PORT is already in use." >&2
  echo "Stop the other process or launch with: PORT=8081 ./run.sh" >&2
  exit 1
fi

echo "Starting SWI-Prolog server..."
echo "Open the dashboard at: http://localhost:${PORT}"
echo "Press Ctrl+C to stop."
echo

# Keep the SWI-Prolog process alive while the HTTP server threads handle requests.
# thread_get_message/1 blocks until the process is interrupted (Ctrl+C).
exec swipl -q -s "$SERVER_FILE" -g "start_server(${PORT}), thread_get_message(_)"

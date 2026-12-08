#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "Starting ZombiesPC Dedicated Home Server..."
exec "${SCRIPT_DIR}/ZombiesPC_Server.x86_64" --headless -- --dedicated "$@"

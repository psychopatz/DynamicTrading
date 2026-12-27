#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$HOME/.local/bin:${PATH:-}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="$HOME/.cache/dynamictrading_sandbox_launch.log"
mkdir -p "$(dirname "$LOG_FILE")"

if [ "$#" -eq 0 ]; then
    exec python3 "$DIR/trading_sandbox.py" --gui 2>"$LOG_FILE"
fi

exec python3 "$DIR/trading_sandbox.py" "$@"

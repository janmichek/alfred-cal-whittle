#!/bin/bash
# Alfred entry point: Alfred runs scripts with a minimal PATH, so add the
# usual binary locations, then hand off to the Python app.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
export PATH="${EXTRA_PATH:-/opt/homebrew/bin:/usr/local/bin}:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
exec "${PYTHON_BIN:-python3}" "$SCRIPT_DIR/cal_handler.py" "$@"

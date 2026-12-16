#!/bin/bash
# Alfred entry point: Alfred runs scripts with a minimal PATH, so add the
# usual binary locations, then hand off to the TypeScript app (Node runs
# TypeScript natively via type stripping).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
export PATH="${EXTRA_PATH:-/opt/homebrew/bin:/usr/local/bin}:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
exec "${NODE_BIN:-node}" "$SCRIPT_DIR/cal_handler.ts" "$@"

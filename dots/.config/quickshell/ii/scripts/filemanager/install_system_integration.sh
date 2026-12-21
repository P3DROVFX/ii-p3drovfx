#!/usr/bin/env bash
# Opt-in, 100% reversible system integration manager for Expressive File Manager (Phase 14B/C).
# Delegates to system_integration.py and outputs structured JSON.
set -euo pipefail
SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
exec python3 "$SCRIPT_DIR/system_integration.py" "$@"

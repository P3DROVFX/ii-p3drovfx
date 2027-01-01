#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="${ILLOGICAL_IMPULSE_VIRTUAL_ENV:-${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/.venv}"
VENV_DIR="${VENV_DIR/#\~/$HOME}"

if [[ -x "$VENV_DIR/bin/python3" ]]; then
    exec "$VENV_DIR/bin/python3" "$SCRIPT_DIR/token_from_key.py" "$@"
else
    exec python3 "$SCRIPT_DIR/token_from_key.py" "$@"
fi

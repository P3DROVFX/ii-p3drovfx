#!/usr/bin/env bash
# ii Text Editor — Standalone single-instance launcher.
#
# Usage:
#   launch.sh [OPTIONS] [PATH_OR_URI ...]
#
# Options:
#   --new                   Open a new untitled document
#   --floating              Force floating centered window on Hyprland
#   --tiling                Force tiled window on Hyprland
#   -h, --help              Show this help

set -euo pipefail

SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CANONICAL_ENTRY="$HOME/.config/quickshell/ii/apps/texteditor.qml"
REAL_ENTRY="$REPO_ROOT/apps/texteditor.qml"
if [[ -f "$CANONICAL_ENTRY" ]]; then
    ENTRY="$CANONICAL_ENTRY"
else
    ENTRY="$REAL_ENTRY"
fi

if [[ ! -f "$ENTRY" ]]; then
    echo "ii-texteditor: entrypoint not found: $ENTRY" >&2
    exit 1
fi

decode_uri_or_path() {
    local raw="$1"
    if [[ -z "$raw" ]]; then
        printf '%s' ""
        return 0
    fi
    if [[ "$raw" == file://* ]]; then
        python3 - "$raw" <<'PY'
import sys, urllib.parse
u = urllib.parse.urlsplit(sys.argv[1])
p = urllib.parse.unquote(u.path or "")
print(p, end="")
PY
        return 0
    fi
    if [[ "$raw" == "~" ]]; then
        printf '%s' "$HOME"
        return 0
    elif [[ "$raw" == "~/"* ]]; then
        printf '%s/%s' "$HOME" "${raw#\~/}"
        return 0
    fi
    if [[ "$raw" != /* && "$raw" != *"://"* ]]; then
        printf '%s/%s' "$PWD" "$raw"
        return 0
    fi
    printf '%s' "$raw"
}

NEW_DOC=0
WINDOW_MODE=""
TARGETS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --new)
            NEW_DOC=1
            shift
            ;;
        --floating)
            WINDOW_MODE="floating"
            shift
            ;;
        --tiling)
            WINDOW_MODE="tiling"
            shift
            ;;
        -h|--help)
            sed -n '2,13p' "$SELF_PATH" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        --)
            shift
            while [[ $# -gt 0 ]]; do
                TARGETS+=("$(decode_uri_or_path "$1")")
                shift
            done
            ;;
        -*)
            echo "ii-texteditor: unknown option: $1" >&2
            exit 2
            ;;
        *)
            TARGETS+=("$(decode_uri_or_path "$1")")
            shift
            ;;
    esac
done

# 1. Try reusing running single instance via IPC
try_ipc() {
    if [[ $NEW_DOC -eq 1 && ${#TARGETS[@]} -eq 0 ]]; then
        qs -p "$ENTRY" ipc call texteditor newDocument >/dev/null 2>&1
        return $?
    fi
    if [[ ${#TARGETS[@]} -eq 0 ]]; then
        qs -p "$ENTRY" ipc call texteditor open "" >/dev/null 2>&1
        return $?
    fi
    if [[ ${#TARGETS[@]} -eq 1 ]]; then
        qs -p "$ENTRY" ipc call texteditor open "${TARGETS[0]}" >/dev/null 2>&1
        return $?
    fi
    local paths_json
    paths_json="$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "${TARGETS[@]}")"
    qs -p "$ENTRY" ipc call texteditor openMany "$paths_json" >/dev/null 2>&1
    return $?
}

if try_ipc; then
    exit 0
fi

# 2. Respect textEditorApp.openFloating from config.json
if [[ -z "$WINDOW_MODE" ]]; then
    CFG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
    IS_FLOAT="true"
    if [[ -f "$CFG_FILE" ]]; then
        if command -v jq >/dev/null 2>&1; then
            IS_FLOAT="$(jq -r 'if (.textEditorApp | type) == "object" and (.textEditorApp | has("openFloating")) then (if .textEditorApp.openFloating then "true" else "false" end) else "true" end' "$CFG_FILE" 2>/dev/null || echo "true")"
        else
            IS_FLOAT="$(python3 - "$CFG_FILE" <<'PY' 2>/dev/null || echo "true"
import json, sys
try:
    data = json.load(open(sys.argv[1], "r", encoding="utf-8"))
    te = data.get("textEditorApp")
    if isinstance(te, dict) and "openFloating" in te:
        print("true" if bool(te["openFloating"]) else "false")
    else:
        print("true")
except Exception:
    print("true")
PY
)"
        fi
    fi
    if [[ "$IS_FLOAT" == "true" ]]; then
        WINDOW_MODE="floating"
    else
        WINDOW_MODE="tiling"
    fi
fi

# 3. Build initial paths JSON
INIT_PATHS_JSON="[]"
if [[ ${#TARGETS[@]} -gt 0 ]]; then
    INIT_PATHS_JSON="$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "${TARGETS[@]}")"
fi

# 4. Launch fresh process
launch_new_instance() {
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null 2>&1; then
        local rule_prefix
        if [[ "$WINDOW_MODE" == "floating" ]]; then
            rule_prefix="[float; center]"
        else
            rule_prefix="[tile]"
        fi

        local -a parts=("env" "II_TE_INITIAL_PATHS=$INIT_PATHS_JSON")
        if [[ $NEW_DOC -eq 1 ]]; then
            parts+=("II_TE_FORCE_NEW=1")
        fi
        parts+=("qs" "-p" "$ENTRY")

        local plain_cmd="$rule_prefix"
        local p
        for p in "${parts[@]}"; do
            plain_cmd+=" ${p@Q}"
        done

        local lua_escaped="${plain_cmd//\\/\\\\}"
        lua_escaped="${lua_escaped//\"/\\\"}"
        local lua_call="hl.dsp.exec_cmd(\"${lua_escaped}\")"

        if hyprctl dispatch "$lua_call" 2>/dev/null | grep -qi '^ok'; then
            return 0
        fi
        if hyprctl dispatch exec "$plain_cmd" 2>/dev/null | grep -qi '^ok'; then
            return 0
        fi
    fi

    env II_TE_INITIAL_PATHS="$INIT_PATHS_JSON" \
        II_TE_FORCE_NEW="$NEW_DOC" \
        setsid -f qs -p "$ENTRY" >/dev/null 2>&1 </dev/null
}

launch_new_instance

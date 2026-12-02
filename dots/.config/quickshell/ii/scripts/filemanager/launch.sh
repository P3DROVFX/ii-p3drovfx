#!/usr/bin/env bash
# Expressive File Manager — Shell-independent smart launcher (Phase 14A).
#
# By default, launches a new independent File Manager window (supports multiple
# simultaneous instances) while respecting `fileManagerApp.openFloating` from
# `~/.config/illogical-impulse/config.json` (Settings -> Apps & overlays).
#
# Reuses an existing instance via IPC when `--reuse`, `--new-tab`, `--select`,
# or `--properties` is requested (e.g. FileManager1 "Show in folder" or New Tab).
#
# Usage:
#   launch.sh [OPTIONS] [PATH_OR_URI ...]
#
# Options:
#   --new-window            Always open a new window (default)
#   --reuse                 Reuse an existing running instance via IPC if available
#   --new-tab               Open target(s) in new tab(s) (reuses running instance)
#   --select <path|uri>     Open parent folder and highlight/scroll to target item
#   --properties <path|uri> Open parent folder, highlight target, and pin DetailsPanel
#   --floating              Force floating centered window on Hyprland
#   --tiling                Force tiled window on Hyprland
#   -h, --help              Show this help

set -euo pipefail

SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CANONICAL_ENTRY="$HOME/.config/quickshell/ii/apps/filemanager.qml"
REAL_ENTRY="$REPO_ROOT/apps/filemanager.qml"
if [[ -f "$CANONICAL_ENTRY" ]]; then
    ENTRY="$CANONICAL_ENTRY"
else
    ENTRY="$REAL_ENTRY"
fi

if [[ ! -f "$ENTRY" ]]; then
    echo "ii-filemanager: entrypoint not found: $ENTRY" >&2
    exit 1
fi

decode_uri_or_path() {
    local raw="$1"
    if [[ -z "$raw" ]]; then
        printf '%s' ""
        return 0
    fi
    case "$raw" in
        home|recent|starred|trash|repos|games|rules|spacelens|workspaces|settings|smart:*|tag:*)
            printf '%s' "$raw"
            return 0
            ;;
        downloads|Downloads)
            if command -v xdg-user-dir >/dev/null 2>&1; then
                xdg-user-dir DOWNLOAD 2>/dev/null || printf '%s/Downloads' "$HOME"
            else
                printf '%s/Downloads' "$HOME"
            fi
            return 0
            ;;
    esac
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

NEW_TAB=0
REUSE_EXISTING=0
FORCE_NEW_WINDOW=0
SELECT_PATH=""
PROPERTIES_PATH=""
WINDOW_MODE=""   # "" (auto from Apps & overlays config.json) | "floating" | "tiling"
TARGETS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --new-window)
            FORCE_NEW_WINDOW=1
            shift
            ;;
        --reuse)
            REUSE_EXISTING=1
            shift
            ;;
        --new-tab)
            NEW_TAB=1
            REUSE_EXISTING=1
            shift
            ;;
        --select)
            if [[ $# -lt 2 ]]; then
                echo "ii-filemanager: --select requires a path" >&2
                exit 2
            fi
            SELECT_PATH="$(decode_uri_or_path "$2")"
            REUSE_EXISTING=1
            shift 2
            ;;
        --select=*)
            SELECT_PATH="$(decode_uri_or_path "${1#--select=}")"
            REUSE_EXISTING=1
            shift
            ;;
        --properties)
            if [[ $# -lt 2 ]]; then
                echo "ii-filemanager: --properties requires a path" >&2
                exit 2
            fi
            PROPERTIES_PATH="$(decode_uri_or_path "$2")"
            REUSE_EXISTING=1
            shift 2
            ;;
        --properties=*)
            PROPERTIES_PATH="$(decode_uri_or_path "${1#--properties=}")"
            REUSE_EXISTING=1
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
            sed -n '2,23p' "$SELF_PATH" | sed 's/^# \{0,1\}//'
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
            echo "ii-filemanager: unknown option: $1" >&2
            exit 2
            ;;
        *)
            TARGETS+=("$(decode_uri_or_path "$1")")
            shift
            ;;
    esac
done

# Respect `fileManagerApp.openFloating` from Settings -> Apps & overlays (config.json).
# Default matches modules/common/Config.qml (`openFloating: true`).
if [[ -z "$WINDOW_MODE" ]]; then
    CFG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
    IS_FLOAT="$(python3 - "$CFG_FILE" <<'PY' 2>/dev/null || echo "true"
import json, os, sys
cfg = sys.argv[1]
if not os.path.isfile(cfg):
    print("true")
    raise SystemExit(0)
try:
    data = json.load(open(cfg, "r", encoding="utf-8"))
    fm = data.get("fileManagerApp")
    if isinstance(fm, dict) and "openFloating" in fm:
        print("true" if bool(fm["openFloating"]) else "false")
    else:
        print("true")
except Exception:
    print("true")
PY
)"
    if [[ "$IS_FLOAT" == "true" ]]; then
        WINDOW_MODE="floating"
    else
        WINDOW_MODE="tiling"
    fi
fi

# 1. Reuse an already-running instance via IPC ONLY when explicitly requested
#    (`--reuse`, `--new-tab`, `--select`, `--properties`) and not `--new-window`.
try_ipc() {
    if [[ -n "$PROPERTIES_PATH" ]]; then
        qs -p "$ENTRY" ipc call filemanager showProperties "$PROPERTIES_PATH" >/dev/null 2>&1
        return $?
    fi
    if [[ -n "$SELECT_PATH" ]]; then
        qs -p "$ENTRY" ipc call filemanager revealItem "$SELECT_PATH" >/dev/null 2>&1
        return $?
    fi
    if [[ ${#TARGETS[@]} -eq 0 ]]; then
        if [[ $NEW_TAB -eq 1 ]]; then
            qs -p "$ENTRY" ipc call filemanager openTab "home" >/dev/null 2>&1
        else
            qs -p "$ENTRY" ipc call filemanager open "" >/dev/null 2>&1
        fi
        return $?
    fi
    local first="${TARGETS[0]}"
    local method="open"
    [[ $NEW_TAB -eq 1 ]] && method="openTab"
    qs -p "$ENTRY" ipc call filemanager "$method" "$first" >/dev/null 2>&1 || return 1
    local i
    for (( i = 1; i < ${#TARGETS[@]}; i++ )); do
        qs -p "$ENTRY" ipc call filemanager openTab "${TARGETS[$i]}" >/dev/null 2>&1 || true
    done
    return 0
}

if [[ $REUSE_EXISTING -eq 1 && $FORCE_NEW_WINDOW -eq 0 ]]; then
    if try_ipc; then
        exit 0
    fi
fi

# 2. Launch a fresh independent `qs -p` process (multi-instance capable, zero `qs -c ii` dependency).
INIT_PATH=""
SEL_ENV=""
DETAILS_ENV=""

if [[ -n "$PROPERTIES_PATH" ]]; then
    SEL_ENV="$PROPERTIES_PATH"
    DETAILS_ENV="1"
elif [[ -n "$SELECT_PATH" ]]; then
    SEL_ENV="$SELECT_PATH"
elif [[ ${#TARGETS[@]} -gt 0 ]]; then
    INIT_PATH="${TARGETS[0]}"
fi

# Optional per-machine environment overrides (outside git, e.g. GPU/RHI backend selection).
# Format: KEY=VALUE lines in ~/.config/illogical-impulse/filemanager.env
USER_ENV_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/filemanager.env"
EXTRA_ENV_ARGS=()
if [[ -f "$USER_ENV_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line#"${line%%[![:space:]]*}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue
        if [[ "$line" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
            EXTRA_ENV_ARGS+=("$line")
        fi
    done < "$USER_ENV_FILE"
fi

launch_new_instance() {
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null 2>&1; then
        local rule_prefix
        if [[ "$WINDOW_MODE" == "floating" ]]; then
            rule_prefix="[float; center; size 1800 860]"
        else
            rule_prefix="[tile]"
        fi

        local lua_call plain_cmd
        read -r -d '' lua_call < <(python3 - "$rule_prefix" "$INIT_PATH" "$SEL_ENV" "$DETAILS_ENV" "$ENTRY" "${EXTRA_ENV_ARGS[@]}" <<'PY'
import shlex, sys
rule, init_p, sel_p, det_p, entry = sys.argv[1:6]
extra_env = sys.argv[6:]
parts = ["env"] + extra_env
if init_p:
    parts.append("II_FM_INITIAL_PATH=" + init_p)
if sel_p:
    parts.append("II_FM_SELECT_PATH=" + sel_p)
if det_p:
    parts.append("II_FM_OPEN_DETAILS=" + det_p)
parts.extend(["qs", "-p", entry])
cmd = rule + " " + " ".join(shlex.quote(p) for p in parts)
# Lua double-quoted string escaping
lua_escaped = cmd.replace("\\", "\\\\").replace('"', '\\"')
print(f'hl.dsp.exec_cmd("{lua_escaped}")', end="")
PY
        printf '\0') || true

        # Try Hyprland Lua dispatcher first (used by this Hyprland Lua config)
        if hyprctl dispatch "$lua_call" 2>/dev/null | grep -qi '^ok'; then
            return 0
        fi

        # Fallback to standard non-Lua Hyprland `dispatch exec`
        plain_cmd="$(python3 - "$rule_prefix" "$INIT_PATH" "$SEL_ENV" "$DETAILS_ENV" "$ENTRY" "${EXTRA_ENV_ARGS[@]}" <<'PY'
import shlex, sys
rule, init_p, sel_p, det_p, entry = sys.argv[1:6]
extra_env = sys.argv[6:]
parts = ["env"] + extra_env
if init_p:
    parts.append("II_FM_INITIAL_PATH=" + init_p)
if sel_p:
    parts.append("II_FM_SELECT_PATH=" + sel_p)
if det_p:
    parts.append("II_FM_OPEN_DETAILS=" + det_p)
parts.extend(["qs", "-p", entry])
print(rule + " " + " ".join(shlex.quote(p) for p in parts), end="")
PY
)"
        if hyprctl dispatch exec "$plain_cmd" 2>/dev/null | grep -qi '^ok'; then
            return 0
        fi
    fi

    env "${EXTRA_ENV_ARGS[@]}" \
        II_FM_INITIAL_PATH="$INIT_PATH" \
        II_FM_SELECT_PATH="$SEL_ENV" \
        II_FM_OPEN_DETAILS="$DETAILS_ENV" \
        setsid -f qs -p "$ENTRY" >/dev/null 2>&1 </dev/null
}

launch_new_instance

# If multiple URIs were passed on a fresh launch, open extra tabs once IPC comes up.
if [[ ${#TARGETS[@]} -gt 1 ]]; then
    (
        for _ in $(seq 1 40); do
            if qs -p "$ENTRY" ipc call filemanager openTab "${TARGETS[1]}" >/dev/null 2>&1; then
                for (( i = 2; i < ${#TARGETS[@]}; i++ )); do
                    qs -p "$ENTRY" ipc call filemanager openTab "${TARGETS[$i]}" >/dev/null 2>&1 || true
                done
                exit 0
            fi
            sleep 0.15
        done
    ) &
fi

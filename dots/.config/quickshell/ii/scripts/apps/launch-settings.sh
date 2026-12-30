#!/usr/bin/env bash
# Fast launcher for the standalone Settings app (apps/settingsApp/settings.qml).
# Uses a pre-generated local-QML module cache (QS_NO_FILE_VFS=1) for ~500 ms opens
# and falls back to apps/settingsApp/settings.qml if the cache cannot be built.
#
# Usage:
#   launch-settings.sh toggle
#   launch-settings.sh open [page] [subPage] [section]
#   launch-settings.sh quit

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
SRC_APP_DIR="$REPO_ROOT/apps/settingsApp"
FALLBACK_ENTRY="$SRC_APP_DIR/settings.qml"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/ii-settings-qml"
CACHE_ENTRY="$CACHE_DIR/runtime/settings.qml"

ACTION="${1:-open}"
PAGE="${2:-}"
SUBPAGE="${3:-}"
SECTION="${4:-}"

# Find any currently running standalone Settings entry (cached or fallback).
find_running_entry() {
    # One /proc scan for both: each pgrep costs 5-10 ms on every Super+S.
    local running
    running="$(pgrep -af -- "$CACHE_ENTRY|$FALLBACK_ENTRY" 2>/dev/null)" || return 1
    if [[ "$running" == *"$CACHE_ENTRY"* ]]; then
        printf '%s\n' "$CACHE_ENTRY"
    else
        printf '%s\n' "$FALLBACK_ENTRY"
    fi
}

if [[ "$ACTION" == "quit" ]]; then
    if RUNNING="$(find_running_entry)"; then
        qs -p "$RUNNING" ipc call settings quit >/dev/null 2>&1 || true
    fi
    exit 0
fi

if [[ "$ACTION" == "toggle" ]]; then
    if RUNNING="$(find_running_entry)"; then
        if qs -p "$RUNNING" ipc call settings quit >/dev/null 2>&1; then
            exit 0
        fi
    fi
fi

if [[ "$ACTION" == "open" ]]; then
    if RUNNING="$(find_running_entry)"; then
        if qs -p "$RUNNING" ipc call settings openTarget "$PAGE" "$SUBPAGE" "$SECTION" >/dev/null 2>&1; then
            exit 0
        fi
    fi
fi

# QML bodies are symlinks, but the file list and qmldir descriptors are
# snapshots. Follow the two source roots without descending into nested links.
module_index_current() {
    local changed
    changed="$(find -H "$SRC_APP_DIR/modules" "$SRC_APP_DIR/services" \
        -name '.*' -prune -o \( -type d -o -name qmldir \) \
        -newer "$STAMP_FILE" -print -quit)" || return 1
    [[ -z "$changed" ]]
}

STAMP_FILE="$CACHE_DIR/.stamp"
VERSION_FILE="$CACHE_DIR/.version"
EXPECTED_CACHE_VERSION="3"
ENTRY="$FALLBACK_ENTRY"
if [[ -f "$CACHE_ENTRY" && -f "$STAMP_FILE" && -f "$VERSION_FILE" \
      && "$(<"$VERSION_FILE")" == "$EXPECTED_CACHE_VERSION" \
      && ! "$SRC_APP_DIR/settings.qml" -nt "$STAMP_FILE" \
      && ! "$SRC_APP_DIR/SettingsSession.qml" -nt "$STAMP_FILE" \
      && ! "$SRC_APP_DIR/GlobalStates.qml" -nt "$STAMP_FILE" \
      && ! "$SCRIPT_DIR/ensure-settings-qml-cache.py" -nt "$STAMP_FILE" ]] && module_index_current; then
    ENTRY="$CACHE_ENTRY"
else
    if BUILT="$(python3 "$SCRIPT_DIR/ensure-settings-qml-cache.py" "$SRC_APP_DIR" "$CACHE_DIR" 2>/dev/null)" && [[ -f "$BUILT" ]]; then
        ENTRY="$BUILT"
    fi
fi

QSG_DISTANCEFIELD_ANTIALIASING=gray \
II_SETTINGS_INITIAL_PAGE="$PAGE" \
II_SETTINGS_INITIAL_SUBPAGE="$SUBPAGE" \
II_SETTINGS_INITIAL_SECTION="$SECTION" \
setsid -f qs -p "$ENTRY" >/dev/null 2>&1 </dev/null

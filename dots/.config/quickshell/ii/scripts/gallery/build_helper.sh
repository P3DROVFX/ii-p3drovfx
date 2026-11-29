#!/usr/bin/env bash
# Check or build the native C++ Qt6 gallery_helper accelerator on the current machine.
# Usage:
#   build_helper.sh check
#   build_helper.sh build
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/gallery_helper.cpp"
BIN="$SCRIPT_DIR/gallery_helper"

helper_works() {
    [ -x "$BIN" ] && "$BIN" scan --folders-json '[]' >/dev/null 2>&1
}

find_compiler() {
    if command -v g++ >/dev/null 2>&1; then
        echo "g++"
    elif command -v clang++ >/dev/null 2>&1; then
        echo "clang++"
    else
        echo ""
    fi
}

can_build() {
    local cxx
    cxx="$(find_compiler)"
    [ -n "$cxx" ] && [ -f "$SRC" ] && command -v pkg-config >/dev/null 2>&1 \
        && pkg-config --exists Qt6Gui Qt6Core 2>/dev/null
}

cmd_check() {
    local ready="false"
    local buildable="false"
    if helper_works; then
        ready="true"
    fi
    if can_build; then
        buildable="true"
    fi
    printf '{"ok":true,"ready":%s,"canBuild":%s}\n' "$ready" "$buildable"
}

cmd_build() {
    if [ ! -f "$SRC" ]; then
        printf '{"ok":false,"ready":false,"error":"gallery_helper.cpp not found"}\n'
        exit 1
    fi
    local cxx
    cxx="$(find_compiler)"
    if [ -z "$cxx" ]; then
        printf '{"ok":false,"ready":false,"error":"No C++ compiler found (install g++ or clang++)"}\n'
        exit 1
    fi
    if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists Qt6Gui Qt6Core 2>/dev/null; then
        printf '{"ok":false,"ready":false,"error":"Qt6Gui/Qt6Core dev headers not found (install qt6-base / qt6-qtbase-devel)"}\n'
        exit 1
    fi

    # Through cpp-helpers.sh, which stamps the build: an unstamped binary here is
    # dropped by the next update.
    if err="$(bash "$SCRIPT_DIR/../cpp-helpers.sh" build gallery_helper 2>&1)"; then
        if helper_works; then
            printf '{"ok":true,"ready":true}\n'
            exit 0
        fi
        rm -f "$BIN"
        bash "$SCRIPT_DIR/../cpp-helpers.sh" prebuilt gallery_helper >/dev/null
        printf '{"ok":false,"ready":false,"error":"Built binary failed self-check"}\n'
        exit 1
    else
        local clean
        clean="$(printf '%s' "$err" | tail -n 3 | tr '\n' ' ' | sed 's/"/\\"/g')"
        printf '{"ok":false,"ready":false,"error":"%s"}\n' "$clean"
        exit 1
    fi
}

case "${1:-check}" in
    check) cmd_check ;;
    build) cmd_build ;;
    *)
        echo "Usage: $0 {check|build}" >&2
        exit 1
        ;;
esac

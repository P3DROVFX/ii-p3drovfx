#!/usr/bin/env bash
# Check or build the native C++17 fs_helper binary for the standalone File Manager app.
# Pure C++17 + POSIX (zero external library deps): compiles cleanly on Arch, Fedora,
# and derivatives with only g++ or clang++.
#
# Usage:
#   build_helper.sh check
#   build_helper.sh build
#   build_helper.sh rebuild
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/fs_helper.cpp"
BIN="$SCRIPT_DIR/fs_helper"

detect_distro() {
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        printf '%s' "${ID:-linux}"
    else
        printf 'linux'
    fi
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

helper_works() {
    [ -x "$BIN" ] && "$BIN" ping >/dev/null 2>&1
}

can_build() {
    local cxx
    cxx="$(find_compiler)"
    [ -n "$cxx" ] && [ -f "$SRC" ]
}

install_hint() {
    local d
    d="$(detect_distro)"
    case "$d" in
        fedora|nobara|bazzite|rhel|centos)
            echo "sudo dnf install gcc-c++"
            ;;
        arch|cachyos|endeavouros|manjaro|garuda)
            echo "sudo pacman -S gcc"
            ;;
        *)
            echo "install g++ or clang++"
            ;;
    esac
}

cmd_check() {
    local ready="false"
    local buildable="false"
    local cxx
    cxx="$(find_compiler)"
    if helper_works; then
        ready="true"
    fi
    if can_build; then
        buildable="true"
    fi
    printf '{"ok":true,"ready":%s,"canBuild":%s,"compiler":"%s","distro":"%s"}\n' \
        "$ready" "$buildable" "$cxx" "$(detect_distro)"
}

cmd_build() {
    if [ ! -f "$SRC" ]; then
        printf '{"ok":false,"ready":false,"error":"fs_helper.cpp not found"}\n'
        exit 1
    fi
    local cxx
    cxx="$(find_compiler)"
    if [ -z "$cxx" ]; then
        printf '{"ok":false,"ready":false,"error":"No C++ compiler found (%s)"}\n' "$(install_hint)"
        exit 1
    fi

    # Through cpp-helpers.sh, which stamps the build: an unstamped binary here is
    # dropped by the next update.
    if err="$(bash "$SCRIPT_DIR/../cpp-helpers.sh" build fs_helper 2>&1)"; then
        if helper_works; then
            printf '{"ok":true,"ready":true,"compiler":"%s","distro":"%s"}\n' "$cxx" "$(detect_distro)"
            exit 0
        fi
        rm -f "$BIN"
        bash "$SCRIPT_DIR/../cpp-helpers.sh" prebuilt fs_helper >/dev/null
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
    build|rebuild) cmd_build ;;
    *)
        echo "Usage: $0 {check|build|rebuild}" >&2
        exit 1
        ;;
esac

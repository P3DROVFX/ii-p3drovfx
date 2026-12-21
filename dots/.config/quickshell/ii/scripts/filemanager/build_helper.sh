#!/usr/bin/env bash
# Check, download or build the native C++17 fs_helper binary for the standalone File Manager app.
# Pure C++17 + POSIX (zero external library deps): compiles cleanly on Arch, Fedora,
# and derivatives with only g++ or clang++.
#
# Usage:
#   build_helper.sh check
#   build_helper.sh install    download the CI's build, or build here when there is none
#   build_helper.sh fetch      download only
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

# Whether the binary in place works now. A failed download or build leaves the
# previous binary where it was (cpp-helpers.sh replaces only after verifying), so
# a failure must not report a working helper as gone: the app would run Python.
ready_now() {
    helper_works && echo true || echo false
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
    printf '{"ok":true,"ready":%s,"canBuild":%s,"canDownload":%s,"builtHere":%s,"compiler":"%s","distro":"%s"}\n' \
        "$ready" "$buildable" "$(can_download && echo true || echo false)" \
        "$([ -n "$(bash "$SCRIPT_DIR/../cpp-helpers.sh" built-here fs_helper)" ] && echo true || echo false)" \
        "$cxx" "$(detect_distro)"
}

# The CI publishes x86_64 builds (cpp-helpers.sh); whether one exists for this
# source is only known by asking for it.
can_download() {
    [ "$(uname -m)" = x86_64 ] && command -v curl >/dev/null 2>&1
}

# cmd_get <fetch|install> — through cpp-helpers.sh, which verifies and stamps it.
cmd_get() {
    local err clean
    if err="$(bash "$SCRIPT_DIR/../cpp-helpers.sh" "$1" fs_helper 2>&1)"; then
        if helper_works; then
            printf '{"ok":true,"ready":true}\n'
            exit 0
        fi
        rm -f "$BIN" "$SCRIPT_DIR/.fs_helper.stamp"
        printf '{"ok":false,"ready":%s,"error":"The binary failed self-check"}\n' "$(ready_now)"
        exit 1
    fi
    clean="$(printf '%s' "$err" | tail -n 3 | tr '\n' ' ' | sed 's/"/\\"/g')"
    printf '{"ok":false,"ready":%s,"error":"%s"}\n' "$(ready_now)" "$clean"
    exit 1
}

cmd_build() {
    if [ ! -f "$SRC" ]; then
        printf '{"ok":false,"ready":%s,"error":"fs_helper.cpp not found"}\n' "$(ready_now)"
        exit 1
    fi
    local cxx
    cxx="$(find_compiler)"
    if [ -z "$cxx" ]; then
        printf '{"ok":false,"ready":%s,"error":"No C++ compiler found (%s)"}\n' "$(ready_now)" "$(install_hint)"
        exit 1
    fi

    # Through cpp-helpers.sh, which stamps the build: an unstamped binary here is
    # dropped by the next update.
    if err="$(bash "$SCRIPT_DIR/../cpp-helpers.sh" build fs_helper 2>&1)"; then
        if helper_works; then
            printf '{"ok":true,"ready":true,"compiler":"%s","distro":"%s"}\n' "$cxx" "$(detect_distro)"
            exit 0
        fi
        # With its stamp, so it reads as missing rather than as a build to redo.
        rm -f "$BIN" "$SCRIPT_DIR/.fs_helper.stamp"
        printf '{"ok":false,"ready":%s,"error":"Built binary failed self-check"}\n' "$(ready_now)"
        exit 1
    else
        local clean
        clean="$(printf '%s' "$err" | tail -n 3 | tr '\n' ' ' | sed 's/"/\\"/g')"
        printf '{"ok":false,"ready":%s,"error":"%s"}\n' "$(ready_now)" "$clean"
        exit 1
    fi
}

case "${1:-check}" in
    check) cmd_check ;;
    build|rebuild) cmd_build ;;
    install|fetch) cmd_get "$1" ;;
    *)
        echo "Usage: $0 {check|install|fetch|build|rebuild}" >&2
        exit 1
        ;;
esac

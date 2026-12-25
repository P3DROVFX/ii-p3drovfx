#!/usr/bin/env bash
# Builds and installs the MpvPlayer QML plugin (plugins/mpv-player).
#
#   build-mpv-player-plugin.sh                 build, install for this user (~/.local/lib/qt6/qml)
#   build-mpv-player-plugin.sh --prefix DIR    build, install to DIR/MpvPlayer
#   build-mpv-player-plugin.sh --system        build, install for every user (sudo, Qt's qml dir)
#   build-mpv-player-plugin.sh --status        JSON: distro, missing build deps, installCommand,
#                                              installedDir, outdated, qtMismatch, userQmlDir, buildScript
#   build-mpv-player-plugin.sh --install-deps  install missing build dependencies (sudo)
#
set -euo pipefail
unset LD_LIBRARY_PATH LD_PRELOAD

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=player-plugin.sh
source "$SCRIPT_DIR/player-plugin.sh"
set -euo pipefail
SOURCE_DIR="$(cd "$SCRIPT_DIR/../../plugins/mpv-player" && pwd)"
BUILD_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/mpv-player-build"
USER_QML_DIR="$HOME/.local/lib/qt6/qml"

find_qtpaths() {
    local candidate
    for candidate in qtpaths6 qtpaths-qt6 /usr/lib/qt6/bin/qtpaths /usr/lib64/qt6/bin/qtpaths qtpaths; do
        if command -v "$candidate" >/dev/null 2>&1; then
            if [[ "$("$candidate" --query QT_VERSION 2>/dev/null)" == 6.* ]]; then
                command -v "$candidate"
                return 0
            fi
        fi
    done
    return 1
}
QTPATHS="$(find_qtpaths || true)"
CURRENT_QT_VERSION=""
if [[ -n "$QTPATHS" ]]; then
    CURRENT_QT_VERSION="$("$QTPATHS" --query QT_VERSION 2>/dev/null || true)"
fi

distro_family() {
    local id="" like=""
    if [[ -r /etc/os-release ]]; then
        id="$(. /etc/os-release; echo "${ID:-}")"
        like="$(. /etc/os-release; echo "${ID_LIKE:-}")"
    fi
    local ids=" ${id,,} ${like,,} "
    if [[ -e /run/ostree-booted ]]; then echo fedora-atomic
    elif [[ "$ids" == *" arch "* || -e /etc/arch-release ]]; then echo arch
    elif [[ "$ids" == *" fedora "* ]]; then echo fedora
    elif [[ "$ids" == *" debian "* || "$ids" == *" ubuntu "* ]]; then echo debian
    elif [[ "$ids" == *opensuse* || "$ids" == *" suse "* ]]; then echo opensuse
    elif [[ "$ids" == *" gentoo "* ]]; then echo gentoo
    else echo other
    fi
}
DISTRO="$(distro_family)"

dep_package() {
    local key="$1" family="$2"
    case "$family" in
        fedora|fedora-atomic)
            case "$key" in
                cmake) echo cmake ;; cxx) echo gcc-c++ ;; pkgconfig) echo pkgconf-pkg-config ;;
                mpv) echo mpv-devel ;;
                qtbase) echo qt6-qtbase-devel ;; qtquick) echo qt6-qtdeclarative-devel ;;
            esac ;;
        opensuse)
            case "$key" in
                cmake) echo cmake ;; cxx) echo gcc-c++ ;; pkgconfig) echo pkgconf-pkg-config ;;
                mpv) echo mpv-devel ;;
                qtbase) echo qt6-base-devel ;; qtquick) echo qt6-declarative-devel ;;
            esac ;;
        arch)
            case "$key" in
                cmake) echo cmake ;; cxx) echo gcc ;; pkgconfig) echo pkgconf ;;
                mpv) echo mpv ;;
                qtbase) echo qt6-base ;; qtquick) echo qt6-declarative ;;
            esac ;;
        debian)
            case "$key" in
                cmake) echo cmake ;; cxx) echo g++ ;; pkgconfig) echo pkg-config ;;
                mpv) echo libmpv-dev ;;
                qtbase) echo qt6-base-dev ;; qtquick) echo qt6-declarative-dev ;;
            esac ;;
        gentoo)
            case "$key" in
                cmake) echo dev-build/cmake ;; cxx) echo sys-devel/gcc ;; pkgconfig) echo dev-util/pkgconf ;;
                mpv) echo media-video/mpv ;;
                qtbase) echo dev-qt/qtbase ;; qtquick) echo dev-qt/qtdeclarative ;;
            esac ;;
    esac
}

dep_label() {
    case "$1" in
        cmake) echo "CMake" ;; cxx) echo "C++ compiler" ;; pkgconfig) echo "pkg-config" ;;
        mpv) echo "libmpv development files" ;;
        qtbase) echo "Qt 6 base development files" ;; qtquick) echo "Qt 6 Quick development files" ;;
    esac
}

dep_present() {
    case "$1" in
        cmake) command -v cmake >/dev/null ;;
        cxx) command -v c++ >/dev/null || command -v g++ >/dev/null || command -v clang++ >/dev/null ;;
        pkgconfig) command -v pkg-config >/dev/null ;;
        mpv) command -v pkg-config >/dev/null && pkg-config --exists mpv ;;
        qtbase)
            [[ -n "$QTPATHS" ]] \
                && [[ -f "$("$QTPATHS" --query QT_INSTALL_LIBS)/cmake/Qt6Gui/Qt6GuiConfig.cmake" ]] \
                && [[ -f "$("$QTPATHS" --query QT_INSTALL_LIBS)/cmake/Qt6OpenGL/Qt6OpenGLConfig.cmake" ]] \
                && [[ -f "$("$QTPATHS" --query QT_INSTALL_LIBS)/cmake/Qt6DBus/Qt6DBusConfig.cmake" ]]
            ;;
        qtquick) [[ -n "$QTPATHS" ]] && [[ -f "$("$QTPATHS" --query QT_INSTALL_LIBS)/cmake/Qt6Quick/Qt6QuickConfig.cmake" ]] ;;
    esac
}

DEP_KEYS=(cmake cxx pkgconfig mpv qtbase qtquick)
missing_keys() {
    local key
    for key in "${DEP_KEYS[@]}"; do
        dep_present "$key" || echo "$key"
    done
}

install_command() {
    local packages=() key
    for key in "$@"; do
        packages+=("$(dep_package "$key" "$DISTRO")")
    done
    (( ${#packages[@]} )) || return 0
    case "$DISTRO" in
        arch) echo "sudo pacman -S --needed ${packages[*]}" ;;
        fedora) echo "sudo dnf install ${packages[*]}" ;;
        fedora-atomic) echo "rpm-ostree install ${packages[*]}" ;;
        debian) echo "sudo apt install ${packages[*]}" ;;
        opensuse) echo "sudo zypper install ${packages[*]}" ;;
        gentoo) echo "sudo emerge --ask --noreplace ${packages[*]}" ;;
    esac
}

prefix_override=""
system_install=0
action="build"

while (( $# )); do
    case "$1" in
        --status) action="status" ;;
        --install-deps) action="install-deps" ;;
        --system) system_install=1 ;;
        --prefix)
            shift
            prefix_override="${1:-}"
            if [[ -z "$prefix_override" ]]; then
                echo "Error: --prefix requires a directory argument." >&2
                exit 1
            fi
            ;;
        --prefix=*)
            prefix_override="${1#--prefix=}"
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
    shift
done

installed_dir() {
    installed_plugin_dir "$prefix_override" || true
}

source_stamp() {
    bash "$SCRIPT_DIR/player-plugin.sh" hash
}

outdated() {
    local dir st
    dir="$(installed_dir)"
    if [[ -z "$dir" ]]; then
        echo false
        return
    fi
    IFS=$'\t' read -r st _ _ < <(plugin_state "$dir")
    if [[ "$st" == "stale" ]]; then
        echo true
    else
        echo false
    fi
}

qt_mismatch() {
    local dir
    dir="$(installed_dir)"
    if [[ -n "$dir" ]] && ! loads_dir "$dir"; then
        echo true
        return
    fi
    echo false
}

json_string() {
    local s="${1//\\/\\\\}"
    s="${s//\"/\\\"}"
    printf '"%s"' "$s"
}

if [[ "$action" == "status" ]]; then
    mapfile -t missing < <(missing_keys)
    labels=()
    for key in "${missing[@]}"; do labels+=("$(json_string "$(dep_label "$key")")"); done
    dir="$(installed_dir)"
    IFS=$'\t' read -r st origin _ < <(plugin_state "$dir")
    [[ "$st" == "missing  " ]] && st="missing"
    printf '{"distro":%s,"missing":[%s],"installCommand":%s,"installedDir":%s,"outdated":%s,"qtMismatch":%s,"state":%s,"origin":%s,"userQmlDir":%s,"buildScript":%s}\n' \
        "$(json_string "$DISTRO")" \
        "$(IFS=,; echo "${labels[*]}")" \
        "$(json_string "$(install_command "${missing[@]}")")" \
        "$(json_string "$dir")" \
        "$(outdated)" \
        "$(qt_mismatch)" \
        "$(json_string "${st:-missing}")" \
        "$(json_string "${origin:-}")" \
        "$(json_string "$USER_QML_DIR")" \
        "$(json_string "$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")")"
    exit 0
fi

if [[ "$action" == "install-deps" ]]; then
    mapfile -t missing < <(missing_keys)
    if (( ! ${#missing[@]} )); then
        echo "All build dependencies are already installed."
        exit 0
    fi
    cmd="$(install_command "${missing[@]}")"
    if [[ -z "$cmd" ]]; then
        echo "Unknown distro: install these yourself, then build again:"
        for key in "${missing[@]}"; do echo "  - $(dep_label "$key")"; done
        exit 1
    fi
    echo "\$ $cmd"
    eval "$cmd"
    exit $?
fi

mapfile -t missing < <(missing_keys)
if (( ${#missing[@]} )); then
    echo "Missing build dependencies:"
    for key in "${missing[@]}"; do echo "  - $(dep_label "$key")"; done
    cmd="$(install_command "${missing[@]}")"
    [[ -n "$cmd" ]] && echo && echo "Install them with: $cmd"
    exit 1
fi

echo "==> Configuring ($BUILD_DIR)"
generator=()
command -v ninja >/dev/null && generator=(-G Ninja)
cmake -S "$SOURCE_DIR" -B "$BUILD_DIR" "${generator[@]}" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="$("$QTPATHS" --query QT_INSTALL_PREFIX)" >/dev/null

echo "==> Building (-j4)"
cmake --build "$BUILD_DIR" -j4

module_dir="$BUILD_DIR/qml/MpvPlayer"
src_hash="$(source_stamp)"
write_stamp "$module_dir" "built" "$src_hash"
printf '%s\n' "$CURRENT_QT_VERSION" > "$module_dir/qt-version"

if [[ -n "$prefix_override" ]]; then
    dest="$prefix_override"
    echo "==> Installing to $dest/MpvPlayer (atomic)"
    install_atomic "$module_dir" "$dest" 0
elif (( system_install )); then
    dest="$("$QTPATHS" --query QT_INSTALL_QML)"
    echo "==> Installing to $dest/MpvPlayer (sudo, atomic)"
    install_atomic "$module_dir" "$dest" 1
else
    dest="$USER_QML_DIR"
    echo "==> Installing to $dest/MpvPlayer (atomic)"
    install_atomic "$module_dir" "$dest" 0
fi

echo "==> Done: MpvPlayer installed in $dest"

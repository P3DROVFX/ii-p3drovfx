#!/usr/bin/env bash
# cpp-helpers.sh — the shell's C++ helpers: downloading them, or building them on
# this machine, and knowing afterwards which of the two is in place.
#
# Each helper ships as `<name>.cpp`. The CI (.github/workflows/helpers.yml)
# builds every one on Arch Linux, once per source hash, and publishes it as a
# GitHub release: tag cpp-<name>-<first 16 hex of the hash>, assets <name>-x86_64
# and SHA256SUMS. It builds them with this script and asks it for the hash, so the
# download is exactly the source beside it; a fork with other sources finds no
# release and builds instead. II_HELPERS_REPO overrides where releases are looked
# for (owner/repo). x86_64 only: elsewhere they are built here.
#
# The helpers in HELPERS that are not in OPTIONAL always shipped (as binaries
# committed to the repository, before the CI): the installer and the updater
# download them. The two in OPTIONAL are the File Manager's and the Gallery's
# accelerators; their apps download them when they are wanted
# (scripts/{filemanager,gallery}/build_helper.sh) and use a slower Python path
# meanwhile. Every helper but gallery_helper and sysmon has a Python twin, which
# native_or_python.sh runs while the binary is missing or cannot load.
#
# Not here: scripts/brightness/ii-gamma-control compiles its helper itself, at
# first use, into $TMPDIR. It needs a wayland-scanner step this recipe has no
# room for, and the shell may start it inside a read-only user namespace.
#
# Either way the binary lands at the same path, so nothing that launches it
# changes. Beside it goes a stamp, `.<name>.stamp`, holding a hash of what it was
# built from (the source file plus the recipe below), a hash of the binary, and
# where the binary came from: `built` here or `prebuilt` (downloaded). Stamps of
# local builds from before downloads existed have no fourth field; only local
# builds wrote stamps then, so they read as `built`. The updater
# (setup-ii-p3drovfx.sh) reads the stamp to decide whether to keep the binary
# across an update, rebuild it or download it again. Building a helper that could
# be downloaded is a choice, so one built here stays built here.
#
# Usage:
#   cpp-helpers.sh [--out-dir DIR] <command> [name...]
#
#   list                  names of every helper
#   defaults              names of the helpers the installer and updater download
#   path <name>           binary path, relative to the config dir
#   dir <name>            directory holding the binary and its stamp
#   status [name...]      "<name> <state>" per line
#   outdated [name...]    names that are not, right now, a current binary
#   built-here [name...]  names whose binary was compiled here, not downloaded
#   check [name...]       "<name> ok" or "<name> missing: <what>" — can it be built here
#   hash <name>           hash of the current source and recipe
#   tag <name>            release tag of the current source and recipe
#   build [name...]       build, install and stamp (all helpers when none named)
#   build-outdated        build whatever `outdated` lists
#   fetch [name...]       download the CI's build of the current source, verify,
#                         install and stamp (this also forgets a local build)
#   install [name...]     fetch, or build when there is no download (or it does not
#                         load here), or when it was built here
#   install-outdated      install whatever `outdated` lists
#
# --out-dir (or CPP_HELPERS_OUT_DIR) puts binaries and stamps under another root,
# in the same layout; sources are always read from the config dir this script is
# in. The updater names its staged tree this way, and asks about the live one.
#
# The states:
#   ok        the binary matches the source beside it, and loads
#   stale     built (or downloaded) from a source or recipe that has since changed
#   replaced  stamped, but the binary in place is not the one stamped, or is gone:
#             something put another one there (an older updater, a copy by hand)
#   broken    its libraries or loader no longer resolve (a soname bump, an older
#             distribution than the CI's, a garbage-collected Nix store path)
#   unknown   a binary with no stamp: one the repository used to ship, or one
#             copied by hand. Nothing on disk says what it was built from.
#   missing   no binary at all
#
# `outdated` is every state but ok and missing. A missing helper is installed by
# whoever wants it (the updater for the defaults, an app for its own), never by
# `install-outdated`.
#
# Build requirements: a C++20 compiler (g++ or clang++), pkg-config, and the
# development files of glib2 (gio-2.0, gio-unix-2.0), libxkbcommon and, for
# gallery_helper, Qt 6 (Qt6Gui, Qt6Core). On Arch the glib2, libxkbcommon and
# qt6-base packages carry their headers; Fedora needs the -devel packages. On NixOS the .pc files must be on PKG_CONFIG_PATH; the
# system and user profiles' lib/pkgconfig are added when they exist.
set -uo pipefail

SCRIPTS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
II_DIR="$(cd -P "$SCRIPTS_DIR/.." >/dev/null 2>&1 && pwd)"

# name:directory:libraries. The directory is relative to the config dir; the
# source is <dir>/<name>.cpp, the binary <dir>/<name>, the stamp <dir>/.<name>.stamp.
# Libraries are pkg-config groups, spelled out in PKG_MODULES below.
HELPERS=(
    "agent:scripts/bluetooth:gio"
    "discord_voice_bridge:scripts/discordVoice:"
    "drag_monitor:scripts/hyprland:"
    "contacts_monitor:scripts/kdeconnect:"
    "monitor:scripts/kdeconnect:gio"
    "privacy_probe:scripts:"
    "tablet_scroll:scripts/tablet:"
    "keypress_monitor:scripts/videos:xkbcommon"
    "jobview_monitor:services:gio"
    "fs_helper:scripts/filemanager:"
    "gallery_helper:scripts/gallery:qt6"
    "sysmon:scripts/sysmon:gio"
)

# Opt-in: their apps install them when wanted. Every other helper is a default.
OPTIONAL=(fs_helper gallery_helper)

RELEASES_REPO="${II_HELPERS_REPO:-P3DROVFX/ii-p3drovfx}"

declare -A PKG_MODULES=(
    [gio]="gio-2.0 gio-unix-2.0"
    [xkbcommon]="xkbcommon"
    [qt6]="Qt6Gui Qt6Core"
)

# Compiler flags a library group needs on top of CXXFLAGS_FIXED. Qt is built with
# -reduce-relocations, so code linking it must be position independent: without
# -fPIC the link fails.
declare -A GROUP_CXXFLAGS=(
    [qt6]="-fPIC -pthread"
)

# C++20, -O2, stripped. Part of the stamp's hash (and so of the release tag), so
# changing them rebuilds everything, here and in the CI.
CXXFLAGS_FIXED=(-std=c++20 -O2 -s)

OUT_DIR="${CPP_HELPERS_OUT_DIR:-}"

entry_of() {
    local entry
    for entry in "${HELPERS[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] && {
            printf '%s' "$entry"
            return 0
        }
    done
    printf 'cpp-helpers: unknown helper "%s"\n' "$1" >&2
    return 1
}

rel_dir() {
    local entry rest
    entry="$(entry_of "$1")" || return 1
    rest="${entry#*:}"
    printf '%s' "${rest%%:*}"
}

modules_of() {
    local entry lib
    entry="$(entry_of "$1")" || return 1
    lib="${entry##*:}"
    [[ -n "$lib" ]] && printf '%s' "${PKG_MODULES[$lib]}"
    return 0
}

group_flags_of() {
    local entry lib
    entry="$(entry_of "$1")" || return 1
    lib="${entry##*:}"
    [[ -n "$lib" ]] && printf '%s' "${GROUP_CXXFLAGS[$lib]:-}"
    return 0
}

src_of() { printf '%s/%s/%s.cpp' "$II_DIR" "$(rel_dir "$1")" "$1"; }
out_root() { printf '%s' "${OUT_DIR:-$II_DIR}"; }
bin_of() { printf '%s/%s/%s' "$(out_root)" "$(rel_dir "$1")" "$1"; }
stamp_of() { printf '%s/%s/.%s.stamp' "$(out_root)" "$(rel_dir "$1")" "$1"; }

# The recipe, written out the way it is hashed: what changes the binary. Group
# flags are appended only when there are some, so the helpers without any keep
# the hashes their stamps already hold.
recipe_of() {
    local extra
    extra="$(group_flags_of "$1")"
    printf 'c++ %s | pkg-config %s\n' "${CXXFLAGS_FIXED[*]}${extra:+ $extra}" "$(modules_of "$1")"
}

# Hash of the source plus the recipe. Sources are single files with no local
# includes, so nothing else can change what they compile to — short of the
# compiler and the libraries, which `broken` covers where it matters.
src_hash() { src_hash_of "$1" "$(src_of "$1")"; }

# src_hash_of <name> <file> — the same hash, of a given copy of the source.
src_hash_of() {
    [[ -f "$2" ]] || return 1
    { recipe_of "$1"; cat "$2"; } | sha256sum | cut -d' ' -f1
}

file_hash() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }

# On NixOS nothing is on pkg-config's default path; the profiles are where a
# package with a dev output installed system-wide or per user shows up.
nixos_pkg_config_path() {
    [[ -d /run/current-system ]] || return 0
    local d extra=""
    for d in /run/current-system/sw/lib/pkgconfig /run/current-system/sw/share/pkgconfig \
        "/etc/profiles/per-user/${USER:-$(id -un)}/lib/pkgconfig" "$HOME/.nix-profile/lib/pkgconfig"; do
        [[ -d "$d" ]] && extra="$extra${extra:+:}$d"
    done
    [[ -n "$extra" ]] && export PKG_CONFIG_PATH="${PKG_CONFIG_PATH:+$PKG_CONFIG_PATH:}$extra"
    return 0
}

CXX_BIN=""
PKG_CONFIG_BIN=""
find_tools() {
    local c
    if [[ -n "${CXX:-}" ]] && command -v "$CXX" >/dev/null 2>&1; then
        CXX_BIN="$CXX"
    else
        for c in g++ clang++ c++; do
            command -v "$c" >/dev/null 2>&1 && {
                CXX_BIN="$c"
                break
            }
        done
    fi
    for c in "${PKG_CONFIG:-pkg-config}" pkg-config pkgconf; do
        command -v "$c" >/dev/null 2>&1 && {
            PKG_CONFIG_BIN="$c"
            break
        }
    done
    nixos_pkg_config_path
}

# missing_for <name> — what stands between this machine and a build, or nothing.
missing_for() {
    local name="$1" mods m out=()
    [[ -f "$(src_of "$name")" ]] || out+=("source")
    [[ -n "$CXX_BIN" ]] || out+=("C++ compiler")
    mods="$(modules_of "$name")"
    if [[ -n "$mods" ]]; then
        if [[ -z "$PKG_CONFIG_BIN" ]]; then
            out+=("pkg-config")
        else
            for m in $mods; do
                "$PKG_CONFIG_BIN" --exists "$m" 2>/dev/null || out+=("$m")
            done
        fi
    fi
    ((${#out[@]} > 0)) && printf '%s' "${out[*]}"
    return 0
}

# loads <binary> — its loader and libraries still resolve.
loads() {
    local bin="$1" interp
    # PT_INTERP sits in the first page of the file, as a plain string.
    interp="$(head -c 4096 "$bin" 2>/dev/null | tr -c '[:print:]' '\n' | grep -m1 -E '^/.*/ld-[^/ ]*\.so[.0-9]*$')"
    [[ -z "$interp" || -e "$interp" ]] || return 1
    command -v ldd >/dev/null 2>&1 || return 0
    local out
    out="$(ldd "$bin" 2>&1)" || return 1
    [[ "$out" != *"not found"* ]]
}

state_of() {
    local name="$1" bin stamp have_src have_bin want
    entry_of "$name" >/dev/null || return 1
    bin="$(bin_of "$name")"
    stamp="$(stamp_of "$name")"
    [[ -f "$stamp" ]] || {
        [[ -x "$bin" ]] && printf 'unknown' || printf 'missing'
        return 0
    }
    # The fourth field, the origin, is read off so it never lands in have_bin.
    read -r have_src _ have_bin _ <"$stamp" || true
    [[ -x "$bin" ]] || {
        printf 'replaced'
        return 0
    }
    [[ -n "${have_bin:-}" && "$(file_hash "$bin")" == "$have_bin" ]] || {
        printf 'replaced'
        return 0
    }
    want="$(src_hash "$name")" || {
        # Sources gone but a binary present: nothing to compare against.
        printf 'ok'
        return 0
    }
    [[ "$have_src" == "$want" ]] || {
        printf 'stale'
        return 0
    }
    loads "$bin" || {
        printf 'broken'
        return 0
    }
    printf 'ok'
}

is_outdated() {
    case "$1" in
    stale | replaced | broken | unknown) return 0 ;;
    esac
    return 1
}

# built_here <name> — the stamp says the binary was compiled on this machine. A
# stamp without an origin is from before downloads, when only local builds wrote one.
built_here() {
    local stamp origin
    entry_of "$1" >/dev/null || return 1
    stamp="$(stamp_of "$1")"
    [[ -f "$stamp" ]] || return 1
    read -r _ _ _ origin <"$stamp" || true
    [[ -z "$origin" || "$origin" == built ]]
}

is_optional() {
    local n
    for n in "${OPTIONAL[@]}"; do [[ "$n" == "$1" ]] && return 0; done
    return 1
}

release_tag() {
    local hash
    hash="$(src_hash "$1")" || return 1
    printf 'cpp-%s-%s' "${1//_/-}" "${hash:0:16}"
}

# Temporary files of the build in progress, removed however the script ends.
TEMPS=()
# shellcheck disable=SC2329 # called by the EXIT trap
cleanup() { ((${#TEMPS[@]} == 0)) || rm -rf "${TEMPS[@]}"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

build_one() {
    local name="$1" src bin stamp tmp snap mods missing hash
    entry_of "$name" >/dev/null || return 1
    src="$(src_of "$name")"
    bin="$(bin_of "$name")"
    stamp="$(stamp_of "$name")"
    missing="$(missing_for "$name")"
    [[ -z "$missing" ]] || {
        printf 'cpp-helpers: cannot build %s here, missing: %s\n' "$name" "$missing" >&2
        return 1
    }
    mods="$(modules_of "$name")"
    local -a libs=()
    if [[ -n "$mods" ]]; then
        # Without -r: pkg-config escapes a space inside a path with a backslash,
        # and read turns that back into one word.
        # shellcheck disable=SC2086,SC2162 # module names are a word list on purpose
        read -a libs <<<"$("$PKG_CONFIG_BIN" --cflags --libs $mods)" || return 1
    fi
    local -a extra=()
    read -ra extra <<<"$(group_flags_of "$name")"
    mkdir -p "$(dirname "$bin")" || return 1
    # The source is copied first, and the copy is both what gets compiled and
    # what gets hashed: an edit during the compile then shows up as `stale`
    # instead of being stamped onto a binary that does not contain it.
    snap="$(mktemp -d "${TMPDIR:-/tmp}/cpp-helpers.XXXXXX")" || return 1
    TEMPS+=("$snap")
    cp "$src" "$snap/$name.cpp" || return 1
    hash="$(src_hash_of "$name" "$snap/$name.cpp")" || return 1
    tmp="$bin.new.$$"
    TEMPS+=("$tmp" "$stamp.new.$$")
    # Into a temporary file and then renamed: the helper is usually running, and
    # writing over a running executable is ETXTBSY. A failed compile never
    # touches the binary in place.
    if ! "$CXX_BIN" "${CXXFLAGS_FIXED[@]}" "${extra[@]}" -o "$tmp" "$snap/$name.cpp" "${libs[@]}"; then
        printf 'cpp-helpers: %s failed to compile\n' "$name" >&2
        return 1
    fi
    chmod 0755 "$tmp" || return 1
    # The stamp lands before the binary. Interrupted between the two renames,
    # the old binary sits under the new stamp: `replaced`, so it is rebuilt and
    # the choice to build here is never lost. The other order could leave a new
    # binary with no stamp at all, which reads as `unknown`.
    printf '%s %s %s built\n' "$hash" "$(date -Is)" "$(file_hash "$tmp")" >"$stamp.new.$$" || return 1
    mv -f "$stamp.new.$$" "$stamp" || return 1
    mv -f "$tmp" "$bin" || return 1
}

# fetch_one <name> — the CI's build of exactly this source and recipe, checked
# against the release's SHA256SUMS and asked whether it loads here, then put in
# place like a local build: stamp first, binary through a rename.
fetch_one() {
    local name="$1" hash tag bin stamp tmp want have
    entry_of "$name" >/dev/null || return 1
    case "$(uname -m)" in
    x86_64 | amd64) ;;
    *)
        printf 'cpp-helpers: no prebuilt %s for %s; build it here\n' "$name" "$(uname -m)" >&2
        return 1
        ;;
    esac
    command -v curl >/dev/null 2>&1 || {
        printf 'cpp-helpers: curl is not installed\n' >&2
        return 1
    }
    hash="$(src_hash "$name")" || {
        printf 'cpp-helpers: no source for %s\n' "$name" >&2
        return 1
    }
    tag="$(release_tag "$name")" || return 1
    bin="$(bin_of "$name")"
    stamp="$(stamp_of "$name")"
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/cpp-helpers.XXXXXX")" || return 1
    TEMPS+=("$tmp")
    local base="https://github.com/$RELEASES_REPO/releases/download/$tag"
    if ! curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 --speed-limit 1 --speed-time 20 -o "$tmp/$name" "$base/$name-x86_64" ||
        ! curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 --speed-limit 1 --speed-time 20 -o "$tmp/SHA256SUMS" "$base/SHA256SUMS"; then
        printf 'cpp-helpers: no prebuilt %s for this source (%s) yet\n' "$name" "${hash:0:16}" >&2
        return 1
    fi
    want="$(awk -v f="$name-x86_64" '$2 == f || $2 == "*" f { print $1 }' "$tmp/SHA256SUMS")"
    have="$(file_hash "$tmp/$name")"
    if [[ -z "$want" || "$want" != "$have" ]]; then
        printf 'cpp-helpers: the downloaded %s does not match SHA256SUMS\n' "$name" >&2
        return 1
    fi
    chmod 0755 "$tmp/$name" || return 1
    # Built against the CI's Arch: an older distribution may lack the glibc,
    # libstdc++ or Qt it wants, and then a build here is the way to have one.
    loads "$tmp/$name" || {
        printf 'cpp-helpers: the downloaded %s cannot load on this system\n' "$name" >&2
        return 1
    }
    mkdir -p "$(dirname "$bin")" || return 1
    TEMPS+=("$bin.new.$$" "$stamp.new.$$")
    cp "$tmp/$name" "$bin.new.$$" || return 1
    printf '%s %s %s prebuilt\n' "$hash" "$(date -Is)" "$have" >"$stamp.new.$$" || return 1
    mv -f "$stamp.new.$$" "$stamp" || return 1
    mv -f "$bin.new.$$" "$bin" || return 1
}

# install_one <name> — the download unless the helper was built here, else (or
# when there is no download that loads) a local build.
install_one() {
    if ! built_here "$1"; then
        fetch_one "$1" && return 0
        printf 'cpp-helpers: building %s here instead\n' "$1" >&2
    fi
    build_one "$1"
}

names_from_args() {
    if (($# > 0)); then
        printf '%s\n' "$@"
        return 0
    fi
    local entry
    for entry in "${HELPERS[@]}"; do printf '%s\n' "${entry%%:*}"; done
}

while (($# > 0)); do
    case "$1" in
    --out-dir) OUT_DIR="${2:?--out-dir needs a directory}"; shift 2 ;;
    --out-dir=*) OUT_DIR="${1#*=}"; shift ;;
    *) break ;;
    esac
done
# Made absolute but not created: asking about a tree that does not exist (a
# first install) must not leave an empty one behind. build and fetch create what
# they write into.
if [[ -n "$OUT_DIR" ]]; then
    if [[ -d "$OUT_DIR" ]]; then
        OUT_DIR="$(cd -P "$OUT_DIR" && pwd)"
    elif [[ "$OUT_DIR" != /* ]]; then
        OUT_DIR="$PWD/$OUT_DIR"
    fi
fi

cmd="${1:-status}"
shift || true
rc=0

case "$cmd" in
list)
    names_from_args
    ;;
defaults)
    while IFS= read -r name; do
        is_optional "$name" || printf '%s\n' "$name"
    done < <(names_from_args)
    ;;
path)
    d="$(rel_dir "${1:?helper name required}")" || exit 1
    printf '%s/%s\n' "$d" "$1"
    ;;
dir)
    d="$(rel_dir "${1:?helper name required}")" || exit 1
    printf '%s/%s\n' "$(out_root)" "$d"
    ;;
status)
    while IFS= read -r name; do
        s="$(state_of "$name")" || {
            rc=1
            continue
        }
        printf '%s %s\n' "$name" "$s"
    done < <(names_from_args "$@")
    ;;
outdated)
    while IFS= read -r name; do
        is_outdated "$(state_of "$name")" && printf '%s\n' "$name"
    done < <(names_from_args "$@")
    ;;
built-here)
    while IFS= read -r name; do
        built_here "$name" && printf '%s\n' "$name"
    done < <(names_from_args "$@")
    ;;
check)
    find_tools
    while IFS= read -r name; do
        entry_of "$name" >/dev/null || {
            rc=1
            continue
        }
        m="$(missing_for "$name")"
        if [[ -z "$m" ]]; then
            printf '%s ok\n' "$name"
        else
            printf '%s missing: %s\n' "$name" "$m"
            rc=1
        fi
    done < <(names_from_args "$@")
    ;;
hash)
    src_hash "${1:?helper name required}" || exit 1
    ;;
tag)
    release_tag "${1:?helper name required}" || exit 1
    printf '\n'
    ;;
build)
    find_tools
    while IFS= read -r name; do
        build_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
build-outdated)
    find_tools
    while IFS= read -r name; do
        is_outdated "$(state_of "$name")" || continue
        build_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
fetch)
    while IFS= read -r name; do
        fetch_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
install)
    find_tools
    while IFS= read -r name; do
        install_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
install-outdated)
    find_tools
    while IFS= read -r name; do
        is_outdated "$(state_of "$name")" || continue
        install_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
*)
    awk '/^# Usage:/{u=1} u&&/^#/{sub(/^# ?/, ""); print; next} u{exit}' "${BASH_SOURCE[0]}"
    exit 2
    ;;
esac

exit "$rc"

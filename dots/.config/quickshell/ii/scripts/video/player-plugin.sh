#!/usr/bin/env bash
# player-plugin.sh — the MpvPlayer QML plugin (plugins/mpv-player): downloading,
# verifying, checking, and packaging it so nobody has to compile it locally.
#
# The CI (.github/workflows/mpv-player.yml) builds one plugin per architecture
# (x86_64 and aarch64) in debian:13 (Qt 6.8, libmpv.so.2 only — no FFmpeg libs),
# and publishes one GitHub pre-release per source hash:
#   tag:    mpv-player-<first 16 hex of the source hash>
#   assets: ii-mpv-player-<x86_64|aarch64>.tar.gz, SHA256SUMS
#
# II_HELPERS_REPO overrides the GitHub owner/repo (default P3DROVFX/ii-p3drovfx).
# II_VIDEO_PLUGIN_BASE_URL overrides the release download base URL; only https://,
# http://127.0.0.1[:port]/..., and file://... are accepted.
#
# Stamp format inside MpvPlayer/source-stamp:
#   <hash> <ISO-date> <sha256-of-main-so> <prebuilt|built>
#
# Usage:
#   player-plugin.sh hash                  sha256 of CMakeLists.txt + src/* + recipe
#   player-plugin.sh tag                   mpv-player-<16 hex>
#   player-plugin.sh status                JSON: {"state","origin","dir","qt","mpv","mpvInstall"}
#   player-plugin.sh ensure                silent exit 0 if ok; else locked fetch
#                                          (remembers a failure for this hash: 6 h,
#                                          2 min without a connection, 30 min
#                                          when the release does not exist yet)
#   player-plugin.sh fetch                 ignore failure memory, download & install
#   player-plugin.sh package OUT           build Release, strip, stage OUT/MpvPlayer
#   player-plugin.sh ci-deps               print apt packages for the CI container
#   player-plugin.sh runtime-deps FAMILY   print runtime packages for a distro family
#   player-plugin.sh smoke-test DIR        load MpvPlayer from DIR offscreen
#
# Also sourced by build-mpv-player-plugin.sh to share install_atomic, source_hash,
# write_stamp, loads_dir, and main_so_of.
set -uo pipefail

_PLAYER_PLUGIN_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SOURCE_DIR="$(cd -P "$_PLAYER_PLUGIN_DIR/../../plugins/mpv-player" >/dev/null 2>&1 && pwd)"
USER_QML_DIR="${USER_QML_DIR:-$HOME/.local/lib/qt6/qml}"
RELEASES_REPO="${II_HELPERS_REPO:-P3DROVFX/ii-p3drovfx}"
RECIPE="mpv-player cmake-release-stripped-qt6-v2"
# How long a failed download is not tried again by itself: a missing connection comes
# back soon, a missing or unsuitable release does not.
FAIL_TTL_SECONDS=21600
OFFLINE_TTL_SECONDS=120
# The CI needs a while after a push to publish the release.
NO_RELEASE_TTL_SECONDS=1800
MAIN_SO_NAME="libmpvplayer.so"

_PP_TEMPS=()
_pp_cleanup() { ((${#_PP_TEMPS[@]} == 0)) || rm -rf "${_PP_TEMPS[@]}"; }

find_qtpaths() {
    local candidate
    for candidate in qtpaths6 qtpaths-qt6 /usr/lib/qt6/bin/qtpaths /usr/lib64/qt6/bin/qtpaths qtpaths; do
        if command -v "$candidate" >/dev/null 2>&1; then
            if [[ "$("$candidate" --query QT_VERSION 2>/dev/null || true)" == 6.* ]]; then
                command -v "$candidate"
                return 0
            fi
        fi
    done
    return 1
}

current_qt_version() {
    local qtp
    qtp="$(find_qtpaths || true)"
    [[ -n "$qtp" ]] && "$qtp" --query QT_VERSION 2>/dev/null || true
}

source_hash() {
    local dir="${1:-$SOURCE_DIR}"
    [[ -f "$dir/CMakeLists.txt" && -d "$dir/src" ]] || return 1
    {
        printf '%s\n' "$RECIPE"
        local -a files=("CMakeLists.txt")
        local f
        while IFS= read -r f; do
            [[ -n "$f" ]] && files+=("$f")
        done < <(cd "$dir" && LC_ALL=C find src -maxdepth 1 -type f | LC_ALL=C sort)
        for f in "${files[@]}"; do
            printf '=== %s ===\n' "$f"
            cat "$dir/$f"
        done
    } | sha256sum | cut -d' ' -f1
}

release_tag() {
    local h
    h="$(source_hash "${1:-$SOURCE_DIR}")" || return 1
    printf 'mpv-player-%s' "${h:0:16}"
}

file_sha256() {
    sha256sum "$1" 2>/dev/null | cut -d' ' -f1
}

main_so_of() {
    local dir="$1"
    if [[ -f "$dir/$MAIN_SO_NAME" ]]; then
        printf '%s' "$dir/$MAIN_SO_NAME"
        return 0
    fi
    local first
    first="$(find "$dir" -maxdepth 1 -type f -name '*.so*' 2>/dev/null | LC_ALL=C sort | head -n1)"
    [[ -n "$first" ]] || return 1
    printf '%s' "$first"
}

write_stamp() {
    local dir="$1" origin="$2" hash="${3:-}"
    [[ -n "$hash" ]] || hash="$(source_hash)" || return 1
    local so sha
    so="$(main_so_of "$dir")" || return 1
    sha="$(file_sha256 "$so")" || return 1
    printf '%s %s %s %s\n' "$hash" "$(date -Is)" "$sha" "$origin" >"$dir/source-stamp"
}

# read_stamp <dir> — sets STAMP_HASH, STAMP_DATE, STAMP_SHA, STAMP_ORIGIN.
read_stamp() {
    local stamp="$1/source-stamp"
    STAMP_HASH="" STAMP_DATE="" STAMP_SHA="" STAMP_ORIGIN=""
    [[ -f "$stamp" ]] || return 1
    read -r STAMP_HASH STAMP_DATE STAMP_SHA STAMP_ORIGIN <"$stamp" || true
    # Legacy local builds wrote only the hash; they were always built locally.
    if [[ -n "$STAMP_HASH" && -z "$STAMP_SHA" && -z "$STAMP_ORIGIN" ]]; then
        STAMP_ORIGIN="built"
    fi
    return 0
}

# loads_dir <dir> — true iff every .so in <dir> resolves cleanly with ldd.
loads_dir() {
    local dir="$1" so out found=0
    command -v ldd >/dev/null 2>&1 || return 0
    shopt -s nullglob
    local -a sos=("$dir"/*.so "$dir"/*.so.*)
    shopt -u nullglob
    for so in "${sos[@]}"; do
        [[ -f "$so" ]] || continue
        found=1
        out="$(env -u LD_LIBRARY_PATH -u LD_PRELOAD ldd "$so" 2>&1)" || return 1
        [[ "$out" != *"not found"* ]] || return 1
    done
    (( found == 1 ))
}

installed_plugin_dir() {
    local prefix="${1:-}"
    if [[ -n "$prefix" && -f "$prefix/MpvPlayer/qmldir" ]]; then
        printf '%s' "$prefix/MpvPlayer"
        return 0
    fi
    if [[ -f "$USER_QML_DIR/MpvPlayer/qmldir" ]]; then
        printf '%s' "$USER_QML_DIR/MpvPlayer"
        return 0
    fi
    local qtp qml_dir
    qtp="$(find_qtpaths || true)"
    if [[ -n "$qtp" ]]; then
        qml_dir="$("$qtp" --query QT_INSTALL_QML 2>/dev/null || true)"
        if [[ -n "$qml_dir" && -f "$qml_dir/MpvPlayer/qmldir" ]]; then
            printf '%s' "$qml_dir/MpvPlayer"
            return 0
        fi
    fi
    return 1
}

# install_atomic <src_MpvPlayer_dir> <dest_qml_root> [use_sudo]
# Copies to a sibling staging dir and swaps via rename so a running app keeps
# its mapped old .so inode untouched.
install_atomic() {
    local src="$1" dest="$2" use_sudo="${3:-0}"
    local target="$dest/MpvPlayer"
    local stage="$dest/.MpvPlayer.new.$$"
    local old="$dest/.MpvPlayer.old.$$"
    if (( use_sudo )); then
        sudo mkdir -p "$dest" || return 1
        sudo rm -rf "$stage" "$old" || return 1
        sudo cp -r "$src" "$stage" || return 1
        sudo find "$stage" -name '*.qrc' -delete 2>/dev/null || true
        if sudo test -e "$target"; then
            sudo mv "$target" "$old" || return 1
        fi
        sudo mv "$stage" "$target" || return 1
        sudo rm -rf "$old" || true
    else
        mkdir -p "$dest" || return 1
        rm -rf "$stage" "$old" || return 1
        cp -r "$src" "$stage" || return 1
        find "$stage" -name '*.qrc' -delete 2>/dev/null || true
        if [[ -e "$target" ]]; then
            mv "$target" "$old" || return 1
        fi
        mv "$stage" "$target" || return 1
        rm -rf "$old" || true
    fi
}

pp_json_string() {
    local s="${1//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/ }"
    s="${s//$'\r'/ }"
    printf '"%s"' "$s"
}

# plugin_state [dir] — prints "<state> <origin> <dir>" (dir may be empty).
plugin_state() {
    local dir="${1:-}" want so
    if [[ -z "$dir" ]]; then
        dir="$(installed_plugin_dir || true)"
    fi
    if [[ -z "$dir" || ! -f "$dir/qmldir" ]]; then
        printf 'missing  \n'
        return 0
    fi
    local origin=""
    if read_stamp "$dir"; then
        origin="$STAMP_ORIGIN"
    fi
    so="$(main_so_of "$dir" || true)"
    if [[ -z "$so" ]]; then
        printf 'broken\t%s\t%s\n' "$origin" "$dir"
        return 0
    fi
    if ! loads_dir "$dir"; then
        printf 'broken\t%s\t%s\n' "$origin" "$dir"
        return 0
    fi
    want="$(source_hash 2>/dev/null || true)"
    if [[ -n "$want" ]]; then
        if [[ -z "$STAMP_HASH" || "$STAMP_HASH" != "$want" ]]; then
            printf 'stale\t%s\t%s\n' "$origin" "$dir"
            return 0
        fi
    fi
    if [[ -n "$STAMP_SHA" && "$(file_sha256 "$so")" != "$STAMP_SHA" ]]; then
        printf 'stale\t%s\t%s\n' "$origin" "$dir"
        return 0
    fi
    printf 'ok\t%s\t%s\n' "$origin" "$dir"
}

pp_distro_family() {
    local id="" like=""
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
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

pp_mpv_present() {
    if [[ "${II_VIDEO_FAKE_NO_MPV:-0}" == "1" ]]; then
        return 1
    fi
    if command -v ldconfig >/dev/null 2>&1; then
        if ldconfig -p 2>/dev/null | grep -qE 'libmpv\.so\.2([[:space:]]|$)'; then
            return 0
        fi
    fi
    local dir
    for dir in /usr/lib /usr/lib64 /usr/lib/x86_64-linux-gnu /usr/lib/aarch64-linux-gnu /lib /lib64 /usr/local/lib /usr/local/lib64; do
        if [[ -e "$dir/libmpv.so.2" ]]; then
            return 0
        fi
    done
    return 1
}

pp_mpv_install_command() {
    case "${1:-$(pp_distro_family)}" in
        fedora) printf 'sudo dnf install mpv-libs' ;;
        fedora-atomic) printf 'rpm-ostree install mpv-libs' ;;
        arch) printf 'sudo pacman -S mpv' ;;
        debian|ubuntu) printf 'sudo apt install libmpv2' ;;
        opensuse) printf 'sudo zypper install libmpv2' ;;
        gentoo) printf 'sudo emerge --ask --noreplace media-video/mpv' ;;
        *) printf '' ;;
    esac
}

_pp_missing_mpv_only() {
    local dir="$1" so out missing_lines
    command -v ldd >/dev/null 2>&1 || return 1
    so="$(main_so_of "$dir" || true)"
    [[ -n "$so" ]] || return 1
    out="$(env -u LD_LIBRARY_PATH -u LD_PRELOAD ldd "$so" 2>&1 || true)"
    missing_lines="$(grep 'not found' <<<"$out" || true)"
    [[ -n "$missing_lines" ]] || return 1
    if ! grep -vq 'libmpv\.so\.2' <<<"$missing_lines"; then
        return 0
    fi
    return 1
}

_pp_status_json() {
    local line state origin dir qt mpv_bool mpv_install
    IFS=$'\t' read -r state origin dir < <(plugin_state)
    [[ "$state" == "missing  " ]] && state="missing"
    qt="$(current_qt_version)"
    if pp_mpv_present; then
        mpv_bool=true
        mpv_install=""
    else
        mpv_bool=false
        mpv_install="$(pp_mpv_install_command)"
    fi
    printf '{"state":%s,"origin":%s,"dir":%s,"qt":%s,"mpv":%s,"mpvInstall":%s}\n' \
        "$(pp_json_string "${state:-missing}")" \
        "$(pp_json_string "${origin:-}")" \
        "$(pp_json_string "${dir:-}")" \
        "$(pp_json_string "${qt:-}")" \
        "$mpv_bool" \
        "$(pp_json_string "$mpv_install")"
}

_pp_fail_file() {
    printf '%s/quickshell/mpv-player-fetch-failed' "${XDG_CACHE_HOME:-$HOME/.cache}"
}

_pp_lock_file() {
    local runtime="${XDG_RUNTIME_DIR:-}"
    if [[ -n "$runtime" && -d "$runtime" && -w "$runtime" ]]; then
        printf '%s/ii-mpv-player.lock' "$runtime"
    else
        printf '%s/quickshell/ii-mpv-player.lock' "${XDG_CACHE_HOME:-$HOME/.cache}"
    fi
}

_pp_record_failure() {
    local hash="$1" reason="$2" file
    file="$(_pp_fail_file)"
    mkdir -p "$(dirname "$file")" 2>/dev/null || return 0
    printf '%s %s %s\n' "$hash" "$(date +%s)" "$reason" >"$file.tmp.$$" 2>/dev/null \
        && mv -f "$file.tmp.$$" "$file" 2>/dev/null || true
}

_pp_clear_failure() {
    rm -f "$(_pp_fail_file)" 2>/dev/null || true
}

_pp_recent_failure() {
    local hash="$1" file fhash ftime freason now
    file="$(_pp_fail_file)"
    [[ -f "$file" ]] || return 1
    read -r fhash ftime freason <"$file" || return 1
    [[ "$fhash" == "$hash" && "$ftime" =~ ^[0-9]+$ && -n "$freason" ]] || return 1
    now="$(date +%s)"
    local ttl=$FAIL_TTL_SECONDS
    [[ "$freason" == offline ]] && ttl=$OFFLINE_TTL_SECONDS
    [[ "$freason" == no_release ]] && ttl=$NO_RELEASE_TTL_SECONDS
    if (( now - ftime < ttl )); then
        printf '%s' "$freason"
        return 0
    fi
    return 1
}

_pp_emit_result() {
    local ok="$1" state="$2" err="${3:-}"
    printf '{"ok":%s,"state":%s,"error":%s}\n' \
        "$ok" "$(pp_json_string "$state")" "$(pp_json_string "$err")"
}

_pp_arch() {
    case "$(uname -m)" in
    x86_64 | amd64) printf 'x86_64' ;;
    aarch64 | arm64) printf 'aarch64' ;;
    *) return 1 ;;
    esac
}

# _pp_validate_base_url <url> — sets _PP_PROTO to curl --proto value.
_pp_validate_base_url() {
    local url="$1"
    if [[ "$url" =~ ^https:// ]]; then
        _PP_PROTO="=https"
        return 0
    fi
    if [[ "$url" =~ ^http://127\.0\.0\.1(:[0-9]+)?(/|$) ]]; then
        _PP_PROTO="=http"
        return 0
    fi
    if [[ "$url" =~ ^file:// ]]; then
        _PP_PROTO="=file"
        return 0
    fi
    return 1
}

# _pp_download <url> <out> — returns 0 on success, or prints error code.
_pp_download() {
    local url="$1" out="$2" proto="$3" code rc
    code="$(curl -sSL --fail-with-body \
        --proto "$proto" \
        --connect-timeout 5 \
        --max-time 60 \
        -w '%{http_code}' \
        -o "$out" \
        "$url" 2>/dev/null)"
    rc=$?
    if (( rc == 0 )); then
        return 0
    fi
    if [[ "$code" == "404" || "$code" == "410" ]] || (( rc == 37 )); then
        printf 'no_release'
    else
        printf 'offline'
    fi
    return 1
}

# _pp_safe_extract <tarball> <dest>
# Rejects absolute paths, .., symlinks, hardlinks, devices, FIFOs, and any entry
# outside MpvPlayer/.
_pp_safe_extract() {
    local tarball="$1" dest="$2"
    python3 - "$tarball" "$dest" <<'PY'
import os, posixpath, stat, sys, tarfile

tarball, dest = sys.argv[1], sys.argv[2]
allowed_root = "MpvPlayer"

try:
    with tarfile.open(tarball, "r:gz") as tf:
        members = tf.getmembers()
        if not members:
            sys.exit(1)
        for m in members:
            if m.issym() or m.islnk() or m.isdev() or m.isfifo():
                sys.exit(1)
            if not (m.isreg() or m.isdir()):
                sys.exit(1)
            raw = m.name
            if raw.startswith("/") or "\\" in raw:
                sys.exit(1)
            parts = raw.split("/")
            if any(p == ".." for p in parts):
                sys.exit(1)
            norm = posixpath.normpath(raw)
            if norm in (".", ""):
                continue
            if norm.startswith("/") or norm == ".." or norm.startswith("../"):
                sys.exit(1)
            if norm == allowed_root or norm.startswith(allowed_root + "/"):
                continue
            sys.exit(1)
        dest_abs = os.path.abspath(dest)
        for m in members:
            norm = posixpath.normpath(m.name)
            if norm in (".", ""):
                continue
            target = os.path.abspath(os.path.join(dest_abs, norm))
            if target != dest_abs and not target.startswith(dest_abs + os.sep):
                sys.exit(1)
            if m.isdir():
                os.makedirs(target, exist_ok=True)
            else:
                os.makedirs(os.path.dirname(target), exist_ok=True)
                src = tf.extractfile(m)
                if src is None:
                    sys.exit(1)
                with src, open(target, "wb") as out:
                    out.write(src.read())
                mode = stat.S_IMODE(m.mode) & 0o755
                os.chmod(target, mode or 0o644)
except Exception:
    sys.exit(1)
PY
}

_pp_do_fetch() {
    local hash tag arch base tmp err cur_state
    local archive_name="ii-mpv-player"
    _pp_clear_failure

    IFS=$'\t' read -r cur_state _ _ < <(plugin_state)
    [[ "$cur_state" == "missing  " ]] && cur_state="missing"

    if ! arch="$(_pp_arch)"; then
        hash="$(source_hash 2>/dev/null || printf 'unknown')"
        _pp_record_failure "$hash" "arch"
        _pp_emit_result false "$cur_state" "arch"
        return 1
    fi
    if ! command -v curl >/dev/null 2>&1; then
        hash="$(source_hash 2>/dev/null || printf 'unknown')"
        _pp_record_failure "$hash" "no_curl"
        _pp_emit_result false "$cur_state" "no_curl"
        return 1
    fi
    hash="$(source_hash)" || {
        _pp_emit_result false "$cur_state" "install"
        return 1
    }
    tag="mpv-player-${hash:0:16}"
    if [[ -n "${II_VIDEO_PLUGIN_BASE_URL:-}" ]]; then
        base="${II_VIDEO_PLUGIN_BASE_URL%/}"
    else
        base="https://github.com/$RELEASES_REPO/releases/download/$tag"
    fi
    if ! _pp_validate_base_url "$base"; then
        _pp_record_failure "$hash" "offline"
        _pp_emit_result false "$cur_state" "offline"
        return 1
    fi

    archive_name="ii-mpv-player-${arch}.tar.gz"
    tmp="$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/ii-mpv-player.XXXXXX" 2>/dev/null || mktemp -d)" || {
        _pp_record_failure "$hash" "install"
        _pp_emit_result false "$cur_state" "install"
        return 1
    }
    _PP_TEMPS+=("$tmp")

    if ! err="$(_pp_download "$base/SHA256SUMS" "$tmp/SHA256SUMS" "$_PP_PROTO")"; then
        err="${err:-offline}"
        _pp_record_failure "$hash" "$err"
        _pp_emit_result false "$cur_state" "$err"
        return 1
    fi
    if ! err="$(_pp_download "$base/$archive_name" "$tmp/$archive_name" "$_PP_PROTO")"; then
        err="${err:-offline}"
        _pp_record_failure "$hash" "$err"
        _pp_emit_result false "$cur_state" "$err"
        return 1
    fi

    local want have
    want="$(awk -v f="$archive_name" '$2 == f || $2 == "*" f { print $1; exit }' "$tmp/SHA256SUMS")"
    have="$(file_sha256 "$tmp/$archive_name")"
    if [[ -z "$want" || "$want" != "$have" ]]; then
        _pp_record_failure "$hash" "checksum"
        _pp_emit_result false "$cur_state" "checksum"
        return 1
    fi

    mkdir -p "$tmp/extract" || {
        _pp_record_failure "$hash" "install"
        _pp_emit_result false "$cur_state" "install"
        return 1
    }
    if ! _pp_safe_extract "$tmp/$archive_name" "$tmp/extract"; then
        _pp_record_failure "$hash" "checksum"
        _pp_emit_result false "$cur_state" "checksum"
        return 1
    fi

    local chosen="$tmp/extract/MpvPlayer"
    if [[ ! -f "$chosen/qmldir" ]] || ! loads_dir "$chosen"; then
        local fetch_err="incompatible"
        if [[ -f "$chosen/qmldir" ]] && _pp_missing_mpv_only "$chosen"; then
            fetch_err="no_mpv"
        fi
        _pp_record_failure "$hash" "$fetch_err"
        _pp_emit_result false "$cur_state" "$fetch_err"
        return 1
    fi

    find "$chosen" -name '*.qrc' -delete 2>/dev/null || true
    if ! write_stamp "$chosen" "prebuilt" "$hash"; then
        _pp_record_failure "$hash" "install"
        _pp_emit_result false "$cur_state" "install"
        return 1
    fi
    if ! install_atomic "$chosen" "$USER_QML_DIR" 0; then
        _pp_record_failure "$hash" "install"
        _pp_emit_result false "$cur_state" "install"
        return 1
    fi

    IFS=$'\t' read -r cur_state _ _ < <(plugin_state)
    [[ "$cur_state" == "missing  " ]] && cur_state="missing"
    _pp_clear_failure
    _pp_emit_result true "$cur_state" ""
    return 0
}

_pp_with_lock() {
    local lockfile
    lockfile="$(_pp_lock_file)"
    mkdir -p "$(dirname "$lockfile")" 2>/dev/null || return 1
    exec 9>"$lockfile" || return 1
    flock 9 || return 1
    "$@"
}

_pp_ensure_locked() {
    local state hash reason
    IFS=$'\t' read -r state _ _ < <(plugin_state)
    if [[ "$state" == "ok" ]]; then
        return 0
    fi
    hash="$(source_hash 2>/dev/null || true)"
    if [[ -n "$hash" ]] && reason="$(_pp_recent_failure "$hash")"; then
        _pp_emit_result false "${state:-missing}" "$reason"
        return 1
    fi
    _pp_do_fetch
}

_pp_cmd_ensure() {
    local state
    IFS=$'\t' read -r state _ _ < <(plugin_state)
    if [[ "$state" == "ok" ]]; then
        return 0
    fi
    _pp_with_lock _pp_ensure_locked
}

_pp_cmd_fetch() {
    _pp_clear_failure
    _pp_with_lock _pp_do_fetch
}

_pp_cmd_ci_deps() {
    if (( $# > 0 )); then
        printf 'Usage: player-plugin.sh ci-deps\n' >&2
        return 2
    fi
    printf '%s\n' \
        "build-essential" \
        "cmake" \
        "ninja-build" \
        "pkg-config" \
        "binutils" \
        "qt6-base-dev" \
        "qt6-declarative-dev" \
        "qt6-declarative-dev-tools" \
        "qml-qt6" \
        "qt6-qpa-plugins" \
        "qml6-module-qtquick" \
        "qml6-module-qtquick-window" \
        "qml6-module-qtqml-workerscript" \
        "libmpv-dev"
}

_pp_cmd_runtime_deps() {
    case "${1:-}" in
    debian | ubuntu)
        printf '%s\n' \
            "libmpv2" \
            "qml-qt6" \
            "qt6-qpa-plugins" \
            "qml6-module-qtquick" \
            "qml6-module-qtquick-window" \
            "qml6-module-qtqml-workerscript" \
            "curl" \
            "python3"
        ;;
    fedora)
        printf '%s\n' \
            "mpv-libs" \
            "qt6-qtdeclarative-devel" \
            "curl" \
            "python3"
        ;;
    arch)
        printf '%s\n' \
            "mpv" \
            "qt6-declarative" \
            "curl" \
            "python"
        ;;
    opensuse)
        printf '%s\n' \
            "libmpv2" \
            "qt6-declarative-tools" \
            "curl" \
            "python3"
        ;;
    gentoo)
        printf '%s\n' \
            "media-video/mpv" \
            "dev-qt/qtdeclarative" \
            "net-misc/curl" \
            "dev-lang/python"
        ;;
    *)
        printf 'player-plugin.sh: unknown distro family "%s" (expected debian, ubuntu, fedora, arch, opensuse, or gentoo)\n' "${1:-}" >&2
        return 2
        ;;
    esac
}

_pp_cmd_package() {
    local out_dir="${1:-}"
    if [[ -z "$out_dir" ]]; then
        printf 'Usage: player-plugin.sh package OUT\n' >&2
        return 2
    fi
    unset LD_LIBRARY_PATH LD_PRELOAD
    local build_dir
    build_dir="$(mktemp -d "${TMPDIR:-/tmp}/ii-mpv-pkg.XXXXXX")" || return 1
    _PP_TEMPS+=("$build_dir")

    local -a cmake_args=(-S "$SOURCE_DIR" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release)
    command -v ninja >/dev/null 2>&1 && cmake_args+=(-G Ninja)
    local qtp
    qtp="$(find_qtpaths || true)"
    [[ -n "$qtp" ]] && cmake_args+=("-DCMAKE_PREFIX_PATH=$("$qtp" --query QT_INSTALL_PREFIX)")

    cmake "${cmake_args[@]}" || return 1
    cmake --build "$build_dir" -j4 || return 1

    local built_mod="$build_dir/qml/MpvPlayer"
    [[ -f "$built_mod/qmldir" ]] || {
        printf 'player-plugin.sh: missing %s/qmldir after build\n' "$built_mod" >&2
        return 1
    }

    local dest="$out_dir/MpvPlayer"
    rm -rf "$dest"
    mkdir -p "$dest" || return 1

    shopt -s nullglob
    local f
    for f in "$built_mod"/*.so "$built_mod"/*.so.* "$built_mod"/qmldir "$built_mod"/*.qmltypes; do
        [[ -f "$f" ]] || continue
        cp -a "$f" "$dest/" || return 1
    done
    shopt -u nullglob
    find "$dest" -name '*.qrc' -delete 2>/dev/null || true

    if command -v strip >/dev/null 2>&1; then
        shopt -s nullglob
        for f in "$dest"/*.so "$dest"/*.so.*; do
            [[ -f "$f" ]] || continue
            strip --strip-unneeded "$f" || return 1
        done
        shopt -u nullglob
    fi
    find "$dest" -name '*.so*' -type f -exec chmod 0755 {} + 2>/dev/null || true
    printf 'Packaged %s/MpvPlayer\n' "$out_dir"
}

_pp_cmd_smoke_test() {
    local import_dir="${1:-}"
    if [[ -z "$import_dir" || ! -f "$import_dir/MpvPlayer/qmldir" ]]; then
        printf 'Usage: player-plugin.sh smoke-test DIR (containing MpvPlayer/qmldir)\n' >&2
        return 2
    fi
    local qml_bin="" cand
    for cand in qml6 /usr/lib/qt6/bin/qml /usr/lib64/qt6/bin/qml qml; do
        if command -v "$cand" >/dev/null 2>&1; then
            qml_bin="$(command -v "$cand")"
            break
        fi
    done
    if [[ -z "$qml_bin" ]]; then
        printf 'player-plugin.sh: no qml tool found\n' >&2
        return 1
    fi
    local tmp_qml
    tmp_qml="$(mktemp "${TMPDIR:-/tmp}/ii-mpv-smoke.XXXXXX.qml")" || return 1
    _PP_TEMPS+=("$tmp_qml")
    cat >"$tmp_qml" <<'QML'
import QtQuick
import MpvPlayer

Item {
    width: 64
    height: 64
    MpvVideo { id: vid }
    MprisPlayer { id: mpris }
    Component.onCompleted: {
        console.warn("MPV_SMOKE_OK") // Fedora turns debug messages off.
        Qt.quit()
    }
}
QML
    local out
    # Arch's Qt logs to the journal when stderr is not a terminal.
    out="$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$import_dir" timeout 15 "$qml_bin" "$tmp_qml" 2>&1)"
    printf '%s\n' "$out"
    grep -q 'MPV_SMOKE_OK' <<<"$out"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    trap _pp_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP

    cmd="${1:-status}"
    shift || true
    case "$cmd" in
    hash) source_hash ;;
    tag) release_tag; printf '\n' ;;
    status) _pp_status_json ;;
    ensure) _pp_cmd_ensure ;;
    fetch) _pp_cmd_fetch ;;
    package) _pp_cmd_package "$@" ;;
    ci-deps) _pp_cmd_ci_deps "$@" ;;
    runtime-deps) _pp_cmd_runtime_deps "$@" ;;
    smoke-test) _pp_cmd_smoke_test "$@" ;;
    *)
        awk '/^# Usage:/{u=1} u&&/^#/{sub(/^# ?/, ""); print; next} u{exit}' "${BASH_SOURCE[0]}"
        exit 2
        ;;
    esac
fi

#!/usr/bin/env bash
# Runs the newest Matugen installed instead of whichever comes first in PATH.
# The shell's own launchers put ~/.local/bin and ~/.cargo/bin ahead of /usr/bin,
# so a stale user build can shadow an up-to-date system package.
#
# Source it to get a `matugen` function (resolved once, on first call), or run it
# directly with Matugen's arguments. Builds without --source-color-index (pre-4.0)
# get the call with that option dropped; 4.x needs it to skip its colour prompt.

MATUGEN_BIN=""
MATUGEN_HAS_SOURCE_INDEX=""

_matugen_version_gt() {
    local -a a b
    local i
    IFS=. read -ra a <<< "$1"
    IFS=. read -ra b <<< "$2"
    for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
        ((10#${a[i]:-0} > 10#${b[i]:-0})) && return 0
        ((10#${a[i]:-0} < 10#${b[i]:-0})) && return 1
    done
    return 1
}

matugen_resolve() {
    [[ -n "$MATUGEN_BIN" ]] && return

    local candidate real out version best_version=""
    local -A seen=()
    while IFS= read -r candidate; do
        [[ -x "$candidate" ]] || continue
        real=$(readlink -f -- "$candidate") || real="$candidate"
        [[ -v seen["$real"] ]] && continue
        seen["$real"]=1

        out=$("$candidate" --version 2>/dev/null)
        version=0
        [[ "$out" =~ ([0-9]+(\.[0-9]+)+) ]] && version="${BASH_REMATCH[1]}"
        if [[ -z "$MATUGEN_BIN" ]] || _matugen_version_gt "$version" "$best_version"; then
            MATUGEN_BIN="$candidate"
            best_version="$version"
        fi
    done < <(type -aP matugen 2>/dev/null
        printf '%s\n' /usr/bin/matugen /usr/local/bin/matugen "$HOME/.local/bin/matugen" "$HOME/.cargo/bin/matugen")

    MATUGEN_HAS_SOURCE_INDEX=0
    if [[ -z "$MATUGEN_BIN" ]]; then
        MATUGEN_BIN="matugen"
    elif "$MATUGEN_BIN" image --help 2>&1 | grep -q -- "--source-color-index"; then
        MATUGEN_HAS_SOURCE_INDEX=1
    fi
}

_matugen_compat_image() {
    local src="$1"
    local lower="${src,,}"
    if [[ "$lower" != *.avif ]] || [[ ! -f "$src" ]] || ! command -v ffmpeg &>/dev/null; then
        printf '%s' "$src"
        return 0
    fi

    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/matugen_compat"
    mkdir -p "$cache_dir" 2>/dev/null || { printf '%s' "$src"; return 0; }

    local real_src hash cached tmp
    real_src="$(readlink -f -- "$src" 2>/dev/null || printf '%s' "$src")"
    hash="$(printf '%s' "$real_src" | md5sum | awk '{print $1}')"
    cached="$cache_dir/${hash}.png"

    if [[ ! -s "$cached" || "$src" -nt "$cached" ]]; then
        tmp="$cache_dir/.${hash}.$$.png"
        if ffmpeg -v error -nostdin -y -i "$src" -frames:v 1 -f image2 -c:v png "$tmp" 2>/dev/null && [[ -s "$tmp" ]]; then
            mv -f "$tmp" "$cached"
        else
            rm -f "$tmp"
            printf '%s' "$src"
            return 0
        fi
    fi

    printf '%s' "$cached"
}

_matugen_filter_args() {
    _matugen_args=()
    while (($#)); do
        if [[ "$MATUGEN_HAS_SOURCE_INDEX" != 1 ]]; then
            case "$1" in
                --source-color-index) shift; (($#)) && shift; continue ;;
                --source-color-index=*) shift; continue ;;
            esac
        fi
        if [[ "$1" == "image" && $# -ge 2 ]]; then
            _matugen_args+=("$1" "$(_matugen_compat_image "$2")")
            shift 2
            continue
        fi
        _matugen_args+=("$1")
        shift
    done
}

matugen() {
    matugen_resolve
    _matugen_filter_args "$@"
    command "$MATUGEN_BIN" "${_matugen_args[@]}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    matugen_resolve
    _matugen_filter_args "$@"
    exec "$MATUGEN_BIN" "${_matugen_args[@]}"
fi

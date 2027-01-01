#!/usr/bin/env bash
# rust-helpers.sh — the shell's Rust helpers: what they are, what they were
# built from, and whether that is still true.
#
# The helpers ship as source. Each one is also compiled by the CI, once per
# source hash, and downloaded from there; compiling here is the fallback, or a
# choice. Either way an update replaces `*_src/` and carries the old binary
# across untouched (PROTECTED_PATTERNS in setup-ii-p3drovfx.sh), so without a
# record a helper would keep running last month's code with no sign anywhere
# that it does.
#
# The signal is a stamp written beside each binary holding a hash of the sources
# it was built from. Stale is "stamp missing, or stamp no longer matches", which
# needs nobody to remember to bump a version and catches local edits too.
#
# The stamp also says where the binary came from: `built` here or `prebuilt`
# (downloaded). Compiling a helper that could be downloaded is a choice, so a
# helper built here stays built here: the updater and `install` rebuild it rather
# than replace it with the download. Stamps from before this say neither.
#
# Usage:
#   rust-helpers.sh list                  names of every helper
#   rust-helpers.sh status [name...]      "<name> <state>" per line
#   rust-helpers.sh outdated              names worth rebuilding: stale + unknown
#   rust-helpers.sh dir <name>            directory holding binary, sources, stamp
#   rust-helpers.sh hash <name>           hash of the current sources
#   rust-helpers.sh tag <name>            release tag of the current sources
#   rust-helpers.sh stamp <name> [origin] record the current sources as installed,
#                                         `built` (the default) or `prebuilt`
#   rust-helpers.sh build [name...]       build, install and stamp
#   rust-helpers.sh build-outdated        build whatever `outdated` lists
#   rust-helpers.sh built-here [name...]  names whose binary was compiled here,
#                                         not downloaded
#   rust-helpers.sh prebuilt              names the CI publishes prebuilt
#   rust-helpers.sh fetch [name...]       download the CI's build of the current
#                                         sources, verify, install and stamp
#   rust-helpers.sh install [name...]     fetch, or build when there is no
#                                         prebuilt (or it fails) and cargo is here,
#                                         or when it was built here
#   rust-helpers.sh install-outdated      install whatever `outdated` lists
#   rust-helpers.sh remove <name...>      delete the binary and its stamp, so the
#                                         helper reads `missing` and no update
#                                         offers it back
#
# Every helper is published prebuilt (PREBUILT below), compiled by
# .github/workflows/helpers.yml into one GitHub release per source hash: tag
# <prefix>-<first 16 hex of the hash>, assets <name>-<arch> and SHA256SUMS. Most are
# static musl builds for x86_64 and aarch64, which run on any distribution;
# app_stats_net links the system's libbpf and is built on Arch for x86_64 only. The
# hash is the same one the stamp holds, and the CI asks this script for it, so the
# download is exactly the sources beside it; a fork with other sources finds no
# release and builds instead. II_HELPERS_REPO overrides where releases are looked
# for (owner/repo).
#
# The four states:
#   ok       the binary matches the sources beside it
#   stale    it was built from sources that have since changed
#   unknown  a binary from before stamps existed, or one built by hand — it may
#            well be current, but nothing on disk says so
#   missing  never installed. Never installed implicitly either: most helpers
#            belong to a feature to opt into, and an updater that installs one
#            nobody asked for is a surprise. The feature's own page downloads it.
#
# A binary that is gone while its stamp is still there (or the binary or stamp
# of the name it had before a rename) was built once and then lost, usually to
# an updater that did not know its name yet. That reads as `stale`, not
# `missing`: the user did ask for it, so the next update offers it back.
set -uo pipefail

SCRIPTS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# Cargo's build tree lives outside the config directory: an update replaces that
# directory, and a target/ inside it went with it, so every rebuild after an
# update compiled every dependency again. Shared by all the helpers, so a common
# dependency is compiled once. install-net-helper.sh uses the same path.
CARGO_TARGET="${XDG_CACHE_HOME:-$HOME/.cache}/ii-p3drovfx/cargo-target"
# Cargo never deletes from a target dir, so it keeps every dependency version it
# ever built. Past this size it is emptied before the next build, which starts cold.
CARGO_TARGET_CAP_MB=2048

# name:directory, relative to the scripts dir. The binary is <dir>/<name>, the
# sources <dir>/<name>_src, the stamp <dir>/.<name>.stamp.
HELPERS=(
    "osk_autoshow:osk"
    "touch_gestures:touchGestures"
    "app_stats:appStats"
    "workspace_arranger:hyprland"
    "workspace_profile_manager:hyprland"
    "sni_watcher:tray"
    "health_watch:health"
    "ii_link:iiLink"
    "app_stats_net:appStats"
)

# name:installed path:installer, for helpers that do not run from beside their
# sources. app_stats_net runs as a root-owned copy with file capabilities, which
# only its installer can set (with sudo), and replacing that file drops them; so
# `build` and `fetch` hand the binary to the installer, which asks for a password,
# and status is about the installed copy. The stamp stays in the scripts dir, where updates carry it.
INSTALLERS=(
    "app_stats_net:/usr/local/lib/ii/app_stats_net:install-net-helper.sh"
)

# name:release tag prefix, for the helpers the CI publishes. Unique across both
# languages: the C++ helpers' releases are cpp-<name> (cpp-helpers.sh).
PREBUILT=(
    "osk_autoshow:osk-autoshow"
    "touch_gestures:touch-gestures"
    "app_stats:app-stats"
    "workspace_arranger:workspace-arranger"
    "workspace_profile_manager:workspace-profile-manager"
    "sni_watcher:sni-watcher"
    "health_watch:health-watch"
    "ii_link:ii-link"
    "app_stats_net:app-stats-net"
)
RELEASES_REPO="${II_HELPERS_REPO:-P3DROVFX/ii-p3drovfx}"

# name:former name, in the same directory. An updater from before the rename
# carries the old binary and stamp across and drops the new binary.
FORMER_NAMES=(
    "workspace_arranger:workspace_compactor"
)

former_name() {
    local entry
    for entry in "${FORMER_NAMES[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] && {
            printf '%s' "${entry#*:}"
            return 0
        }
    done
    return 1
}

# was_built <name> <dir> — a stamp, or anything left under the former name.
was_built() {
    local name="$1" dir="$2" old
    [[ -f "$dir/.$name.stamp" ]] && return 0
    old="$(former_name "$name")" || return 1
    [[ -e "$dir/$old" || -f "$dir/.$old.stamp" ]]
}

helper_dir() {
    local entry
    for entry in "${HELPERS[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] && {
            printf '%s' "$SCRIPTS_DIR/${entry#*:}"
            return 0
        }
    done
    printf 'rust-helpers: unknown helper "%s"\n' "$1" >&2
    return 1
}

# installer_field <name> <1|2> — the installed path (1) or installer (2) from
# INSTALLERS; fails for helpers that run from beside their sources.
installer_field() {
    local entry rest
    for entry in "${INSTALLERS[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] || continue
        rest="${entry#*:}"
        if [[ "$2" == 1 ]]; then printf '%s' "${rest%%:*}"; else printf '%s' "${rest#*:}"; fi
        return 0
    done
    return 1
}

# bin_of <name> <dir> — where the binary that runs is.
bin_of() {
    installer_field "$1" 1 || printf '%s' "$2/$1"
}

# Everything cargo actually compiles, hashed under relative names so the result
# does not change when the config directory moves. Cargo.lock is deliberately
# untracked, so a dependency bump is seen through Cargo.toml. build.rs is added
# only where there is one, so a helper without it hashes what it always did.
# .github/workflows/helpers.yml asks `hash` and `tag` for release tags.
src_hash() {
    local src="$1"
    [[ -d "$src" ]] || return 1
    (
        cd "$src" || exit 1
        inputs=(Cargo.toml src)
        [[ -f build.rs ]] && inputs+=(build.rs)
        find "${inputs[@]}" -type f -print0 2>/dev/null |
            LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
    )
}

state_of() {
    local name="$1" dir bin stamp want have
    dir="$(helper_dir "$name")" || return 1
    bin="$(bin_of "$name" "$dir")"
    stamp="$dir/.$name.stamp"
    [[ -x "$bin" ]] || {
        was_built "$name" "$dir" && printf 'stale' || printf 'missing'
        return 0
    }
    want="$(src_hash "$dir/${name}_src")" || {
        # Sources gone but a binary present: nothing to compare against, and
        # nothing the user can do about it either. Not a complaint worth making.
        printf 'ok'
        return 0
    }
    [[ -f "$stamp" ]] || {
        printf 'unknown'
        return 0
    }
    have="$(cut -d' ' -f1 <"$stamp")"
    [[ "$have" == "$want" ]] && printf 'ok' || printf 'stale'
}

# write_stamp <name> [built|prebuilt] — record the current sources as installed.
write_stamp() {
    local name="$1" origin="${2:-built}" dir hash
    dir="$(helper_dir "$name")" || return 1
    hash="$(src_hash "$dir/${name}_src")" || return 1
    printf '%s %s %s\n' "$hash" "$(date -Is)" "$origin" >"$dir/.$name.stamp"
}

# built_here <name> — the stamp says the binary was compiled on this machine.
built_here() {
    local dir
    dir="$(helper_dir "$1")" || return 1
    [[ "$(cut -d' ' -f3 "$dir/.$1.stamp" 2>/dev/null)" == built ]]
}

# trim_target — empty the shared target dir once it has grown past the cap.
trim_target() {
    local mb
    mb="$(du -sm "$CARGO_TARGET" 2>/dev/null | cut -f1)"
    [[ -n "$mb" ]] && ((mb > CARGO_TARGET_CAP_MB)) || return 0
    printf 'rust-helpers: build cache is %s MB, over %s MB: emptied, this build starts cold\n' \
        "$mb" "$CARGO_TARGET_CAP_MB" >&2
    rm -rf "$CARGO_TARGET"
}

build_one() {
    local name="$1" dir src bin
    trim_target
    dir="$(helper_dir "$name")" || return 1
    src="$dir/${name}_src"
    bin="$dir/$name"
    [[ -d "$src" ]] || {
        printf 'rust-helpers: no sources for %s\n' "$name" >&2
        return 1
    }
    local installer
    if installer="$(installer_field "$name" 2)"; then
        # It builds with cargo, installs with sudo and stamps; see INSTALLERS.
        bash "$dir/$installer"
        return
    fi
    command -v cargo >/dev/null 2>&1 || {
        printf 'rust-helpers: cargo is not installed\n' >&2
        return 1
    }
    # Cargo judges its own sources fresh by mtime, and an update writes them with
    # the commit's time (git archive), which can predate the last build in the
    # shared target dir: it would keep that binary and the stamp would lie.
    # Touched, the helper's own crate always recompiles; its dependencies do not.
    find "$src" -path "$src/target" -prune -o -type f -exec touch {} + || return 1
    ( cd "$src" && cargo build --release --target-dir "$CARGO_TARGET" ) || return 1
    # Installed through a rename: the previous helper is usually still running,
    # and writing over a running executable is ETXTBSY — cp fails and throws
    # away a compile that worked. A rename leaves it on the old inode.
    cp "$CARGO_TARGET/release/$name" "$bin.new" || return 1
    mv -f "$bin.new" "$bin" || return 1
    write_stamp "$name" || return 1
    # Whatever is left under the former name only keeps `was_built` answering.
    local old
    old="$(former_name "$name")" && rm -f "$dir/$old" "$dir/.$old.stamp"
    return 0
}

# release_tag <name> — the tag the CI publishes these sources under.
release_tag() {
    local prefix dir hash
    prefix="$(prebuilt_prefix "$1")" || {
        printf 'rust-helpers: %s is not published prebuilt\n' "$1" >&2
        return 1
    }
    dir="$(helper_dir "$1")" || return 1
    hash="$(src_hash "$dir/${1}_src")" || return 1
    printf '%s-%s' "$prefix" "${hash:0:16}"
}

prebuilt_prefix() {
    local entry
    for entry in "${PREBUILT[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] && {
            printf '%s' "${entry#*:}"
            return 0
        }
    done
    return 1
}

# fetch_one <name> — the CI's build of exactly these sources, checked against the
# release's SHA256SUMS, installed through the same rename as a local build.
fetch_one() {
    local name="$1" tag dir arch base tmp want have installer
    tag="$(release_tag "$name")" || return 1
    dir="$(helper_dir "$name")" || return 1
    case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    aarch64 | arm64) arch=aarch64 ;;
    *)
        printf 'rust-helpers: no prebuilt %s for %s\n' "$name" "$(uname -m)" >&2
        return 1
        ;;
    esac
    command -v curl >/dev/null 2>&1 || {
        printf 'rust-helpers: curl is not installed\n' >&2
        return 1
    }
    base="https://github.com/$RELEASES_REPO/releases/download/$tag"
    tmp="$(mktemp -d)" || return 1
    if ! curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 --speed-limit 1 --speed-time 20 -o "$tmp/$name" "$base/$name-$arch" ||
        ! curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 --speed-limit 1 --speed-time 20 -o "$tmp/SHA256SUMS" "$base/SHA256SUMS"; then
        rm -rf "$tmp"
        printf 'rust-helpers: no prebuilt %s for these sources (%s) on %s yet\n' "$name" "${tag##*-}" "$arch" >&2
        return 1
    fi
    want="$(awk -v f="$name-$arch" '$2 == f || $2 == "*" f { print $1 }' "$tmp/SHA256SUMS")"
    have="$(sha256sum "$tmp/$name" | cut -d' ' -f1)"
    if [[ -z "$want" || "$want" != "$have" ]]; then
        rm -rf "$tmp"
        printf 'rust-helpers: the downloaded %s does not match SHA256SUMS\n' "$name" >&2
        return 1
    fi
    chmod 755 "$tmp/$name"
    if installer="$(installer_field "$name" 2)"; then
        # Its installer puts it in place with its capabilities, and stamps it.
        local rc=0
        bash "$dir/$installer" install --from "$tmp/$name" || rc=$?
        rm -rf "$tmp"
        return "$rc"
    fi
    # Copied beside the binary first: /tmp is often another filesystem, and only a
    # rename on the same one leaves a running helper on its old inode.
    cp "$tmp/$name" "$dir/$name.new" && mv -f "$dir/$name.new" "$dir/$name" || {
        rm -rf "$tmp" "$dir/$name.new"
        return 1
    }
    rm -rf "$tmp"
    write_stamp "$name" prebuilt
}

# install_one <name> — the prebuilt when there is one and the helper was not
# built here, else a local build.
install_one() {
    local name="$1"
    if prebuilt_prefix "$name" >/dev/null && ! built_here "$name"; then
        local rc=0
        fetch_one "$name" && return 0 || rc=$?
        # The installer's root prompt was declined: a build would only ask again.
        ((rc == 3)) && return 3
        printf 'rust-helpers: building %s here instead\n' "$name" >&2
    fi
    build_one "$name"
}

# remove_one <name> — the stamp goes too: a stamp without its binary reads as
# `stale`, which every update offers back. Anything left under a former name
# counts as built (was_built), so it goes as well.
remove_one() {
    local name="$1" dir installer old
    dir="$(helper_dir "$name")" || return 1
    if installer="$(installer_field "$name" 2)"; then
        bash "$dir/$installer" uninstall || return 1
    fi
    rm -f "$dir/$name" "$dir/.$name.stamp" || return 1
    if old="$(former_name "$name")"; then
        rm -f "$dir/$old" "$dir/.$old.stamp" || return 1
    fi
}

names_from_args() {
    if (($# > 0)); then
        printf '%s\n' "$@"
        return 0
    fi
    local entry
    for entry in "${HELPERS[@]}"; do printf '%s\n' "${entry%%:*}"; done
}

cmd="${1:-status}"
shift || true
rc=0

case "$cmd" in
list)
    names_from_args
    ;;
status)
    while IFS= read -r name; do
        printf '%s %s\n' "$name" "$(state_of "$name")" || rc=1
    done < <(names_from_args "$@")
    ;;
outdated)
    while IFS= read -r name; do
        case "$(state_of "$name")" in
        stale | unknown) printf '%s\n' "$name" ;;
        esac
    done < <(names_from_args "$@")
    ;;
dir)
    helper_dir "${1:?helper name required}" || exit 1
    printf '\n'
    ;;
hash)
    dir="$(helper_dir "${1:?helper name required}")" || exit 1
    src_hash "$dir/${1}_src" || exit 1
    ;;
tag)
    release_tag "${1:?helper name required}" || exit 1
    printf '\n'
    ;;
stamp)
    case "${2:-built}" in
    built | prebuilt) ;;
    *)
        printf 'rust-helpers: the origin is built or prebuilt, not "%s"\n' "$2" >&2
        exit 2
        ;;
    esac
    write_stamp "${1:?helper name required}" "${2:-built}" || exit 1
    ;;
build)
    while IFS= read -r name; do
        build_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
build-outdated)
    while IFS= read -r name; do
        case "$(state_of "$name")" in
        stale | unknown) ;;
        *) continue ;;
        esac
        build_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
built-here)
    while IFS= read -r name; do
        built_here "$name" && printf '%s\n' "$name"
    done < <(names_from_args "$@")
    ;;
prebuilt)
    for entry in "${PREBUILT[@]}"; do printf '%s\n' "${entry%%:*}"; done
    ;;
fetch)
    if (($# == 0)); then
        set -- $(for entry in "${PREBUILT[@]}"; do printf '%s ' "${entry%%:*}"; done)
    fi
    for name in "$@"; do
        # 3 (a declined privileged install) passes through, see install_one.
        fetch_one "$name" || rc=$?
    done
    ;;
install)
    while IFS= read -r name; do
        install_one "$name" || rc=$?
    done < <(names_from_args "$@")
    ;;
install-outdated)
    while IFS= read -r name; do
        case "$(state_of "$name")" in
        stale | unknown) ;;
        *) continue ;;
        esac
        install_one "$name" || rc=1
    done < <(names_from_args "$@")
    ;;
remove)
    # Never every helper by default, unlike the commands above.
    (($# > 0)) || {
        printf 'rust-helpers: remove needs helper names\n' >&2
        exit 2
    }
    for name in "$@"; do
        remove_one "$name" || rc=1
    done
    ;;
*)
    # The usage block itself, rather than a second copy of it kept in sync.
    awk '/^# Usage:/{u=1} u&&/^#/{sub(/^# ?/, ""); print; next} u{exit}' "${BASH_SOURCE[0]}"
    exit 2
    ;;
esac

exit "$rc"

#!/usr/bin/env bash
# install-net-helper.sh — build and install app_stats_net, the eBPF helper that gives
# the App usage app exact per-app network data.
#
#   install-net-helper.sh                     build, then install with sudo
#   install-net-helper.sh install --from F    install the binary F (a download) with sudo
#   install-net-helper.sh status              installed? capabilities set? same build as the sources?
#   install-net-helper.sh uninstall           remove it (the sampler falls back on its own)
#
# Why sudo, once: the kernel only lets a process load eBPF programs and attach them to
# the root cgroup with CAP_BPF, CAP_PERFMON and CAP_NET_ADMIN. Those are granted as
# file capabilities on a root-owned copy, so the helper never runs as root and nothing
# runs at all unless the sampler starts it. Only the wheel group may execute it, since
# it can see every user's per-process traffic.
#
# Replacing the file drops its capabilities, so every install goes through here:
# rust-helpers.sh lists it, its `build` runs this script and its `fetch` hands the
# verified download to `install --from`, and so does the updater, which asks first.
# Each install stamps the binary for rust-helpers.sh (built or prebuilt), so its
# status also covers a run of this script by hand.
set -euo pipefail

DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SRC="$DIR/app_stats_net_src"
# Outside the config directory so an update keeps it; see CARGO_TARGET in rust-helpers.sh.
BUILT="${XDG_CACHE_HOME:-$HOME/.cache}/ii-p3drovfx/cargo-target/release/app_stats_net"
DEST="/usr/local/lib/ii/app_stats_net"
CAPS="cap_bpf,cap_perfmon,cap_net_admin=ep"
# The askpass prompt when one is configured, so this also runs without a terminal.
SUDO=(sudo)
[[ -n "${SUDO_ASKPASS:-}" ]] && SUDO=(sudo -A)
# The shell itself (services/RustHelperBuild.qml) asks through polkit, whose agent
# it is, like its Quickshell rebuild does.
[[ "${II_ROOT:-}" == pkexec ]] && SUDO=(pkexec)

status() {
    if [[ ! -e "$DEST" ]]; then
        echo "not installed"
        return 1
    fi
    local caps
    caps="$(getcap "$DEST" 2>/dev/null || true)"
    echo "installed: $DEST"
    echo "capabilities: ${caps#"$DEST "}"
    # The stamp, not the cargo output: a downloaded build never passed through it.
    echo "build: $(bash "$DIR/../rust-helpers.sh" status app_stats_net | cut -d' ' -f2) (rust-helpers.sh status)"
}

# put_in_place <binary> <built|prebuilt> — the root-owned copy, its capabilities, the stamp.
put_in_place() {
    local rc=0
    "${SUDO[@]}" sh -c "install -d -o root -g root -m 0755 '$(dirname "$DEST")' \
        && install -o root -g wheel -m 0750 '$1' '$DEST' \
        && setcap '$CAPS' '$DEST'" || rc=$?
    # pkexec exits 126 when its dialog is dismissed. Said apart from a failure
    # (exit 3), so the shell does not answer a "no" by compiling and asking again.
    if ((rc == 126)) && [[ "${SUDO[0]}" == pkexec ]]; then
        echo "authorization was cancelled" >&2
        exit 3
    fi
    ((rc == 0)) || exit "$rc"
    bash "$DIR/../rust-helpers.sh" stamp app_stats_net "$2"
    status
    echo "The sampler picks it up the next time it starts (reopen App usage, or toggle network data)."
}

case "${1:-install}" in
status)
    status
    ;;
uninstall)
    "${SUDO[@]}" rm -f "$DEST"
    "${SUDO[@]}" rmdir --ignore-fail-on-non-empty "$(dirname "$DEST")" 2>/dev/null || true
    echo "removed $DEST"
    ;;
install)
    getent group wheel >/dev/null || { echo "there is no wheel group to restrict the helper to" >&2; exit 1; }
    if [[ "${2:-}" == --from ]]; then
        from="${3:?--from needs a file}"
        [[ -f "$from" ]] || { echo "no such file: $from" >&2; exit 1; }
        # The download links the system's libbpf. Asked of the loader now, while
        # nothing is replaced yet: one that cannot load is better built here.
        out="$(LD_TRACE_LOADED_OBJECTS=1 "$from" 2>&1 </dev/null)" && [[ "$out" != *"not found"* ]] || {
            echo "the downloaded helper cannot load here (install libbpf): $(grep -m1 'not found' <<<"$out")" >&2
            exit 1
        }
        put_in_place "$from" prebuilt
        exit 0
    fi
    command -v cargo >/dev/null || { echo "cargo is not installed" >&2; exit 1; }
    command -v clang >/dev/null || { echo "clang is not installed (needed to compile the eBPF program)" >&2; exit 1; }
    [[ -f /usr/include/bpf/libbpf.h ]] || { echo "libbpf headers are missing (install libbpf)" >&2; exit 1; }
    # Touched so cargo cannot keep an older build from the shared target dir; see
    # build_one in rust-helpers.sh.
    find "$SRC" -path "$SRC/target" -prune -o -type f -exec touch {} +
    (cd "$SRC" && cargo build --release --target-dir "${BUILT%/release/*}")
    put_in_place "$BUILT" built
    ;;
*)
    sed -n '2,9p' "$0"
    exit 2
    ;;
esac

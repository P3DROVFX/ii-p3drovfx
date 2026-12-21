#!/usr/bin/env bash
# qs-guard.sh — start Quickshell, and say so when it cannot run.
#
# The shell is its own notification daemon, so when it fails to start nothing on
# screen says why. The usual reason is a Qt update: a Quickshell built against the
# previous Qt crashes, or runs without loading its config. This starts the shell
# and watches it:
#
#   - on a startup failure, `qs --private-check-compat` checks the Qt ABI;
#   - a shell that exits with an error in its first 30 s is tried once more, and
#     one that never answers over IPC (its config did not load) has not started;
#   - when it has not started and Qt is the reason, a terminal opens on
#     qs-rebuild.sh, which rebuilds the package once you say yes;
#   - a crash later on restarts it, at most 3 times in 10 minutes;
#   - once the shell is up, ii's patched Quickshell (quickshell-ii-git, Arch and
#     Fedora) is checked against the patches and build options this config
#     ships (`qs-build.sh check`, in the background); when it is outdated, the
#     rebuild is offered: on the first start after the change, then at most once
#     every 7 days while it stays outdated.
#
# Stopping the shell on purpose (`qs kill`, killall, Ctrl+Super+R) ends it with a
# clean exit or SIGTERM, which the guard takes as "stopped" and exits with it.
#
# Messages go through Hyprland's own notifications (`hyprctl notify`), which need
# no notification daemon. Settings: health.guard.enable, health.guard.openTerminal.
#
# Usage: qs-guard.sh [quickshell args]   (default: -c ii)
# QS_GUARD_DRY=1 prints the notifications and the terminal command instead.

set -u

args=("$@")
((${#args[@]} > 0)) || args=(-c ii)
# The shell and every process it spawns inherit this directory. A launcher's
# temp dir gets deleted under it, and git then refuses to run at all
# ("Unable to read current working directory"), which the update check
# reported as "Remote unreachable" for the whole session.
cd "$HOME" 2>/dev/null || cd /
# The allocator setting every other shell start uses (see hyprland/execs.lua).
export MALLOC_CONF="${MALLOC_CONF:-narenas:1}"

# One-shot boot trace: `touch ~/.cache/ii-boot-trace/enable`, then log in. The flag
# is consumed here, so only the next start is traced (scripts/startup/boot-trace.py).
trace_flag="${XDG_CACHE_HOME:-$HOME/.cache}/ii-boot-trace/enable"
if [[ -e "$trace_flag" ]] && rm -f "$trace_flag"; then
    export II_BOOT_TRACE=1
    setsid -f python3 -I "$(dirname "$(readlink -f "$0")")/../startup/boot-trace.py" 20 >/dev/null 2>&1 </dev/null
fi

config="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"

have() { command -v "$1" >/dev/null 2>&1; }

# opt <jq path> <default>: a boolean from the shell's config. jq's `//` would turn
# a stored false into the default, so null is tested for instead.
opt() {
    local v=""
    have jq && v="$(jq -r "$1 | if . == null then \"$2\" else tostring end" "$config" 2>/dev/null)"
    if [[ "$v" == true || "$v" == false ]]; then printf '%s' "$v"; else printf '%s' "$2"; fi
}

# notify <icon> <seconds> <text>. Hyprland's icons: 0 warning, 1 info, 3 error.
notify() {
    if [[ -n "${QS_GUARD_DRY:-}" ]]; then
        printf 'notify[%s]: %s\n' "$1" "$3" >&2
        return 0
    fi
    if have hyprctl && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] &&
        hyprctl notify "$1" "$(($2 * 1000))" 0 "fontsize:15 $3" >/dev/null 2>&1; then
        return 0
    fi
    # Only a daemon that already runs: activating one by D-Bus can hang here.
    if have notify-send && have busctl && busctl --user status org.freedesktop.Notifications >/dev/null 2>&1; then
        notify-send -u critical -a Quickshell Quickshell "$3" && return 0
    fi
    printf 'qs-guard: %s\n' "$3" >&2
    # Only the log saw it.
    return 1
}

if ! have qs; then
    notify 3 600 "Quickshell is not installed, so the shell cannot start."
    exit 127
fi
# Screen for a disabled setting before asking jq which section owns it.
if [[ -r "$config" ]] && grep -zEq '"enable"[[:space:]]*:[[:space:]]*"?false|\\u[[:xdigit:]]{4}' "$config" &&
    [[ "$(opt .health.guard.enable true)" == false ]]; then
    exec qs "${args[@]}"
fi

# ── Qt ──────────────────────────────────────────────────────────────────
built="" installed=""
qt_ok=true

check_qt_compat() {
    local compat
    qt_ok=true
    built="" installed=""
    compat="$(qs --private-check-compat 2>&1)" && return 0
    qt_ok=false
    compat="$(sed 's/\x1b\[[0-9;]*m//g' <<<"$compat")"
    [[ "$compat" =~ built\ against\ Qt\ ([0-9.]+) ]] && built="${BASH_REMATCH[1]}"
    [[ "$compat" =~ updated\ to\ Qt\ ([0-9.]+) ]] && installed="${BASH_REMATCH[1]}"
    return 0
}

resolve_scripts() {
    [[ -n "${dir:-}" ]] && return 0
    local script
    script="$(readlink -f "${BASH_SOURCE[0]}")"
    dir="${script%/*}"
    rebuild_cmd="${dir/#$HOME/\~}/qs-rebuild.sh"
}

qt_mismatch_text() {
    if [[ -n "$built" && -n "$installed" ]]; then
        printf 'Quickshell was built for Qt %s, but Qt %s is installed' "$built" "$installed"
    else
        printf 'Quickshell does not match the installed Qt'
    fi
}

# open_terminal [command...]: the rebuild in a terminal; qs-rebuild.sh by default.
open_terminal() {
    [[ "$(opt .health.guard.openTerminal true)" == true ]] || return 1
    local term=""
    have jq && term="$(jq -r '.apps.terminal // empty' "$config" 2>/dev/null)"
    [[ -n "$term" ]] || term="kitty -1"
    local cmd
    read -ra cmd <<<"$term"
    if (($# > 0)); then
        cmd+=(-e "$@")
    else
        cmd+=(-e bash "$dir/qs-rebuild.sh" "${args[@]}")
    fi
    # setsid -f succeeds before the exec, so a missing terminal would pass for open.
    have "${cmd[0]}" || return 1
    if [[ -n "${QS_GUARD_DRY:-}" ]]; then
        printf 'terminal: %s\n' "${cmd[*]}" >&2
        return 0
    fi
    setsid -f "${cmd[@]}" >/dev/null 2>&1 </dev/null
}

# describe <status>: "SIGSEGV" for a signal, "exit code 1" otherwise.
describe() {
    if (($1 > 128)); then
        printf 'SIG%s' "$(kill -l "$(($1 - 128))" 2>/dev/null || printf '%s' "$(($1 - 128))")"
    else
        printf 'exit code %s' "$1"
    fi
}

loaded() {
    qs "${args[@]}" ipc show 2>/dev/null | grep -q '^target '
}

# wayland_alive: true while the Wayland compositor for this session is still
# reachable. When Hyprland crashes or the session ends, its stale socket stays
# on tmpfs briefly (Connection refused); spawning qs into it makes Qt call
# QMessageLogger::fatal -> abort() (SIGABRT) in createPlatformIntegration().
wayland_alive() {
    local check="${1:-full}"
    if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
        local wl_sock="$WAYLAND_DISPLAY"
        [[ "$wl_sock" == /* ]] || wl_sock="${XDG_RUNTIME_DIR:-/run/user/$UID}/$wl_sock"
        [[ -S "$wl_sock" ]] || return 1
        [[ "$check" == socket ]] && return 0
        if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && have hyprctl; then
            if have timeout; then
                timeout 2 hyprctl version >/dev/null 2>&1 || return 1
            else
                hyprctl version >/dev/null 2>&1 || return 1
            fi
        elif have python3; then
            python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM); s.settimeout(1); s.connect(sys.argv[1]); s.close()' "$wl_sock" 2>/dev/null || return 1
        fi
        return 0
    fi
    [[ -n "${DISPLAY:-}" ]]
}

not_started() {
    resolve_scripts
    check_qt_compat
    if [[ "$qt_ok" == false ]]; then
        if open_terminal; then
            notify 3 120 "The shell cannot start. $(qt_mismatch_text). A terminal is open to rebuild it."
        else
            notify 3 3600 "The shell cannot start. $(qt_mismatch_text). Rebuild it: $rebuild_cmd"
        fi
    else
        notify 3 600 "The shell cannot start ($1). See what it logged: qs log ${args[*]}"
    fi
}

# ── Patches ─────────────────────────────────────────────────────────────
# An update can ship new patches or build options for quickshell-ii-git, which
# only a rebuild brings in (qs-build.sh compares a stamp the package records).
# The updater rebuilds it itself; this covers an updater too old to know, and a
# rebuild that was declined. Run once the shell is up, in the background: the
# check is ~10 ms where it does not apply (NixOS, other distributions: exit 3)
# and a package query plus a hash of the recipe on Arch and Fedora. Not while Qt
# mismatches: that rebuild comes first and records the new stamp too.
offer_file="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/qs-build-offered"
OFFER_EVERY=$((7 * 24 * 3600))

offer_patch_rebuild() {
    resolve_scripts
    local qsbuild builder
    qsbuild="$(cd -P "$dir/../quickshell-build" 2>/dev/null && pwd)"
    builder="$qsbuild/qs-build.sh"
    # This profile supplies file-based QML through the config, independently of the patch set.
    [[ -f "$dir/../../../.ii-local-qml" ]] && return 0
    [[ -n "$qsbuild" && -f "$builder" ]] || return 0
    [[ "$(bash "$builder" check 2>/dev/null)" == outdated ]] || return 0
    check_qt_compat
    [[ "$qt_ok" == true ]] || return 0
    # Built on purpose from another checkout that still exists (a developer's
    # tree with its own patches): offering this tree's set would undo it.
    local src
    src="$(bash "$builder" source 2>/dev/null)"
    [[ -n "$src" && "$src" != "$qsbuild" && -d "$src" ]] && return 0
    # The offer is keyed on what would be built (the build stamp): a newer change
    # is offered at once, the same one again only after OFFER_EVERY. The updater
    # writes the same file when it asked itself.
    local key now last_key="" last_at=0
    key="$(bash "$builder" stamp 2>/dev/null)"
    [[ -n "$key" ]] || return 0
    now="$(date +%s)"
    [[ -r "$offer_file" ]] && read -r last_key last_at <"$offer_file"
    [[ "$last_key" == "$key" ]] && ((now - ${last_at:-0} < OFFER_EVERY)) && return 0
    local build_cmd="${builder/#$HOME/\~}" shown=false
    local text="Quickshell (quickshell-ii-git) was built from other patches or build options than this config ships."
    # shellcheck disable=SC2016 # $1 expands in the terminal's bash, not here.
    if open_terminal bash -c 'bash "$1" install; printf "\nPress Enter to close. "; read -r _' _ "$builder"; then
        shown=true
        notify 1 30 "$text A terminal is open to rebuild it; the new build runs after the next restart."
    elif notify 1 120 "$text Rebuild it: $build_cmd install"; then
        shown=true
    fi
    # Not recorded when nobody saw it: the next start tries again.
    [[ "$shown" == true ]] || return 0
    mkdir -p "$(dirname "$offer_file")" && printf '%s %s\n' "$key" "$now" >"$offer_file"
}

# ── Running it ──────────────────────────────────────────────────────────
child=0
trap '((child > 0)) && kill -TERM "$child" 2>/dev/null; exit 0' TERM INT HUP

early=0
crashes=()
display_check=socket
# Read ahead the pages the last session touched (scripts/startup/preload.py): at
# login the bar otherwise waits on them one page fault at a time. Asynchronous.
preload="$(dirname "$(readlink -f "$0")")/../startup/preload.py"
[[ -r "$preload" ]] && have python3 && python3 -I "$preload" warm >/dev/null 2>&1 </dev/null &
while :; do
    wayland_alive "$display_check" || exit 0
    display_check=full
    started=$SECONDS
    qs "${args[@]}" &
    child=$!

    # A shell whose config failed to load keeps running and shows nothing. It
    # answers over IPC once its config is up, which takes well under a second.
    up=false
    for ((i = 0; i < 45; i++)); do
        sleep 1
        kill -0 "$child" 2>/dev/null || break
        if loaded; then
            up=true
            break
        fi
    done
    if [[ "$up" == false ]] && kill -0 "$child" 2>/dev/null; then
        # Left running: a config fixed on disk hot-reloads into it.
        not_started "its config did not load"
    fi
    if [[ "$up" == true && -z "${patches_checked:-}" ]]; then
        patches_checked=1
        offer_patch_rebuild </dev/null &
        # Once startup has settled, refresh the list the next login reads ahead.
        [[ -r "$preload" ]] && have python3 &&
            (sleep 20 && kill -0 "$child" 2>/dev/null && python3 -I "$preload" record "$child") >/dev/null 2>&1 </dev/null &
    fi

    wait "$child"
    rc=$?
    child=0
    ran=$((SECONDS - started))

    # Quit, HUP, INT, KILL, TERM: stopped on purpose.
    case "$rc" in 0 | 129 | 130 | 137 | 143) exit 0 ;; esac
    # Compositor died (Hyprland crash / session exit): don't respawn into a dead display.
    wayland_alive || exit 0
    # Started again from elsewhere in the meantime: that one is the shell now.
    loaded && exit 0

    if ((ran < 30)); then
        early=$((early + 1))
        if ((early < 2)); then
            sleep 2
            continue
        fi
        not_started "$(describe "$rc")"
        exit 1
    fi
    early=0

    now=$SECONDS
    recent=()
    for t in "${crashes[@]}"; do
        ((now - t < 600)) && recent+=("$t")
    done
    crashes=("${recent[@]}" "$now")
    if ((${#crashes[@]} > 3)); then
        notify 3 600 "The shell crashed again ($(describe "$rc")), 4 times in 10 minutes, so it was left stopped. Ctrl+Super+R starts it."
        exit 1
    fi
    resolve_scripts
    check_qt_compat
    if [[ "$qt_ok" == false ]]; then
        notify 0 30 "The shell crashed ($(describe "$rc")) and was restarted. $(qt_mismatch_text): $rebuild_cmd"
    else
        notify 0 15 "The shell crashed ($(describe "$rc")) and was restarted."
    fi
    sleep 1
done

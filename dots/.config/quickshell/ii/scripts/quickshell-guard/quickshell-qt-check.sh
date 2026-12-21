#!/usr/bin/env bash
# quickshell-qt-check.sh — run by the pacman hook ii-quickshell-qt.hook, as root,
# after Qt or Quickshell was installed or upgraded.
#
# Installed as /usr/local/lib/ii/quickshell-qt-check by install-hook.sh. When the
# installed Quickshell was built against another Qt it says so in pacman's output,
# and on every running Hyprland session: the running shell keeps the old Qt loaded
# and works until it is restarted, so the moment to rebuild is now, before a
# logout or a reboot leaves a shell that may not start.
#
# The rebuild cannot happen here: this runs as root inside pacman's transaction,
# makepkg refuses root, and nothing can be installed until pacman exits. So the
# running shell is told instead (services/maintenance/QuickshellRebuild.qml): it offers the
# rebuild in its own notification and runs it in the background once accepted.

set -u

command -v quickshell >/dev/null 2>&1 || exit 0
out="$(quickshell --private-check-compat 2>&1)" && exit 0
out="$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out")"

built="" installed=""
[[ "$out" =~ built\ against\ Qt\ ([0-9.]+) ]] && built="${BASH_REMATCH[1]}"
[[ "$out" =~ updated\ to\ Qt\ ([0-9.]+) ]] && installed="${BASH_REMATCH[1]}"
what="Quickshell does not match the installed Qt."
[[ -n "$built" && -n "$installed" ]] && what="Quickshell was built for Qt $built, but Qt $installed is now installed."
# Shown to the user, who reads ~ as their own home; root's $HOME would be wrong.
# shellcheck disable=SC2088
rebuild="~/.config/quickshell/ii/scripts/quickshell-guard/qs-rebuild.sh"

printf '\n'
printf '  ==> WARNING: Quickshell needs a rebuild\n'
printf '      %s\n' "$what"
printf '      Rebuild it before you log out or reboot, or the shell may not start:\n'
printf '        %s\n\n' "$rebuild"

# The shell answers "ok" once it has the offer; `qs ipc call` exits 0 even when
# the target is missing (a shell older than the offer). "silent" is do-not-disturb,
# which would drop its notification.
offered() {
    local home
    home="$(getent passwd "$1" | cut -d: -f6)"
    [[ -n "$home" ]] || return 1
    [[ "$(timeout 5 runuser -u "$1" -- env HOME="$home" XDG_RUNTIME_DIR="/run/user/$2" \
        qs -c ii ipc call quickshellRebuild offer 2>/dev/null)" == ok ]]
}

# Without the shell's offer, Hyprland's own notification: Hyprland draws it, no
# notification daemon is involved. A socket left behind by an old session just
# refuses the connection.
declare -A told=()
for sock in /run/user/*/hypr/*/.socket.sock; do
    [[ -S "$sock" ]] || continue
    sig="$(basename "$(dirname "$sock")")"
    uid="$(stat -c %u "$sock")"
    user="$(id -nu "$uid" 2>/dev/null)" || continue
    if [[ -z "${told[$uid]:-}" ]]; then
        told[$uid]=no
        offered "$user" "$uid" && told[$uid]=yes
    fi
    [[ "${told[$uid]}" == yes ]] && continue
    runuser -u "$user" -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$sig" \
        hyprctl notify 0 600000 0 "fontsize:15 $what Rebuild it before you log out or reboot: $rebuild" \
        >/dev/null 2>&1 || true
done
exit 0

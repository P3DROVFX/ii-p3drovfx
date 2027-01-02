#!/usr/bin/env bash
# Swaps the full shell for a light one and back. Each way is a new process, which is what
# gives all the memory back: see services/FullGameMode.qml.
#   swap.sh enter <restoreHyprland 0|1|keep> [gameMode|gamesHub]
#   swap.sh exit
#   swap.sh recover   (run by the full shell when it boots after one of them)
# gameMode.qml is only the game overlay, over a game that is already open. apps/gamesHub is
# the gaming mode: the library of games in place of the desktop.
#
# Started with `setsid -f` from the shell it is about to kill, so it survives `qs kill`.
# $state/active marks a session; it holds whether Hyprland's game mode overrides were added
# by entering (1) and must be removed on the way back, and `keep` leaves it as it was, for
# going from one light shell to the other. The full shell reads it on boot, so leaving and
# a plain shell restart restore things the same way.
set -u

# -P: the gaming mode calls this through its link to this folder, and following the link by
# name ended in its own folder. Nothing was there to close, so it went on running.
dir="$(cd -P "$(dirname "$0")/../.." && pwd)"
# The file each light shell starts from.
entry() {
    case "$1" in
    gamesHub) echo "$dir/apps/gamesHub/shell.qml" ;;
    *) echo "$dir/$1.qml" ;;
    esac
}

state="${XDG_RUNTIME_DIR:-/tmp}/ii-game-mode"
mkdir -p "$state"

# Wallpapers painted by other processes (mpvpaper ~0.5 GB, Wallpaper Engine) go down too.
# Their exact command lines are kept so leaving starts them as they were.
wallpaper_pids() {
    pgrep -x mpvpaper
    pgrep -f '^(\S*/)?linux-wallpaperengine( |$)'
}

# Every process that runs that file, by what it was started with. `qs kill` ends one of them,
# and only if it still answers. The path may be written with a link in it.
light_pids() {
    pgrep -f -- '(quickshell|qs) .*-p [^ ]*/(gameMode\.qml|apps/gamesHub/shell\.qml)( |$)'
}

# `qs kill` asks, which lets it close its helpers. One that is still there after that is ended.
stop_light_shells() {
    local name pids i
    for name in gameMode gamesHub; do
        qs kill -p "$(entry "$name")" >/dev/null 2>&1
    done
    for i in $(seq 30); do
        pids="$(light_pids)"
        [ -z "$pids" ] && return
        case "$i" in
        15) kill $pids 2>/dev/null ;;
        25) kill -9 $pids 2>/dev/null ;;
        esac
        sleep 0.1
    done
}

# One jemalloc arena instead of four per CPU: see hypr/hyprland/execs.lua.
start_full_shell() {
    MALLOC_CONF=narenas:1 setsid -f qs -c ii >/dev/null 2>&1 9>&- </dev/null
}

# A shell that cannot load its file exits at once, and would leave a screen with nothing on
# it and no key that works. In that case the full shell comes back, and says so.
start_light_shell() {
    local name="$1" token="$$-$1" pid memory=narenas:1
    # The hub plays a video and then does nothing for hours: what it took is given back in
    # seconds, by a thread of the allocator, and not when something else is allocated.
    [ "$name" = gamesHub ] && memory=narenas:1,background_thread:true,dirty_decay_ms:2000,muzzy_decay_ms:0
    echo "$token" > "$state/light"
    MALLOC_CONF=$memory setsid qs -p "$(entry "$name")" >"$state/$name.log" 2>&1 9>&- </dev/null &
    pid=$!
    # From here on another swap may run: leaving right away is allowed.
    exec 9>&-
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.5
        [ "$(cat "$state/light" 2>/dev/null)" = "$token" ] || return 0
        kill -0 "$pid" 2>/dev/null && continue
        # Quickshell starts itself again after a crash, as another process.
        qs list -p "$(entry "$name")" >/dev/null 2>&1 && return 0
        rm -f "$state/light"
        start_full_shell
        sleep 4
        notify-send -a Shell "Gaming mode did not open" "The reason is in $state/$name.log" 2>/dev/null
        return 1
    done
}

# Two swaps at a time (a key held down) would each kill what the other starts. The shells
# close this descriptor, or they would hold the lock for as long as they live.
case "${1:-}" in
enter | exit)
    exec 9>"$state/lock"
    flock -n 9 || exit 0
    ;;
esac

case "${1:-}" in
enter)
    restore="${2:-0}"
    name="${3:-gameMode}"
    [ -f "$(entry "$name")" ] || { echo "no $name.qml" >&2; exit 2; }
    if [ "$restore" != keep ] || [ ! -s "$state/active" ]; then
        rm -f "$state"/wallpaper.*
        [ "$restore" = 1 ] && echo 1 > "$state/active" || echo 0 > "$state/active"
        i=0
        for pid in $(wallpaper_pids); do
            cp "/proc/$pid/cmdline" "$state/wallpaper.$i" 2>/dev/null && i=$((i + 1))
        done
    fi
    if [ "$restore" = keep ]; then
        stop_light_shells
    else
        qs kill -c ii >/dev/null 2>&1 || killall qs quickshell 2>/dev/null
        # One that stayed from another time would be under the new one.
        stop_light_shells
    fi
    for pid in $(wallpaper_pids); do kill "$pid" 2>/dev/null; done
    start_light_shell "$name"
    ;;
exit)
    rm -f "$state/light"
    stop_light_shells
    start_full_shell
    ;;
recover)
    stop_light_shells
    if [ -z "$(wallpaper_pids)" ]; then
        for f in "$state"/wallpaper.*; do
            [ -s "$f" ] && xargs -0 -a "$f" setsid -f >/dev/null 2>&1 </dev/null
        done
    fi
    rm -f "$state"/wallpaper.* "$state/active" "$state/light"
    ;;
*)
    echo "usage: $0 enter <0|1|keep> [gameMode|gamesHub] | exit | recover" >&2
    exit 2
    ;;
esac

#!/usr/bin/env bash
# Shared desktop, "Open with", Settings and shell entry. Never start the main shell here.
# Usage: launch.sh [--floating|--tiling|--run|--swap] [--] [FILE|file://URI]...
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
entry=$(realpath "$base/../../apps/music.qml")
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
mode=auto
case ${1:-} in
    --floating | --tiling | --run | --swap) mode=$1; shift ;;
esac
[[ ${1:-} != -- ]] || shift
# The app starting its own windowless process (MusicHandoff.qml): the running one still holds the
# lock, so it is taken once that one leaves. The waiting shell shares this file with the app.
if [[ "$mode" == --swap ]]; then
    unset II_MUSIC_OPEN
    if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
        exec 9>"$XDG_RUNTIME_DIR/ii-music.lock"
        ( flock -w 30 9 & ) >/dev/null 2>&1
    fi
    export QS_APP_ID=ii-music
    exec qs -p "$entry"
fi

files=()
for item in "$@"; do
    [[ -n $item ]] || continue
    if [[ $item == file://* ]]; then
        item=${item#file://}
        item=${item#localhost}
        # Literal backslashes first: printf %b would read them as escapes too.
        item=${item//\\/\\\\}
        printf -v item '%b' "${item//%/\\x}"
    fi
    files+=("$(realpath -s -- "$item")")
done

if [[ "$mode" == auto && -r "$cfg" ]]; then
    mode=$(jq -r 'if .musicApp.enable == false then "off" elif .musicApp.openFloating == false then "--tiling" else "--floating" end' "$cfg" 2>/dev/null || echo auto)
fi
[[ "$mode" != off ]] || exit 0

# The paths travel in a file: any character is allowed in them, and there can be many.
write_request() {
    request=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/ii-music-open.XXXXXX")
    printf '%s\0' "${files[@]}" >"$request"
}
# Hands the files (or just the focus) to the running app, which may still be starting or
# changing process.
call_running() {
    if ((${#files[@]} == 0)); then
        qs -p "$entry" ipc call music open >/dev/null 2>&1 || true
        return
    fi
    write_request
    for _ in {1..60}; do
        [[ $(qs -p "$entry" ipc call music openFiles "$request" 2>/dev/null) != *ok* ]] || return 0
        sleep 0.15
    done
    rm -f -- "$request"
}

if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && "$mode" != --run ]]; then
    address=$(hyprctl -j clients | jq -r 'first(.[] | select(.class == "ii-music") | .address) // empty')
    if [[ $address =~ ^0x[0-9a-fA-F]+$ ]]; then
        ((${#files[@]} == 0)) || call_running
        hyprctl dispatch "hl.dsp.focus({window = 'address:$address'})" 2>/dev/null | grep -qi '^ok' ||
            hyprctl dispatch focuswindow "address:$address"
        exit
    fi
    rule='[float; center]'
    [[ "$mode" != --tiling ]] || rule='[tile]'
    launcher="$base/launch.sh"
    cmd="$rule ${launcher@Q} --run"
    if ((${#files[@]} > 0)); then
        cmd+=" --"
        for item in "${files[@]}"; do cmd+=" ${item@Q}"; done
    fi
    quoted=$(jq -Rsn --arg command "$cmd" '$command')
    if hyprctl dispatch "hl.dsp.exec_cmd($quoted)" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
    if hyprctl dispatch exec "$cmd" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
fi
# Cover concurrent launches before the first surface is mapped.
if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
    exec 9>"$XDG_RUNTIME_DIR/ii-music.lock"
    if ! flock -n 9; then
        call_running
        exit 0
    fi
fi
unset MUSIC_FAKE II_MUSIC_OPEN
if ((${#files[@]} > 0)); then
    write_request
    export II_MUSIC_OPEN=$request
fi
export QS_APP_ID=ii-music
exec qs -p "$entry"

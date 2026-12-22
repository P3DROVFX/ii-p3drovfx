#!/usr/bin/env bash
# Shared desktop, Settings and shell entry. Never start the main shell here.
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
entry=$(realpath "$base/../../apps/music.qml")
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
mode=${1:-auto}
# The app starting its own windowless process (MusicHandoff.qml): the running one still holds the
# lock, so it is taken once that one leaves. The waiting shell shares this file with the app.
if [[ "$mode" == --swap ]]; then
    if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
        exec 9>"$XDG_RUNTIME_DIR/ii-music.lock"
        ( flock -w 30 9 & ) >/dev/null 2>&1
    fi
    export QS_APP_ID=ii-music
    exec qs -p "$entry"
fi
if [[ "$mode" == auto && -r "$cfg" ]]; then
    mode=$(jq -r 'if .musicApp.enable == false then "off" elif .musicApp.openFloating == false then "--tiling" else "--floating" end' "$cfg" 2>/dev/null || echo auto)
fi
[[ "$mode" != off ]] || exit 0
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && "$mode" != --run ]]; then
    address=$(hyprctl -j clients | jq -r 'first(.[] | select(.class == "ii-music") | .address) // empty')
    if [[ $address =~ ^0x[0-9a-fA-F]+$ ]]; then
        hyprctl dispatch "hl.dsp.focus({window = 'address:$address'})" 2>/dev/null | grep -qi '^ok' ||
            hyprctl dispatch focuswindow "address:$address"
        exit
    fi
    rule='[float; center]'
    [[ "$mode" != --tiling ]] || rule='[tile]'
    launcher="$base/launch.sh"
    cmd="$rule ${launcher@Q} --run"
    quoted=$(jq -Rn --arg command "$cmd" '$command')
    if hyprctl dispatch "hl.dsp.exec_cmd($quoted)" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
    if hyprctl dispatch exec "$cmd" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
fi
# Cover concurrent launches before the first surface is mapped.
if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
    exec 9>"$XDG_RUNTIME_DIR/ii-music.lock"
    if ! flock -n 9; then
        qs -p "$entry" ipc call music open >/dev/null 2>&1 || true
        exit 0
    fi
fi
unset MUSIC_FAKE
export QS_APP_ID=ii-music
exec qs -p "$entry"

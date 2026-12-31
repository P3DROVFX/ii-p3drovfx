#!/usr/bin/env bash
# Opens ii tools, or brings back the window that is already open. The shell, Settings and the
# menu entry all come through here.
# Usage: launch.sh [--floating|--tiling|--toggle] [home|screen|camera|gallery|people|settings]
set -eu
base=$(cd "$(dirname "$(readlink -f "$0")")" && pwd -P)
entry="$HOME/.config/quickshell/ii/apps/iitools.qml"
[[ -f $entry ]] || entry="$base/../../apps/iitools.qml"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"

mode=auto
case ${1:-} in
    --floating | --tiling | --toggle) mode=$1; shift ;;
esac
page=${1:-}
[[ $page =~ ^[a-z]*$ ]] || page=

call() { qs -p "$entry" ipc call iitools "$@" >/dev/null 2>&1; }

if [[ $mode == --toggle ]]; then
    ! call quit || exit 0
    mode=auto
fi
if [[ -n $page ]]; then call page "$page"; else call open; fi && exit 0

if [[ $mode == auto ]]; then
    mode=$(jq -r 'if .iiToolsApp.openFloating == false then "--tiling" else "--floating" end' "$cfg" 2>/dev/null || echo --floating)
fi
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
    rule='[float; center]'
    [[ $mode != --tiling ]] || rule='[tile]'
    cmd="$rule env II_TOOLS_PAGE=$page qs -p ${entry@Q}"
    # The Lua dispatcher first, then the one of older versions.
    if hyprctl dispatch "hl.dsp.exec_cmd(\"${cmd//\\/\\\\}\")" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
    if hyprctl dispatch exec "$cmd" 2>/dev/null | grep -qi '^ok'; then exit 0; fi
fi
II_TOOLS_PAGE=$page exec setsid -f qs -p "$entry" >/dev/null 2>&1 </dev/null

#!/usr/bin/env bash
# Remembers where the app's window was, and puts the next one there (Hyprland only).
#   window-place.sh get PID            -> "floating x y w h"
#   window-place.sh set PID F X Y W H
set -eu
[[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] || exit 0
find_window() {
    hyprctl -j clients | jq -r --argjson pid "$1" \
        'first(.[] | select(.pid == $pid and .mapped) | "\(.address) \(.floating) \(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])") // empty'
}
if [[ $1 == get ]]; then
    read -r _ rest <<<"$(find_window "$2")" || true
    echo "${rest:-}"
    exit
fi
for value in "$4" "$5" "$6" "$7"; do [[ $value =~ ^-?[0-9]+$ ]] || exit 0; done
address=
for _ in {1..40}; do
    read -r address floating _ <<<"$(find_window "$2")" || true
    [[ -z $address ]] || break
    sleep 0.05
done
[[ $address =~ ^0x[0-9a-fA-F]+$ ]] || exit 0
window="window = 'address:$address'"
if [[ $3 == true ]]; then
    [[ $floating == true ]] || hyprctl dispatch "hl.dsp.window.float({ action = 'set', $window })"
    hyprctl dispatch "hl.dsp.window.resize({ x = $6, y = $7, exact = true, $window })"
    hyprctl dispatch "hl.dsp.window.move({ x = $4, y = $5, exact = true, $window })"
elif [[ $floating == true ]]; then
    hyprctl dispatch "hl.dsp.window.float({ action = 'disable', $window })"
fi

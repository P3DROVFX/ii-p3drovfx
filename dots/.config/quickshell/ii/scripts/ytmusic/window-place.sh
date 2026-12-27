#!/usr/bin/env bash
# Remembers where the app's window was, and puts the next one there (Hyprland only).
#   window-place.sh get PID            -> "floating x y w h"
#   window-place.sh set PID F X Y W H
#   window-place.sh center PID W H     -> floating, that size, middle of its monitor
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
if [[ $1 == center ]]; then
    w=$3 h=$4
    [[ $w =~ ^[0-9]+$ && $h =~ ^[0-9]+$ ]] || exit 0
    address=
    for _ in {1..40}; do
        read -r address floating _ <<<"$(find_window "$2")" || true
        [[ -z $address ]] || break
        sleep 0.05
    done
    [[ $address =~ ^0x[0-9a-fA-F]+$ ]] || exit 0
    window="window = 'address:$address'"
    [[ $floating == true ]] || hyprctl dispatch "hl.dsp.window.float({ action = 'set', $window })" >/dev/null 2>&1 || true
    # A window that was tiled first floats with the size of the whole monitor.
    hyprctl dispatch "hl.dsp.window.resize({ x = $w, y = $h, exact = true, $window })" >/dev/null 2>&1 || true
    if ! hyprctl dispatch "hl.dsp.window.center({ $window })" 2>/dev/null | grep -qi '^ok'; then
        read -r mx my mw mh <<<"$(hyprctl -j monitors | jq -r 'first(.[] | select(.focused) // .[0]) | "\(.x) \(.y) \(.width / .scale | floor) \(.height / .scale | floor)"')" || true
        if [[ ${mx:-} =~ ^-?[0-9]+$ ]]; then
            tx=$((mx + (mw - w) / 2))
            ty=$((my + (mh - h) / 2))
            hyprctl dispatch "hl.dsp.window.move({ x = $tx, y = $ty, exact = true, $window })" >/dev/null 2>&1 || true
        fi
    fi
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

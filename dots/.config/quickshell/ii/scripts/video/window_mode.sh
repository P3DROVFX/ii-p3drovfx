#!/usr/bin/env bash
# Switch an ii Video window between Picture-in-Picture and its saved Hyprland state.
#   window_mode.sh pip PID [W H [REMEMBERED]]
#   window_mode.sh pipfit PID RATIO [SCALE]
#   window_mode.sh normal JSON
# Fullscreen goes through Hyprland too: when a client leaves fullscreen by itself, Hyprland 0.57
# keeps the window in its maximized mode, over the other tiles.
#   window_mode.sh fullscreen PID           prints the mode to go back to (0 or 1)
#   window_mode.sh unfullscreen PID MODE
set -eu

if [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
    echo '{}'
    exit 0
fi

HYPRCTL=${II_VIDEO_HYPRCTL:-hyprctl}

dispatch() {
    local lua=$1
    shift
    if "$HYPRCTL" dispatch "$lua" 2>/dev/null | grep -qi '^ok'; then
        return 0
    fi
    "$HYPRCTL" dispatch "$@" >/dev/null 2>&1 || true
}

cmd=${1:-}

if [[ $cmd == fullscreen || $cmd == unfullscreen ]]; then
    pid=${2:-}
    [[ $pid =~ ^[0-9]+$ ]] || exit 1
    client=$("$HYPRCTL" -j clients 2>/dev/null | jq -r --argjson pid "$pid" \
        'first(.[] | select(.pid == $pid and .mapped)) | "\(.address) \(.fullscreen // 0)"' || true)
    address=${client%% *}
    before=${client##* }
    [[ $address =~ ^0x[0-9a-fA-F]+$ ]] || exit 1
    mode=2
    if [[ $cmd == unfullscreen ]]; then
        mode=0
        [[ ${3:-0} == 1 ]] && mode=1
    fi
    dispatch "hl.dsp.window.fullscreen_state({ internal = $mode, client = $mode, action = 'set', window = 'address:$address' })" \
        fullscreenstate "$mode $mode"
    [[ $before == 1 ]] && echo 1 || echo 0
    exit 0
fi

if [[ $cmd == pip ]]; then
    pid=${2:-}
    req_w=${3:-0}
    req_h=${4:-0}
    remembered=${5:-0}
    [[ $pid =~ ^[0-9]+$ ]] || { echo '{}'; exit 0; }
    [[ $req_w =~ ^[0-9]+$ ]] || req_w=0
    [[ $req_h =~ ^[0-9]+$ ]] || req_h=0
    [[ $remembered == 1 || $remembered == true || $remembered == remembered ]] && remembered=1 || remembered=0

    client=$("$HYPRCTL" -j clients 2>/dev/null | jq -c --argjson pid "$pid" \
        'first(.[] | select(.pid == $pid and .mapped)) // empty' || true)
    [[ -n $client ]] || { echo '{}'; exit 0; }

    address=$(jq -r '.address // empty' <<<"$client")
    [[ $address =~ ^0x[0-9a-fA-F]+$ ]] || { echo '{}'; exit 0; }

    floating=$(jq -r '.floating // false' <<<"$client")
    fullscreen=$(jq -r '.fullscreen // 0' <<<"$client")
    pinned=$(jq -r '.pinned // false' <<<"$client")
    mon_id=$(jq -r '.monitor // -1' <<<"$client")
    cur_w=$(jq -r '.size[0] // 480' <<<"$client")
    cur_h=$(jq -r '.size[1] // 270' <<<"$client")

    state=$(jq -c '{address, floating: (.floating // false), fullscreen: (.fullscreen // 0), at, size, pinned: (.pinned // false)}' <<<"$client")
    printf '%s\n' "$state"

    win="window = 'address:$address'"

    if [[ $fullscreen != 0 ]]; then
        dispatch "hl.dsp.window.fullscreen_state({ internal = 0, client = 0, action = 'set', $win })" \
            fullscreen 0
    fi
    if [[ $floating != true ]]; then
        dispatch "hl.dsp.window.float({ action = 'set', $win })" \
            setfloating "address:$address"
    fi
    if [[ $pinned != true ]]; then
        dispatch "hl.dsp.window.pin({ $win })" \
            pin "address:$address"
    fi

    monitors=$("$HYPRCTL" -j monitors 2>/dev/null || echo '[]')
    read -r tw th tx ty < <(jq -r \
        --argjson mon_id "$mon_id" \
        --argjson rw "$req_w" \
        --argjson rh "$req_h" \
        --argjson cw "$cur_w" \
        --argjson ch "$cur_h" \
        --argjson remembered "$remembered" \
        '
        (first(.[] | select(.id == $mon_id)) // first(.[] | select(.focused == true)) // .[0]) as $m |
        if $m == null then
            empty
        else
            (($m.scale // 1) | if . <= 0 then 1 else . end) as $scale |
            (($m.transform // 0) % 2 == 1) as $swap |
            ((if $swap then $m.height else $m.width end) / $scale) as $lw |
            ((if $swap then $m.width else $m.height end) / $scale) as $lh |
            ($m.reserved // [0,0,0,0]) as $res |
            (($m.x // 0) + $res[0]) as $ux |
            (($m.y // 0) + $res[1]) as $uy |
            ([1, ($lw - $res[0] - $res[2])] | max) as $uw |
            ([1, ($lh - $res[1] - $res[3])] | max) as $uh |
            (if $rw > 0 and $rh > 0 then $rw else (if $cw > 0 then $cw else 480 end) end) as $bw |
            (if $rw > 0 and $rh > 0 then $rh else (if $ch > 0 then $ch else 270 end) end) as $bh |
            (if $remembered == 1 then 0.80 else 0.35 end) as $cap |
            ($uw * $cap) as $maxw |
            ($uh * $cap) as $maxh |
            (if $bw > $maxw then ($maxw / $bw) else 1 end) as $s1 |
            (if ($bh * $s1) > $maxh then ($maxh / ($bh * $s1)) else 1 end) as $s2 |
            ($s1 * $s2) as $f |
            ([1, (($bw * $f) | round)] | max) as $tw |
            ([1, (($bh * $f) | round)] | max) as $th |
            (($ux + $uw - $tw - 24) | round) as $tx |
            (($uy + $uh - $th - 24) | round) as $ty |
            "\($tw) \($th) \($tx) \($ty)"
        end
        ' <<<"$monitors" || true)

    if [[ -n ${tw:-} && -n ${th:-} && -n ${tx:-} && -n ${ty:-} ]]; then
        dispatch "hl.dsp.window.resize({ x = $tw, y = $th, exact = true, $win })" \
            resizewindowpixel "exact $tw $th,address:$address"
        dispatch "hl.dsp.window.move({ x = $tx, y = $ty, exact = true, $win })" \
            movewindowpixel "exact $tx $ty,address:$address"
    fi
    exit 0
fi

if [[ $cmd == normal ]]; then
    saved=${2:-}
    [[ -n $saved ]] || exit 0
    jq -e 'type == "object"' <<<"$saved" >/dev/null 2>&1 || exit 0

    address=$(jq -r '.address // empty' <<<"$saved")
    [[ $address =~ ^0x[0-9a-fA-F]+$ ]] || exit 0

    saved_floating=$(jq -r '.floating // false' <<<"$saved")
    saved_fullscreen=$(jq -r '.fullscreen // 0' <<<"$saved")
    saved_pinned=$(jq -r '.pinned // false' <<<"$saved")
    saved_x=$(jq -r '.at[0] // empty' <<<"$saved")
    saved_y=$(jq -r '.at[1] // empty' <<<"$saved")
    saved_w=$(jq -r '.size[0] // empty' <<<"$saved")
    saved_h=$(jq -r '.size[1] // empty' <<<"$saved")

    client=$("$HYPRCTL" -j clients 2>/dev/null | jq -c --arg addr "$address" \
        'first(.[] | select(.address == $addr)) // empty' || true)
    cur_floating=$(jq -r '.floating // false' <<<"${client:-"{}"}")
    cur_fullscreen=$(jq -r '.fullscreen // 0' <<<"${client:-"{}"}")
    cur_pinned=$(jq -r '.pinned // false' <<<"${client:-"{}"}")

    win="window = 'address:$address'"

    if [[ $cur_pinned == true && $saved_pinned != true ]]; then
        dispatch "hl.dsp.window.pin({ $win })" \
            pin "address:$address"
    fi

    if [[ $saved_floating == true ]]; then
        if [[ $cur_floating != true ]]; then
            dispatch "hl.dsp.window.float({ action = 'set', $win })" \
                setfloating "address:$address"
        fi
        if [[ $saved_w =~ ^-?[0-9]+$ && $saved_h =~ ^-?[0-9]+$ ]]; then
            dispatch "hl.dsp.window.resize({ x = $saved_w, y = $saved_h, exact = true, $win })" \
                resizewindowpixel "exact $saved_w $saved_h,address:$address"
        fi
        if [[ $saved_x =~ ^-?[0-9]+$ && $saved_y =~ ^-?[0-9]+$ ]]; then
            dispatch "hl.dsp.window.move({ x = $saved_x, y = $saved_y, exact = true, $win })" \
                movewindowpixel "exact $saved_x $saved_y,address:$address"
        fi
    elif [[ $cur_floating == true ]]; then
        dispatch "hl.dsp.window.float({ action = 'disable', $win })" \
            settiled "address:$address"
    fi

    if [[ $saved_pinned == true && $cur_pinned != true ]]; then
        dispatch "hl.dsp.window.pin({ $win })" \
            pin "address:$address"
    fi

    if [[ $saved_fullscreen != 0 && $cur_fullscreen != "$saved_fullscreen" ]]; then
        if [[ $saved_fullscreen == 1 ]]; then
            dispatch "hl.dsp.window.fullscreen({ mode = 'maximized', action = 'toggle', $win })" \
                fullscreen 1
        elif [[ $saved_fullscreen == 2 ]]; then
            dispatch "hl.dsp.window.fullscreen({ mode = 'fullscreen', action = 'toggle', $win })" \
                fullscreen 0
        else
            dispatch "hl.dsp.window.fullscreen_state({ internal = 0, client = $saved_fullscreen, action = 'set', $win })" \
                fullscreenstate "0 $saved_fullscreen"
        fi
    fi
    exit 0
fi

if [[ $cmd == pipfit ]]; then
    pid=${2:-}
    ratio=${3:-}
    scale_arg=${4:-1}
    [[ $pid =~ ^[0-9]+$ ]] || { echo '{}'; exit 0; }
    [[ $ratio =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo '{}'; exit 0; }
    [[ $scale_arg =~ ^[0-9]+(\.[0-9]+)?$ ]] || scale_arg=1

    client=$("$HYPRCTL" -j clients 2>/dev/null | jq -c --argjson pid "$pid" \
        'first(.[] | select(.pid == $pid and .mapped)) // empty' || true)
    [[ -n $client ]] || { echo '{}'; exit 0; }

    address=$(jq -r '.address // empty' <<<"$client")
    [[ $address =~ ^0x[0-9a-fA-F]+$ ]] || { echo '{}'; exit 0; }

    mon_id=$(jq -r '.monitor // -1' <<<"$client")
    cur_x=$(jq -r '.at[0] // 0' <<<"$client")
    cur_y=$(jq -r '.at[1] // 0' <<<"$client")
    cur_w=$(jq -r '.size[0] // 440' <<<"$client")
    cur_h=$(jq -r '.size[1] // 248' <<<"$client")

    monitors=$("$HYPRCTL" -j monitors 2>/dev/null || echo '[]')
    read -r tw th tx ty < <(jq -r \
        --argjson mon_id "$mon_id" \
        --argjson cx "$cur_x" \
        --argjson cy "$cur_y" \
        --argjson cw "$cur_w" \
        --argjson ch "$cur_h" \
        --argjson ratio "$ratio" \
        --argjson sc "$scale_arg" \
        '
        (first(.[] | select(.id == $mon_id)) // first(.[] | select(.focused == true)) // .[0]) as $m |
        if $m == null then
            empty
        else
            (($m.scale // 1) | if . <= 0 then 1 else . end) as $scale |
            (($m.transform // 0) % 2 == 1) as $swap |
            ((if $swap then $m.height else $m.width end) / $scale) as $lw |
            ((if $swap then $m.width else $m.height end) / $scale) as $lh |
            ($m.reserved // [0,0,0,0]) as $res |
            (($m.x // 0) + $res[0]) as $ux |
            (($m.y // 0) + $res[1]) as $uy |
            ([1, ($lw - $res[0] - $res[2])] | max) as $uw |
            ([1, ($lh - $res[1] - $res[3])] | max) as $uh |
            (if $ratio < 0.2 then 0.2 elif $ratio > 5 then 5 else $ratio end) as $r |
            (if $sc <= 0 then 1 else $sc end) as $sf |
            ([$uw, 240] | min) as $minw |
            ([$uh, 100] | min) as $minh |
            ($uw * 0.80) as $maxw |
            ($uh * 0.80) as $maxh |
            ((if $cw > 0 then $cw else 440 end) * $sf) as $bw |
            { w: $bw, h: ($bw / $r) } |
            if .w < $minw then { w: $minw, h: ($minw / $r) } else . end |
            if .h < $minh then { w: ($minh * $r), h: $minh } else . end |
            if .w > $maxw then { w: $maxw, h: ($maxw / $r) } else . end |
            if .h > $maxh then { w: ($maxh * $r), h: $maxh } else . end |
            ([1, (.w | round)] | max) as $tw |
            ([1, (.h | round)] | max) as $th |
            (($cx - $ux) + ($cw / 2) > ($uw / 2)) as $anchor_right |
            (($cy - $uy) + ($ch / 2) > ($uh / 2)) as $anchor_bottom |
            (if $anchor_right then ($cx + $cw - $tw) else $cx end) as $rx |
            (if $anchor_bottom then ($cy + $ch - $th) else $cy end) as $ry |
            ([ $ux, ([ $ux + $uw - $tw, $rx ] | min) ] | max | round) as $tx |
            ([ $uy, ([ $uy + $uh - $th, $ry ] | min) ] | max | round) as $ty |
            "\($tw) \($th) \($tx) \($ty)"
        end
        ' <<<"$monitors" || true)

    if [[ -n ${tw:-} && -n ${th:-} && -n ${tx:-} && -n ${ty:-} ]]; then
        win="window = 'address:$address'"
        dispatch "hl.dsp.window.resize({ x = $tw, y = $th, exact = true, $win })" \
            resizewindowpixel "exact $tw $th,address:$address"
        dispatch "hl.dsp.window.move({ x = $tx, y = $ty, exact = true, $win })" \
            movewindowpixel "exact $tx $ty,address:$address"
        printf '{"w":%d,"h":%d,"x":%d,"y":%d}\n' "$tw" "$th" "$tx" "$ty"
    else
        echo '{}'
    fi
    exit 0
fi

echo "Usage: $0 {pip PID [W H [REMEMBERED]]|pipfit PID RATIO [SCALE]|normal JSON|fullscreen PID|unfullscreen PID MODE}" >&2
exit 1

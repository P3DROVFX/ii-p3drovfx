#!/usr/bin/env bash
# Shared desktop, Settings, "Open with" and shell entry for ii Video.
# Usage: launch.sh [--floating|--tiling|--run] [--enqueue] [--] [FILE|URI]...
set -eu

base=$(cd "$(dirname "$0")" && pwd -P)
entry=$(realpath "$base/../../apps/video.qml")
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
video_settings="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/apps/video.json"
dry_run=${II_VIDEO_DRY_RUN:-0}

qml_local="$HOME/.local/lib/qt6/qml"
case ":${QML_IMPORT_PATH:-}:" in
    *":$qml_local:"*) ;;
    "::") export QML_IMPORT_PATH="$qml_local" ;;
    *) export QML_IMPORT_PATH="$qml_local:$QML_IMPORT_PATH" ;;
esac

mode=auto
enqueue=0
raw_targets=()

while (($# > 0)); do
    case "$1" in
        --floating|--tiling|--run)
            mode=$1
            shift
            ;;
        --enqueue)
            enqueue=1
            shift
            ;;
        --dry-run)
            dry_run=1
            shift
            ;;
        --)
            shift
            raw_targets+=("$@")
            break
            ;;
        *)
            raw_targets+=("$1")
            shift
            ;;
    esac
done

urldecode() {
    local in=$1 rest hex decoded
    REPLY=""
    while [[ $in == *%* ]]; do
        REPLY+="${in%%\%*}"
        rest="${in#*\%}"
        if [[ $rest =~ ^([0-9a-fA-F]{2})(.*)$ ]]; then
            hex="${BASH_REMATCH[1]}"
            in="${BASH_REMATCH[2]}"
            printf -v decoded '\x'"$hex"
            REPLY+="$decoded"
        else
            REPLY+='%'
            in="$rest"
        fi
    done
    REPLY+="$in"
}

targets=()
for item in "${raw_targets[@]}"; do
    [[ -n $item ]] || continue
    if [[ $item == file://* ]]; then
        path=${item#file://}
        if [[ $path == localhost/* ]]; then
            path=${path#localhost}
        fi
        urldecode "$path"
        path=$REPLY
        if [[ $path != /* ]]; then
            path="$PWD/$path"
        fi
        targets+=("$path")
    elif [[ $item =~ ^[a-zA-Z][a-zA-Z0-9+.-]*:// ]]; then
        targets+=("$item")
    elif [[ $item == /* ]]; then
        targets+=("$item")
    elif [[ $item == ~/* ]]; then
        targets+=("$HOME/${item#\~/}")
    else
        targets+=("$PWD/$item")
    fi
done

if [[ $mode == auto && -r $cfg ]]; then
    mode=$(jq -r 'if .videoApp.enable == false then "off" elif .videoApp.openFloating == false then "--tiling" else "--floating" end' "$cfg" 2>/dev/null || echo auto)
fi

if [[ $mode == off ]]; then
    if [[ $dry_run == 1 ]]; then
        printf 'action=off\n'
    fi
    exit 0
fi

ipc_method=openFiles
((enqueue == 1)) && ipc_method=enqueueFiles

write_open_file() {
    local dir tmp
    dir=${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}
    mkdir -p "$dir"
    tmp=$(mktemp "$dir/ii-video-open.XXXXXX")
    printf '%s\0' "${targets[@]}" >"$tmp"
    REPLY=$tmp
}

compositor_gpu() {
    if [[ -n ${II_VIDEO_COMPOSITOR_GPU+set} ]]; then
        printf '%s' "$II_VIDEO_COMPOSITOR_GPU"
    else
        python3 "$base/compositor_gpu.py" 2>/dev/null || true
    fi
}

choose_gpu() {
    gpu_setting="auto"
    if [[ -r $video_settings ]]; then
        local val
        val=$(jq -r 'if (.gpu // "auto") == "system" then "system" else "auto" end' "$video_settings" 2>/dev/null || echo auto)
        gpu_setting=$val
    fi

    gpu_choice="system"
    chosen_egl=""
    chosen_dri_prime=""

    if [[ $gpu_setting != "auto" ]]; then
        return 0
    fi

    local vendor_dirs_raw="${II_VIDEO_EGL_VENDOR_DIRS:-/etc/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d}"
    local -a vendor_dirs=()
    local IFS=':'
    read -ra vendor_dirs <<<"$vendor_dirs_raw"

    local nvidia_json="" mesa_json="" d f lib
    for d in "${vendor_dirs[@]}"; do
        [[ -d $d ]] || continue
        for f in "$d"/*.json; do
            [[ -r $f ]] || continue
            lib=$(jq -r '.ICD.library_path // empty' "$f" 2>/dev/null || true)
            if [[ -z $nvidia_json && $lib == *nvidia* ]]; then
                nvidia_json=$f
            elif [[ -z $mesa_json && $lib == *mesa* ]]; then
                mesa_json=$f
            fi
        done
    done

    if [[ -z $nvidia_json || -z $mesa_json ]]; then
        return 0
    fi

    local sysfs_root="${II_VIDEO_SYSFS_ROOT:-/sys}"
    local drm_dir="$sysfs_root/class/drm"
    [[ -d $drm_dir ]] || return 0

    local node vendor slot pci_id
    for node in "$drm_dir"/renderD*; do
        [[ -r $node/device/vendor ]] || continue
        vendor=$(tr -d '[:space:]' <"$node/device/vendor" | tr '[:upper:]' '[:lower:]')
        if [[ $vendor != "0x8086" && $vendor != "0x1002" ]]; then
            continue
        fi
        slot=""
        if [[ -r $node/device/uevent ]]; then
            slot=$(awk -F= '/^PCI_SLOT_NAME=/{print $2; exit}' "$node/device/uevent" 2>/dev/null || true)
        fi
        if [[ -z $slot ]]; then
            slot=$(basename "$(readlink -f "$node/device" 2>/dev/null || true)")
        fi
        if [[ $slot =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F]$ ]]; then
            # Only when the compositor draws there too: otherwise the window can stay black.
            [[ "$(compositor_gpu)" == "$slot" ]] || continue
            pci_id="pci-${slot//[:.]/_}"
            gpu_choice="igpu"
            chosen_egl=$mesa_json
            chosen_dri_prime=$pci_id
            break
        fi
    done

    if [[ $gpu_choice == "igpu" ]]; then
        if [[ -n ${__EGL_VENDOR_LIBRARY_FILENAMES:-} ]]; then
            chosen_egl=$__EGL_VENDOR_LIBRARY_FILENAMES
        fi
        if [[ -n ${DRI_PRIME:-} ]]; then
            chosen_dri_prime=$DRI_PRIME
        fi
    fi
}

choose_gpu

if [[ $dry_run == 1 ]]; then
    printf 'app_id=ii-video\n'
    printf 'entry=%s\n' "$entry"
    printf 'mode=%s\n' "$mode"
    printf 'enqueue=%s\n' "$enqueue"
    printf 'gpu_setting=%s\n' "$gpu_setting"
    printf 'gpu_choice=%s\n' "$gpu_choice"
    printf 'egl_vendor=%s\n' "$chosen_egl"
    printf 'dri_prime=%s\n' "$chosen_dri_prime"
    printf 'qml_import_path=%s\n' "$QML_IMPORT_PATH"
    printf 'target_count=%d\n' "${#targets[@]}"
    if ((${#targets[@]} > 0)); then
        write_open_file
        printf 'open_file=%s\n' "$REPLY"
        printf 'ipc_method=%s\n' "$ipc_method"
    fi
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && $mode != --run ]]; then
        rule='[float; center]'
        [[ $mode != --tiling ]] || rule='[tile]'
        launcher="$base/launch.sh"
        cmd="$rule ${launcher@Q} --run"
        if ((enqueue == 1)); then
            cmd+=" --enqueue"
        fi
        if ((${#targets[@]} > 0)); then
            cmd+=" --"
            for t in "${targets[@]}"; do
                cmd+=" ${t@Q}"
            done
        fi
        quoted=$(jq -Rn --arg command "$cmd" '$command')
        printf 'action=hypr_exec\n'
        printf 'hypr_rule=%s\n' "$rule"
        printf 'hypr_lua=%s\n' "hl.dsp.exec_cmd($quoted)"
    else
        printf 'action=exec\n'
    fi
    exit 0
fi

# Qt drops an import path that does not exist when the process starts, and the player may
# be downloaded into this one while the app is already running.
mkdir -p "$qml_local" 2>/dev/null || true

send_ipc_if_targets() {
    local open_file="" attempt
    if ((${#targets[@]} > 0)); then
        write_open_file
        open_file=$REPLY
        for ((attempt = 0; attempt < 30; attempt++)); do
            if qs -p "$entry" ipc call video "$ipc_method" "$open_file" >/dev/null 2>&1; then
                return 0
            fi
            ((attempt < 29)) && sleep 0.1
        done
        rm -f "$open_file"
        return 1
    else
        for ((attempt = 0; attempt < 30; attempt++)); do
            if qs -p "$entry" ipc call video open >/dev/null 2>&1; then
                return 0
            fi
            ((attempt < 29)) && sleep 0.1
        done
        return 1
    fi
}

if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && $mode != --run ]]; then
    address=$(hyprctl -j clients 2>/dev/null | jq -r 'first(.[] | select(.class == "ii-video") | .address) // empty' || true)
    if [[ $address =~ ^0x[0-9a-fA-F]+$ ]]; then
        send_ipc_if_targets || true
        hyprctl dispatch "hl.dsp.focus({window = 'address:$address'})" 2>/dev/null | grep -qi '^ok' ||
            hyprctl dispatch focuswindow "address:$address" >/dev/null 2>&1 || true
        exit 0
    fi
    rule='[float; center]'
    [[ $mode != --tiling ]] || rule='[tile]'
    launcher="$base/launch.sh"
    cmd="$rule ${launcher@Q} --run"
    if ((enqueue == 1)); then
        cmd+=" --enqueue"
    fi
    if ((${#targets[@]} > 0)); then
        cmd+=" --"
        for t in "${targets[@]}"; do
            cmd+=" ${t@Q}"
        done
    fi
    quoted=$(jq -Rn --arg command "$cmd" '$command')
    if hyprctl dispatch "hl.dsp.exec_cmd($quoted)" 2>/dev/null | grep -qi '^ok'; then
        exit 0
    fi
    if hyprctl dispatch exec "$cmd" 2>/dev/null | grep -qi '^ok'; then
        exit 0
    fi
fi

# Cover concurrent launches before the first surface is mapped.
if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
    exec 9>"$XDG_RUNTIME_DIR/ii-video.lock"
    if ! flock -n 9; then
        send_ipc_if_targets || true
        exit 0
    fi
fi

if ((${#targets[@]} > 0)); then
    write_open_file
    export II_VIDEO_OPEN=$REPLY
fi

export QS_APP_ID=ii-video
if [[ $gpu_choice == "igpu" ]]; then
    export __EGL_VENDOR_LIBRARY_FILENAMES="$chosen_egl"
    export DRI_PRIME="$chosen_dri_prime"
fi
exec qs -p "$entry"

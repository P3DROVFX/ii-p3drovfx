#!/usr/bin/env bash

# Clear AppImage library overrides to avoid breaking system commands like flatpak/obs
unset LD_LIBRARY_PATH
unset LD_PRELOAD

# Resolved up front: the recording branches cd into the save directory later.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONFIG_FILE="$HOME/.config/illogical-impulse/config.json"
JSON_PATH=".screenRecord.savePath"
SERVICE_PATH=".screenRecord.service"

STATE_FILE="$HOME/.local/state/quickshell/states.json"
STATE_JSON_PATH=".screenRecord.active"

# The recorder: ii-wf-recorder where it is installed (scripts/wf-recorder-ii), else the
# stock one. Its patch 0005 captures a whole output as an output: captured as a region of
# itself, Hyprland 0.57 adds a capture session per frame on a scaled output and slows down
# more every minute (6 → 26 % CPU in 45 s of recording at scale 1.5). Area (--geometry)
# recordings are regions either way and still hit that.
REC_BIN=wf-recorder
if command -v ii-wf-recorder > /dev/null 2>&1; then
    REC_BIN=ii-wf-recorder
elif [[ -x "${XDG_DATA_HOME:-$HOME/.local/share}/ii-wf-recorder/bin/ii-wf-recorder" ]]; then
    REC_BIN="${XDG_DATA_HOME:-$HOME/.local/share}/ii-wf-recorder/bin/ii-wf-recorder"
fi
# The recording's recorder, by pid: the phone screen's encoder is an ii-wf-recorder too
# (and a plain `pkill wf-recorder` matched it), so pausing or stopping a recording must
# only signal this one.
REC_PID_FILE="${XDG_RUNTIME_DIR:-/tmp}/ii-screen-record.pid"
REC_SERVICE_FILE="${XDG_RUNTIME_DIR:-/tmp}/ii-screen-record.service"

gsr_command() {
    GSR_CMD=()
    if command -v gpu-screen-recorder > /dev/null 2>&1; then
        GSR_CMD=("gpu-screen-recorder")
        return 0
    elif [[ -d "/var/lib/flatpak/app/com.dec05eba.gpu_screen_recorder" || -d "$HOME/.local/share/flatpak/app/com.dec05eba.gpu_screen_recorder" ]] \
        || flatpak list 2>/dev/null | grep -q "com.dec05eba.gpu_screen_recorder"; then
        GSR_CMD=("flatpak" "run" "--command=gpu-screen-recorder" "com.dec05eba.gpu_screen_recorder")
        return 0
    fi
    return 1
}

rec_pid_is_gsr() {
    local pid="$1" comm cmdline svc
    [[ -n "$pid" ]] || return 1
    svc="$(cat "$REC_SERVICE_FILE" 2>/dev/null)"
    if [[ "$svc" == "gpu-screen-recorder" ]]; then
        return 0
    fi
    comm="$(cat "/proc/$pid/comm" 2>/dev/null)"
    if [[ "$comm" == gpu-screen-reco* ]]; then
        return 0
    fi
    cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
    [[ "$cmdline" == *gpu-screen-recorder* ]]
}

rec_pid() {
    local pid comm cmdline
    pid="$(cat "$REC_PID_FILE" 2>/dev/null)"
    comm="$(cat "/proc/$pid/comm" 2>/dev/null)"
    cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
    if [[ -n "$pid" && ( "$comm" == "wf-recorder" || "$comm" == "ii-wf-recorder" || "$comm" == gpu-screen-reco* || "$cmdline" == *gpu-screen-recorder* ) ]]; then
        echo "$pid"
        return 0
    fi
    # A recording started before the pid file existed: the stock binary, matched exactly.
    pgrep -x wf-recorder | head -n 1 | grep . && return 0
    pgrep -x gpu-screen-reco | head -n 1 | grep .
}
# Runs the recorder in the background with its pid on file, and waits for it.
REC_CHILD_PID=""
run_recorder() {
    "$REC_BIN" "$@" &
    REC_CHILD_PID=$!
    echo "$REC_CHILD_PID" > "$REC_PID_FILE"
    echo "wf-recorder" > "$REC_SERVICE_FILE"
    wait "$REC_CHILD_PID"
    local status=$?
    REC_CHILD_PID=""
    rm -f "$REC_PID_FILE" "$REC_SERVICE_FILE"
    return $status
}

run_gsr_recorder() {
    "${GSR_CMD[@]}" "$@" &
    REC_CHILD_PID=$!
    echo "$REC_CHILD_PID" > "$REC_PID_FILE"
    echo "gpu-screen-recorder" > "$REC_SERVICE_FILE"
    wait "$REC_CHILD_PID"
    local status=$?
    REC_CHILD_PID=""
    rm -f "$REC_PID_FILE" "$REC_SERVICE_FILE"
    return $status
}

bool_to_yesno() {
    if [[ "$1" == "true" || "$1" == "1" || "$1" == "yes" ]]; then
        echo "yes"
    else
        echo "no"
    fi
}

# Temporary PulseAudio/PipeWire mix sink when recording desktop audio + microphone.
MIX_SINK_NAME="ii_rec_mix"
REC_MIX_IDS_FILE="${XDG_RUNTIME_DIR:-/tmp}/ii-record-mix.ids"
MIX_OWNER=0

unload_mix_modules() {
    [[ -f "$REC_MIX_IDS_FILE" ]] || return 0
    local claim_file="${REC_MIX_IDS_FILE}.cleaning.$$"
    mv -f "$REC_MIX_IDS_FILE" "$claim_file" 2>/dev/null || return 0
    local ids=()
    local id
    while IFS= read -r id; do
        [[ "$id" =~ ^[0-9]+$ ]] && ids+=("$id")
    done < "$claim_file"
    rm -f "$claim_file"
    local idx
    for ((idx=${#ids[@]}-1; idx>=0; idx--)); do
        pactl unload-module "${ids[idx]}" 2>/dev/null || true
    done
}

setup_audio_mix() {
    local desktop_monitor="$1"
    local mic_source="$2"
    local sink_id lb_desktop_id lb_mic_id
    local loaded=()

    unload_mix_modules

    sink_id=$(pactl load-module module-null-sink \
        "sink_name=$MIX_SINK_NAME" \
        "sink_properties=device.description=ii-recording-mix" 2>/dev/null)
    if [[ ! "$sink_id" =~ ^[0-9]+$ ]]; then
        return 1
    fi
    loaded+=("$sink_id")

    lb_desktop_id=$(pactl load-module module-loopback \
        "source=$desktop_monitor" \
        "sink=$MIX_SINK_NAME" \
        "latency_msec=20" 2>/dev/null)
    if [[ ! "$lb_desktop_id" =~ ^[0-9]+$ ]]; then
        pactl unload-module "$sink_id" 2>/dev/null || true
        return 1
    fi
    loaded+=("$lb_desktop_id")

    lb_mic_id=$(pactl load-module module-loopback \
        "source=$mic_source" \
        "sink=$MIX_SINK_NAME" \
        "latency_msec=20" 2>/dev/null)
    if [[ ! "$lb_mic_id" =~ ^[0-9]+$ ]]; then
        pactl unload-module "$lb_desktop_id" 2>/dev/null || true
        pactl unload-module "$sink_id" 2>/dev/null || true
        return 1
    fi
    loaded+=("$lb_mic_id")

    printf '%s\n' "${loaded[@]}" > "$REC_MIX_IDS_FILE"
    MIX_OWNER=1
    return 0
}

CUSTOM_PATH=$(jq -r "$JSON_PATH" "$CONFIG_FILE" 2>/dev/null)
REC_SERVICE=$(jq -r "$SERVICE_PATH" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_SERVICE" || "$REC_SERVICE" == "null" ]]; then
    REC_SERVICE="obs"
fi

REC_USE_GPU=$(jq -r ".screenRecord.useGpu" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_USE_GPU" || "$REC_USE_GPU" == "null" ]]; then
    REC_USE_GPU="true"
fi

REC_CODEC=$(jq -r ".screenRecord.codec" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_CODEC" || "$REC_CODEC" == "null" ]]; then
    REC_CODEC="auto"
fi

REC_RESOLUTION=$(jq -r ".screenRecord.resolution" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_RESOLUTION" || "$REC_RESOLUTION" == "null" ]]; then
    REC_RESOLUTION="native"
fi

REC_QUALITY=$(jq -r ".screenRecord.quality" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_QUALITY" || "$REC_QUALITY" == "null" ]]; then
    REC_QUALITY="balanced"
fi

REC_FRAMERATE=$(jq -r ".screenRecord.framerate" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_FRAMERATE" || "$REC_FRAMERATE" == "null" ]]; then
    REC_FRAMERATE="60"
fi

REC_FRAME_SYNC=$(jq -r ".screenRecord.frameSync" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_FRAME_SYNC" || "$REC_FRAME_SYNC" == "null" ]]; then
    REC_FRAME_SYNC="cfr"
fi

REC_RECORD_AUDIO=$(jq -r ".screenRecord.recordAudio" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_RECORD_AUDIO" || "$REC_RECORD_AUDIO" == "null" ]]; then
    REC_RECORD_AUDIO="false"
fi

REC_SHOW_NOTIFICATIONS=$(jq -r ".screenRecord.showNotifications" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_SHOW_NOTIFICATIONS" || "$REC_SHOW_NOTIFICATIONS" == "null" ]]; then
    REC_SHOW_NOTIFICATIONS="true"
fi

REC_USE_TOOLBAR=$(jq -r ".screenRecord.useToolbar" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_USE_TOOLBAR" || "$REC_USE_TOOLBAR" == "null" ]]; then
    REC_USE_TOOLBAR="true"
fi

REC_FORMAT=$(jq -r ".screenRecord.format" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_FORMAT" || "$REC_FORMAT" == "null" ]]; then
    REC_FORMAT="mp4"
fi


REC_RECORD_MIC=$(jq -r ".screenRecord.recordMic" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$REC_RECORD_MIC" || "$REC_RECORD_MIC" == "null" ]]; then
    REC_RECORD_MIC="false"
fi

REC_MIC_DEVICE=$(jq -r ".screenRecord.micDevice" "$CONFIG_FILE" 2>/dev/null)
if [[ "$REC_MIC_DEVICE" == "null" ]]; then
    REC_MIC_DEVICE=""
fi

# GPU Screen Recorder specific parameters
GSR_CODEC=$(jq -r ".screenRecord.gsr.codec" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_CODEC" || "$GSR_CODEC" == "null" ]]; then
    GSR_CODEC="auto"
fi

GSR_QUALITY=$(jq -r ".screenRecord.gsr.quality" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_QUALITY" || "$GSR_QUALITY" == "null" ]]; then
    GSR_QUALITY="very_high"
fi

GSR_BITRATE_MODE=$(jq -r ".screenRecord.gsr.bitrateMode" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_BITRATE_MODE" || "$GSR_BITRATE_MODE" == "null" ]]; then
    GSR_BITRATE_MODE="auto"
fi

GSR_CBR_BITRATE_KBPS=$(jq -r ".screenRecord.gsr.cbrBitrateKbps" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_CBR_BITRATE_KBPS" || "$GSR_CBR_BITRATE_KBPS" == "null" ]]; then
    GSR_CBR_BITRATE_KBPS="15000"
fi

GSR_COLOR_RANGE=$(jq -r ".screenRecord.gsr.colorRange" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_COLOR_RANGE" || "$GSR_COLOR_RANGE" == "null" ]]; then
    GSR_COLOR_RANGE="limited"
fi

GSR_PIXEL_FORMAT=$(jq -r ".screenRecord.gsr.pixelFormat" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_PIXEL_FORMAT" || "$GSR_PIXEL_FORMAT" == "null" ]]; then
    GSR_PIXEL_FORMAT="yuv420"
fi

GSR_TUNE=$(jq -r ".screenRecord.gsr.tune" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_TUNE" || "$GSR_TUNE" == "null" ]]; then
    GSR_TUNE="performance"
fi

GSR_AUDIO_CODEC=$(jq -r ".screenRecord.gsr.audioCodec" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_AUDIO_CODEC" || "$GSR_AUDIO_CODEC" == "null" ]]; then
    GSR_AUDIO_CODEC="opus"
fi

GSR_AUDIO_BITRATE=$(jq -r ".screenRecord.gsr.audioBitrate" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_AUDIO_BITRATE" || "$GSR_AUDIO_BITRATE" == "null" ]]; then
    GSR_AUDIO_BITRATE="0"
fi

GSR_MERGE_AUDIO_TRACKS=$(jq -r ".screenRecord.gsr.mergeAudioTracks" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_MERGE_AUDIO_TRACKS" || "$GSR_MERGE_AUDIO_TRACKS" == "null" ]]; then
    GSR_MERGE_AUDIO_TRACKS="true"
fi

GSR_RECORD_CURSOR=$(jq -r ".screenRecord.gsr.recordCursor" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_RECORD_CURSOR" || "$GSR_RECORD_CURSOR" == "null" ]]; then
    GSR_RECORD_CURSOR="true"
fi

GSR_KEYINT=$(jq -r ".screenRecord.gsr.keyint" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_KEYINT" || "$GSR_KEYINT" == "null" ]]; then
    GSR_KEYINT="2.0"
fi

GSR_FALLBACK_CPU_ENCODING=$(jq -r ".screenRecord.gsr.fallbackCpuEncoding" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_FALLBACK_CPU_ENCODING" || "$GSR_FALLBACK_CPU_ENCODING" == "null" ]]; then
    GSR_FALLBACK_CPU_ENCODING="true"
fi

GSR_LOW_POWER=$(jq -r ".screenRecord.gsr.lowPower" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_LOW_POWER" || "$GSR_LOW_POWER" == "null" ]]; then
    GSR_LOW_POWER="false"
fi

GSR_CAPTURE_SOURCE=$(jq -r ".screenRecord.gsr.captureSource" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_CAPTURE_SOURCE" || "$GSR_CAPTURE_SOURCE" == "null" ]]; then
    GSR_CAPTURE_SOURCE="auto"
fi

GSR_RESTORE_PORTAL_SESSION=$(jq -r ".screenRecord.gsr.restorePortalSession" "$CONFIG_FILE" 2>/dev/null)
if [[ -z "$GSR_RESTORE_PORTAL_SESSION" || "$GSR_RESTORE_PORTAL_SESSION" == "null" ]]; then
    GSR_RESTORE_PORTAL_SESSION="true"
fi

RECORDING_DIR=""

TIMER_PID=""  
SECONDS_ELAPSED=-1

if [[ -n "$CUSTOM_PATH" ]]; then
    RECORDING_DIR="$CUSTOM_PATH"
else
    RECORDING_DIR="$HOME/Videos"
fi

start_timer() {
    if [[ -n "$TIMER_PID" ]]; then
        kill "$TIMER_PID" 2>/dev/null
    fi

    ( 
        while true; do
            IS_PAUSED=$(jq -r ".screenRecord.paused" "$STATE_FILE" 2>/dev/null)
            if [[ "$IS_PAUSED" != "true" ]]; then
                SECONDS_ELAPSED=$((SECONDS_ELAPSED + 1))
                jq ".screenRecord.seconds = $SECONDS_ELAPSED" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
            fi
            sleep 1
        done
    ) &
    TIMER_PID=$!
}
stop_timer() {
    if [[ -n "$TIMER_PID" ]]; then
        kill "$TIMER_PID" 2>/dev/null
        wait "$TIMER_PID" 2>/dev/null
        TIMER_PID=""
        jq ".screenRecord.seconds = 0" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
    fi
}

cleanup() {
    stop_timer
    if [[ "$MIX_OWNER" -eq 1 ]]; then
        unload_mix_modules
    fi
}

on_signal() {
    if [[ -n "$REC_CHILD_PID" ]]; then
        if rec_pid_is_gsr "$REC_CHILD_PID"; then
            kill -INT "$REC_CHILD_PID" 2>/dev/null
        else
            kill -CONT "$REC_CHILD_PID" 2>/dev/null
            kill "$REC_CHILD_PID" 2>/dev/null
        fi
        wait "$REC_CHILD_PID" 2>/dev/null
        rm -f "$REC_PID_FILE" "$REC_SERVICE_FILE"
    fi
    exit 1
}

trap cleanup EXIT
trap on_signal INT TERM

getdate() {
    date '+%Y-%m-%d_%H.%M.%S'
}

getmicinput() {
    local mic=""
    if [[ -n "$REC_MIC_DEVICE" && "$REC_MIC_DEVICE" != *.monitor ]]; then
        if pactl list short sources 2>/dev/null | awk -v wanted="$REC_MIC_DEVICE" '$2 == wanted { found=1; exit } END { exit !found }'; then
            echo "$REC_MIC_DEVICE"
            return
        fi
    fi

    mic=$(pactl get-default-source 2>/dev/null)
    if [[ -n "$mic" && "$mic" != "null" && "$mic" != *.monitor ]]; then
        echo "$mic"
    fi
}

getaudiooutput() {
    local default_sink default_monitor monitor

    # The first monitor returned by pactl is not necessarily the monitor of
    # the current output (HDMI, USB and Bluetooth monitors can all precede it).
    # Start with PipeWire/PulseAudio's actual default sink so desktop audio is
    # captured from what the user is hearing.
    default_sink=$(pactl get-default-sink 2>/dev/null)
    if [[ -n "$default_sink" && "$default_sink" != "null" ]]; then
        default_monitor="${default_sink}.monitor"
        monitor=$(pactl list short sources 2>/dev/null | awk -v wanted="$default_monitor" '$2 == wanted { print $2; exit }')
        if [[ -n "$monitor" ]]; then
            echo "$monitor"
            return
        fi
    fi

    # Fallback for unusual PulseAudio setups without a matching default sink.
    monitor=$(pactl list short sources 2>/dev/null | awk '$2 ~ /\.monitor$/ { print $2; exit }')
    if [[ -z "$monitor" ]]; then
        return
    else
        echo "$monitor"
    fi
}
getactivemonitor() {
    local active=$(hyprctl monitors -j | jq -r '.[] | select(.focused == true) | .name' 2>/dev/null)
    if [[ -z "$active" || "$active" == "null" ]]; then
        # Fallback to the first monitor
        active=$(hyprctl monitors -j | jq -r '.[0].name' 2>/dev/null)
    fi
    if [[ -z "$active" || "$active" == "null" ]]; then
        # Second fallback
        active=$(hyprctl activeworkspace -j | jq -r '.monitor' 2>/dev/null)
    fi
    echo "$active"
}

# ── Codec: whichever one really records here ────────────────────────────────
# Neither `ffmpeg -encoders` nor a test encode with ffmpeg answers that. NVENC refuses
# pictures under ~145x49, so a tiny test encode failed on every NVIDIA card; VA-API encodes in
# ffmpeg and still fails in wf-recorder when the compositor runs on another GPU (its
# hwupload filter gets no device with FFmpeg 8). So each candidate records the screen for a
# moment with the options of the real recording, and the answer is remembered.
CODEC_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/ii-screen-record/codecs"

# DRM render nodes with a VA-API encoder driver: not NVIDIA, whose driver only decodes.
vaapi_devices() {
    local node driver
    for node in /dev/dri/renderD*; do
        [[ -e "$node" ]] || continue
        driver="$(basename "$(readlink -f "/sys/class/drm/${node##*/}/device/driver")")"
        [[ "$driver" == nvidia* || "$driver" == nouveau ]] || echo "$node"
    done
}

# The hardware codecs of one family (h264 | hevc), as "codec" or "codec@device".
hardware_codecs() {
    local family=$1 node
    echo "${family}_nvenc"
    for node in $(vaapi_devices); do echo "${family}_vaapi@$node"; done
    # Same Intel hardware as VA-API, but it takes frames from memory.
    echo "${family}_qsv"
    echo "${family}_amf"
}

# What to try, in order. It always ends in a CPU codec, which is used untested.
codec_candidates() {
    local family=h264 cpu=libx264
    if [[ "$REC_CODEC" == hevc_* || "$REC_CODEC" == "libx265" ]]; then
        family=hevc
        cpu=libx265
    fi
    if [[ "$REC_USE_GPU" == "true" && "$REC_CODEC" != libx26* ]]; then
        # The chosen codec first; then, for VA-API, the other way into the same GPU.
        if [[ "$REC_CODEC" != "auto" ]]; then
            hardware_codecs "$family" | grep "^${REC_CODEC}\(@\|$\)"
            [[ "$REC_CODEC" == *_vaapi ]] && echo "${family}_qsv"
        fi
        hardware_codecs "$family"
    fi | awk '!seen[$0]++'
    echo "$cpu"
}

# Whether the recorder, with CODEC_OPTS, produces a file with video on this output.
records_here() {
    local output=$1 probe ok=1
    probe="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/ii-rec-probe.XXXXXX")" || return 1
    timeout -k 2 -s INT 1.5 "$REC_BIN" -y -D -o "$output" "${CODEC_OPTS[@]}" -f "$probe/v.mkv" </dev/null &>/dev/null
    [[ -n "$(ffprobe -v error -select_streams v -show_entries packet=size -read_intervals '%+#1' \
        -of csv=p=0 "$probe/v.mkv" 2>/dev/null)" ]] && ok=0
    rm -rf "$probe"
    return $ok
}

# Everything a verdict depends on: a new driver, FFmpeg, kernel or recorder asks again.
codec_key() {
    local output=$1
    {
        printf '%s\n' "$output" "$REC_BIN" "$REC_FRAME_SYNC" "${CODEC_OPTS[@]}" | grep -v '^b='
        stat -Lc '%Y' "$REC_BIN_PATH" $(ldd "$REC_BIN_PATH" 2>/dev/null | awk '/libav/ { print $3 }') 2>/dev/null
        uname -r
        cat /sys/module/nvidia/version 2>/dev/null
        ls /dev/dri 2>/dev/null
        echo "$LIBVA_DRIVER_NAME"
    } | sha256sum | cut -c1-32
}

# Sets CODEC and CODEC_OPTS for a recording of this size on this output.
choose_codec() {
    local src_w=$1 src_h=$2 output=$3 candidate verdict
    REC_BIN_PATH="$(command -v "$REC_BIN")"
    mkdir -p "$CODEC_CACHE"
    # A "no" may have been a passing problem (a busy GPU): ask again after a day.
    find "$CODEC_CACHE" -type f -name '*.no' -mmin +1440 -delete 2>/dev/null

    while read -r candidate; do
        codec_options "$candidate" "$src_w" "$src_h"
        [[ "$CODEC" == libx26* ]] && break
        # Hardware encoders have a minimum picture size; a selection can be smaller.
        (( OUT_W < 256 || OUT_H < 128 )) && continue
        CODEC_VERDICT="$CODEC_CACHE/$(codec_key "$output")"
        [[ -e "$CODEC_VERDICT.no" ]] && continue
        [[ -e "$CODEC_VERDICT.yes" ]] && break
        updateloading true
        if records_here "$output"; then
            touch "$CODEC_VERDICT.yes"
            break
        fi
        touch "$CODEC_VERDICT.no"
    done < <(codec_candidates)

    if [[ "$REC_USE_GPU" == "true" && "$REC_CODEC" != "auto" && "$CODEC" != "$REC_CODEC" ]]; then
        notify-send "Recording with $CODEC" "$REC_CODEC does not record on this screen." -a 'Recorder' &
    fi
}

# Records with the chosen codec. A hardware one that ends at once with nothing on disk has
# stopped working since it was tested: forget that and record on the CPU.
record_with_codec() {
    local src_w=$1 src_h=$2 started=$SECONDS
    shift 2
    run_recorder "$@" "${CODEC_OPTS[@]}" -f "$FILENAME" "${AUDIO_ARGS[@]}" && return
    if [[ "$CODEC" != libx26* && ! -s "$FILENAME" ]] && (( SECONDS - started < 4 )); then
        rm -f "$CODEC_VERDICT.yes"
        touch "$CODEC_VERDICT.no"
        codec_options libx264 "$src_w" "$src_h"
        run_recorder "$@" "${CODEC_OPTS[@]}" -f "$FILENAME" "${AUDIO_ARGS[@]}"
    fi
}

# ── Quality: a resolution and a frame rate instead of a raw bitrate ──────────
# Mbps means nothing on its own — the same number is generous at 720p and starved
# at 4K — so the bitrate is derived from the pixels actually being encoded. The
# bits-per-pixel figures below are mirrored in ScreenRecordingConfig.qml so the
# settings page can show the same estimate before recording starts;
# test_screen_recording_contract.py fails if the two drift apart.
QUALITY_BPP_LOW="0.05"
QUALITY_BPP_BALANCED="0.09"
QUALITY_BPP_HIGH="0.15"
BITRATE_FLOOR_MBPS="1.5"
BITRATE_CEILING_MBPS="80"

# The target box a recording is fitted into, aspect ratio preserved. Empty means
# "native": whatever the screen or the selected region already is.
resolution_box() {
    case "$REC_RESOLUTION" in
        2160p) echo "3840 2160" ;;
        1440p) echo "2560 1440" ;;
        1080p) echo "1920 1080" ;;
        720p) echo "1280 720" ;;
        480p) echo "854 480" ;;
        *) echo "" ;;
    esac
}

quality_bpp() {
    case "$REC_QUALITY" in
        low) echo "$QUALITY_BPP_LOW" ;;
        high) echo "$QUALITY_BPP_HIGH" ;;
        *) echo "$QUALITY_BPP_BALANCED" ;;
    esac
}

# Hyprland reports a monitor's mode in physical pixels but positions it in
# logical ones, so a region's pixel count is its logical size times the scale of
# the monitor it lands on.
monitor_scale_at() {
    local x=$1 y=$2
    local scale
    scale=$(hyprctl monitors -j 2>/dev/null | jq -r --argjson x "$x" --argjson y "$y" \
        '[.[] | select($x >= .x and $y >= .y and $x < (.x + (.width / .scale)) and $y < (.y + (.height / .scale)))][0].scale // 1' 2>/dev/null)
    if [[ -z "$scale" || "$scale" == "null" ]]; then
        scale="1"
    fi
    echo "$scale"
}

monitor_name_at() {
    local name
    name=$(hyprctl monitors -j 2>/dev/null | jq -r --argjson x "$1" --argjson y "$2" \
        '[.[] | select($x >= .x and $y >= .y and $x < (.x + (.width / .scale)) and $y < (.y + (.height / .scale)))][0].name // ""' 2>/dev/null)
    echo "${name:-$(getactivemonitor)}"
}

# Appends the scaling filter and the derived bitrate to CODEC_OPTS, now that the
# size of what is about to be captured is known.
apply_quality() {
    local src_w=$1 src_h=$2 codec=$3
    local box_w box_h out_w out_h bitrate

    read -r box_w box_h <<< "$(resolution_box)"
    out_w="$src_w"
    out_h="$src_h"

    # Scaling up a small region to a big preset only wastes bits, so the box is
    # a ceiling rather than a target.
    if [[ -n "$box_w" ]] && (( src_w > box_w || src_h > box_h )); then
        read -r out_w out_h <<< "$(awk -v sw="$src_w" -v sh="$src_h" -v bw="$box_w" -v bh="$box_h" 'BEGIN {
            ratio = bw / sw
            if (bh / sh < ratio) ratio = bh / sh
            w = int(sw * ratio / 2) * 2
            h = int(sh * ratio / 2) * 2
            if (w < 2) w = 2
            if (h < 2) h = 2
            print w, h
        }')"
        if [[ "$codec" == *_vaapi ]]; then
            # VAAPI frames live on the GPU by the time the filter runs, so the
            # scaler has to be the VAAPI one; the CPU `scale` would never see them.
            CODEC_OPTS+=("-F" "scale_vaapi=w=${box_w}:h=${box_h}:force_original_aspect_ratio=decrease:force_divisible_by=2:format=nv12")
        else
            CODEC_OPTS+=("-F" "scale=${box_w}:${box_h}:force_original_aspect_ratio=decrease:force_divisible_by=2")
        fi
    fi

    bitrate=$(awk -v w="$out_w" -v h="$out_h" -v fps="$REC_FRAMERATE" -v bpp="$(quality_bpp)" \
        -v lo="$BITRATE_FLOOR_MBPS" -v hi="$BITRATE_CEILING_MBPS" 'BEGIN {
        mbps = w * h * fps * bpp / 1000000
        if (mbps < lo) mbps = lo
        if (mbps > hi) mbps = hi
        printf "%.1f", mbps
    }')
    CODEC_OPTS+=("-p" "b=${bitrate}M")
    OUT_W=$out_w
    OUT_H=$out_h
}

# Fills CODEC, CODEC_OPTS, OUT_W and OUT_H for a candidate ("codec" or "codec@device").
codec_options() {
    CODEC="${1%@*}"
    CODEC_OPTS=("-c" "$CODEC")

    # wf-recorder's -r *is* the constant-frame-rate switch: it holds the given
    # rate by repeating frames when the screen is idle. Leaving it out is what
    # gives the variable rate, where a frame only exists when something changed.
    if [[ "$REC_FRAME_SYNC" != "vfr" ]]; then
        CODEC_OPTS+=("-r" "$REC_FRAMERATE")
    fi

    case "$CODEC" in
        # Do NOT force --pixel-format nv12 here: it makes wf-recorder insert a
        # scale_vaapi conversion step that some VAAPI drivers (e.g. Intel Xe/Arc)
        # refuse with "Failed to configure graph filter: Function not implemented".
        # Letting wf-recorder auto-negotiate the pixel format works everywhere.
        *_vaapi) CODEC_OPTS+=("-d" "${1#*@}") ;;
        *_amf | *_qsv) CODEC_OPTS+=("--pixel-format" "nv12") ;;
        *) CODEC_OPTS+=("--pixel-format" "yuv420p") ;;
    esac

    # wf-recorder converts the screen to limited-range video but flags the file
    # as full range (yuvj), so players skip the range expansion and the picture looks
    # washed out; re-encoding sites like Discord ignore the flag, which is why it
    # looks right there. Label what is actually written: the VAAPI scaler uses
    # BT.709, swscale (every other path) its BT.601 default.
    if [[ "$CODEC" == *_vaapi ]]; then
        COLOR_MATRIX="bt709"
    else
        COLOR_MATRIX="smpte170m"
    fi
    CODEC_OPTS+=("-p" "color_range=tv" "-p" "colorspace=$COLOR_MATRIX"
        "-p" "color_primaries=bt709" "-p" "color_trc=bt709")

    apply_quality "$2" "$3" "$CODEC"
}

notify-send() {
    if [[ "$REC_SHOW_NOTIFICATIONS" == "true" ]]; then
        command notify-send "$@"
    fi
}

updateloading() {
    local state_value=$1
    jq ".screenRecord.loading = $state_value" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
}

updatestate() {
    local state_value=$1
    if [[ "$state_value" == "true" ]]; then
        jq "$STATE_JSON_PATH = true | .screenRecord.loading = false" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
        start_timer
    else
        jq "$STATE_JSON_PATH = false | .screenRecord.loading = false | .screenRecord.paused = false" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
        stop_timer
    fi
}

toggle_pause() {
    local current_paused=$(jq -r ".screenRecord.paused" "$STATE_FILE" 2>/dev/null)
    local target_paused="true"
    if [[ "$current_paused" == "true" ]]; then
        target_paused="false"
    fi

    # Act on the recorder FIRST, and only mirror the new state if it worked. A failed
    # pause that still flips the state file leaves the UI lying about the recording.
    if [[ "$REC_SERVICE" == "obs" ]] && { pgrep -x "obs" > /dev/null || pgrep -f "com.obsproject.Studio" > /dev/null; }; then
        python3 "$SCRIPT_DIR/obs_pause.py" 2>/dev/null || return
    elif rec_pid=$(rec_pid); then
        if rec_pid_is_gsr "$rec_pid"; then
            # gpu-screen-recorder handles pause/unpause natively via SIGUSR2.
            kill -USR2 "$rec_pid" || return
        else
            # wf-recorder has no pause feature and installs no SIGUSR1 handler, so the
            # default action applies: SIGUSR1 terminates it. That is why pausing used to
            # end the recording. Suspending the process instead keeps the encoder and the
            # output file alive; the paused span shows up as a still frame in the video.
            if [[ "$target_paused" == "true" ]]; then
                kill -STOP "$rec_pid" || return
            else
                kill -CONT "$rec_pid" || return
            fi
        fi
    else
        return
    fi

    if [[ "$target_paused" == "true" ]]; then
        jq ".screenRecord.paused = true" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
        notify-send "Recording Paused" -a 'Recorder' &
    else
        jq ".screenRecord.paused = false" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
        notify-send "Recording Resumed" -a 'Recorder' &
    fi
}

mkdir -p "$RECORDING_DIR"
cd "$RECORDING_DIR" || exit

ARGS=("$@")

if [[ "${ARGS[0]}" == "--pause" ]]; then
    toggle_pause
    exit 0
fi

MANUAL_REGION=""
# The setting turns sound on for every entry point (bar, keybinds, IPC);
# --sound still forces it for a single recording when the setting is off.
SOUND_FLAG=0
if [[ "$REC_RECORD_AUDIO" == "true" ]]; then
    SOUND_FLAG=1
fi
MIC_FLAG=0
if [[ "$REC_RECORD_MIC" == "true" ]]; then
    MIC_FLAG=1
fi
FULLSCREEN_FLAG=0
REGION_FLAG=0
WINDOW_FLAG=0
OBS_FLAG=0
FORCE_RECORD_FLAG=0

for ((i=0;i<${#ARGS[@]};i++)); do
    if [[ "${ARGS[i]}" == "--force-record" ]]; then
        FORCE_RECORD_FLAG=1
    elif [[ "${ARGS[i]}" == "--region" ]]; then
        REGION_FLAG=1
        if (( i+1 < ${#ARGS[@]} )) && [[ ! "${ARGS[i+1]}" =~ ^-- ]]; then
            MANUAL_REGION="${ARGS[i+1]}"
            i=$((i+1))
        fi
    elif [[ "${ARGS[i]}" == "--window" ]]; then
        WINDOW_FLAG=1
    elif [[ "${ARGS[i]}" == "--sound" ]]; then
        SOUND_FLAG=1
    elif [[ "${ARGS[i]}" == "--mic" ]]; then
        MIC_FLAG=1
    elif [[ "${ARGS[i]}" == "--fullscreen" ]]; then
        FULLSCREEN_FLAG=1
    elif [[ "${ARGS[i]}" == "--obs" ]]; then
        OBS_FLAG=1
    fi
done

AUDIO_ARGS=()
USE_AUDIO_MIX=0
AUDIO_DEVICE=""
MIC_DEVICE=""
if [[ $SOUND_FLAG -eq 1 || $MIC_FLAG -eq 1 ]]; then
    if [[ $SOUND_FLAG -eq 1 ]]; then
        AUDIO_DEVICE=$(getaudiooutput)
    fi
    if [[ $MIC_FLAG -eq 1 ]]; then
        MIC_DEVICE=$(getmicinput)
    fi

    if [[ $SOUND_FLAG -eq 1 && $MIC_FLAG -eq 1 && -n "$MIC_DEVICE" ]]; then
        if [[ -n "$AUDIO_DEVICE" ]]; then
            USE_AUDIO_MIX=1
            AUDIO_ARGS=("--audio=${MIX_SINK_NAME}.monitor")
        else
            AUDIO_ARGS=("--audio=$MIC_DEVICE")
        fi
    elif [[ $SOUND_FLAG -eq 1 ]]; then
        if [[ -n "$AUDIO_DEVICE" ]]; then
            AUDIO_ARGS=("--audio=$AUDIO_DEVICE")
        else
            # Let wf-recorder select its backend's default source when pactl cannot
            # expose a monitor name (for example during an audio-server restart).
            AUDIO_ARGS=("--audio")
        fi
    elif [[ -n "$MIC_DEVICE" ]]; then
        AUDIO_ARGS=("--audio=$MIC_DEVICE")
    fi

    if [[ ${#AUDIO_ARGS[@]} -gt 0 ]]; then
        # ffmpeg's AAC default of 128 kb/s audibly dulls music. wf-recorder 0.6.0
        # drops -P options (avcodec_open2 gets NULL instead of the dictionary), so
        # this only takes effect once a release carries the upstream fix; until
        # then it is ignored harmlessly and audio stays at 128 kb/s.
        AUDIO_ARGS+=("-C" "aac" "-P" "b=320k")
    fi
fi

IS_OBS_RECORDING=0
if [[ "$REC_SERVICE" == "obs" ]]; then
    if pgrep -x "obs" > /dev/null || pgrep -f "com.obsproject.Studio" > /dev/null; then
        STATUS=$(python3 "$SCRIPT_DIR/obs_control.py" status 2>/dev/null)
        if [[ "$STATUS" == "active" ]]; then
            IS_OBS_RECORDING=1
        fi
    fi
fi

if rec_pid=$(rec_pid); then
    notify-send "Recording Stopped" "Stopped" -a 'Recorder' &
    updatestate false
    if rec_pid_is_gsr "$rec_pid"; then
        # gpu-screen-recorder finalizes the output cleanly on SIGINT.
        kill -INT "$rec_pid" 2>/dev/null
        for _ in {1..80}; do
            kill -0 "$rec_pid" 2>/dev/null || break
            sleep 0.05
        done
    else
        # A paused recorder is SIGSTOPped: it cannot run its shutdown handler (and would
        # never flush the file) until it is resumed, so always continue it before killing.
        kill -CONT "$rec_pid" 2>/dev/null
        kill "$rec_pid" 2>/dev/null
        for _ in {1..40}; do
            kill -0 "$rec_pid" 2>/dev/null || break
            sleep 0.05
        done
    fi
    rm -f "$REC_PID_FILE" "$REC_SERVICE_FILE"
    unload_mix_modules
    exit 0
fi

if [[ $IS_OBS_RECORDING -eq 1 ]]; then
    notify-send "Stopping OBS Recording..." "Saving file..." -a 'Recorder' &
    python3 "$SCRIPT_DIR/obs_control.py" stop
    sleep 1.5
    pkill -x "obs" || pkill -f "com.obsproject.Studio"
    exit 0
fi

# If toolbar is enabled, open the toolbar instead of recording directly
if [[ "$REC_USE_TOOLBAR" == "true" && $FORCE_RECORD_FLAG -eq 0 ]]; then
    qs -c ii ipc call recordingToolbar open
    exit 0
fi

# Unload any stale mix modules left behind by an interrupted recording.
unload_mix_modules


if [[ $WINDOW_FLAG -eq 1 && -z "$MANUAL_REGION" ]]; then
    ACTIVE_WIN=$(hyprctl activewindow -j 2>/dev/null)
    WIN_ADDR=$(echo "$ACTIVE_WIN" | jq -r '.address // empty' 2>/dev/null)
    if [[ -n "$WIN_ADDR" && "$WIN_ADDR" != "null" && "$WIN_ADDR" != "0x0" ]]; then
        WIN_X=$(echo "$ACTIVE_WIN" | jq -r '.at[0]' 2>/dev/null)
        WIN_Y=$(echo "$ACTIVE_WIN" | jq -r '.at[1]' 2>/dev/null)
        WIN_W=$(echo "$ACTIVE_WIN" | jq -r '.size[0]' 2>/dev/null)
        WIN_H=$(echo "$ACTIVE_WIN" | jq -r '.size[1]' 2>/dev/null)

        MANUAL_REGION="${WIN_X},${WIN_Y} ${WIN_W}x${WIN_H}"
    else
        # Fallback to interactive region selection if no window is active
        REGION_FLAG=1
    fi
fi

if [[ $REGION_FLAG -eq 1 && -z "$MANUAL_REGION" ]]; then
    # Interactive region selection
    MANUAL_REGION=$(slurp)
    if [[ -z "$MANUAL_REGION" ]]; then
        # notify-send "Recording cancelled" "No region selected" -a 'Recorder' & disown
        exit 0
    fi
fi
OBS_CMD=""
if [[ "$REC_SERVICE" == "obs" ]]; then
    if [[ -d "/var/lib/flatpak/app/com.obsproject.Studio" || -d "$HOME/.local/share/flatpak/app/com.obsproject.Studio" ]]; then
        OBS_CMD="flatpak run com.obsproject.Studio"
    elif command -v obs &> /dev/null; then
        OBS_CMD="obs"
    elif flatpak list 2>/dev/null | grep -q "com.obsproject.Studio"; then
        OBS_CMD="flatpak run com.obsproject.Studio"
    fi
fi

# Set loading state immediately to give UI feedback
updateloading true

if [[ -n "$OBS_CMD" ]]; then
    OBS_WAS_RUNNING=0
    if pgrep -x "obs" > /dev/null || pgrep -f "com.obsproject.Studio" > /dev/null; then
        OBS_WAS_RUNNING=1
    fi

    if [[ $OBS_WAS_RUNNING -eq 0 ]]; then
        notify-send "Starting OBS..." "OBS starting, please wait..." -a 'Recorder' &
        # Do NOT pass --startrecording here: OBS would open the xdg-desktop-portal
        # screen-picker dialog. Instead, open OBS minimized with its saved scenes,
        # then trigger recording via WebSocket so it uses the pre-configured sources.
        nohup $OBS_CMD --minimize-to-tray > /dev/null 2>&1 &

        # Wait for OBS process to appear
        for i in {1..30}; do
            if pgrep -x "obs" > /dev/null || pgrep -f "com.obsproject.Studio" > /dev/null; then
                break
            fi
            sleep 1
        done
    fi

    # Wait for WebSocket server to become available (OBS needs a few seconds after
    # process launch before the WebSocket server is ready to accept requests).
    # obs_control.py now returns "error" when the connection itself fails, so we
    # can keep waiting instead of mistaking the failure for an idle recording state.
    WEBSOCKET_READY=0
    for i in {1..30}; do
        STATUS=$(python3 "$SCRIPT_DIR/obs_control.py" status 2>/dev/null)
        if [[ "$STATUS" == "inactive" || "$STATUS" == "active" ]]; then
            WEBSOCKET_READY=1
            break
        fi
        sleep 1
    done

    if [[ $WEBSOCKET_READY -eq 0 ]]; then
        notify-send "OBS Error" "Could not reach OBS WebSocket server. Check OBS -> Tools -> WebSocket Server Settings." -a 'Recorder' &
        pkill -x "obs" 2>/dev/null || pkill -f "com.obsproject.Studio" 2>/dev/null
        updatestate false
        exit 1
    fi

    notify-send "Starting OBS Recording..." "Triggering via WebSocket" -a 'Recorder' &
    python3 "$SCRIPT_DIR/obs_control.py" start

    # Wait for the recording to actually become active before entering the watchdog
    # loop. This is critical: a Wayland pipewire-screen-cast source may pop up the
    # xdg-desktop-portal screen picker when start_record() is issued, and the user
    # needs time to choose a monitor. Until they do, status stays "inactive" and the
    # previous watchdog would have killed OBS immediately (the original bug).
    RECORDING_ACTIVE=0
    for i in {1..60}; do
        if ! pgrep -x "obs" > /dev/null && ! pgrep -f "com.obsproject.Studio" > /dev/null; then
            break
        fi
        STATUS=$(python3 "$SCRIPT_DIR/obs_control.py" status 2>/dev/null)
        if [[ "$STATUS" == "active" ]]; then
            RECORDING_ACTIVE=1
            break
        fi
        if [[ "$STATUS" == "error" ]]; then
            break
        fi
        sleep 1
    done

    if [[ $RECORDING_ACTIVE -eq 0 ]]; then
        notify-send "Recording Failed" "OBS did not start recording. Make sure your scene has a screen capture source and accept the Wayland portal dialog if it appears." -a 'Recorder' &
        sleep 2
        pkill -x "obs" 2>/dev/null || pkill -f "com.obsproject.Studio" 2>/dev/null
        updatestate false
        exit 1
    fi

    updatestate true

    # Now that we have confirmed the recording is "active", watch for it to become
    # "inactive" (which means the user stopped it via a second record.sh call) or
    # for OBS to be killed externally.
    while true; do
        if ! pgrep -x "obs" > /dev/null && ! pgrep -f "com.obsproject.Studio" > /dev/null; then
            break
        fi
        STATUS=$(python3 "$SCRIPT_DIR/obs_control.py" status 2>/dev/null)
        if [[ "$STATUS" != "active" ]]; then
            # Recording stopped. Give OBS a moment to flush the file, then close it.
            sleep 1
            pkill -x "obs" 2>/dev/null || pkill -f "com.obsproject.Studio" 2>/dev/null
            break
        fi
        sleep 1
    done
    
    if [[ -n "$MANUAL_REGION" ]]; then
        notify-send "Processing Region..." "Cropping video, please wait..." -a 'Recorder' &
        LATEST_FILE=$(ls -1t | grep -E '\.(mp4|mkv|flv|mov)$' | head -1)
        if [[ -n "$LATEST_FILE" ]]; then
             # MANUAL_REGION is in format "X,Y WxH" (slurp)
             # ffmpeg crop filter: crop=w:h:x:y
             W=$(echo "$MANUAL_REGION" | cut -d' ' -f2 | cut -d'x' -f1)
             H=$(echo "$MANUAL_REGION" | cut -d' ' -f2 | cut -d'x' -f2)
             X=$(echo "$MANUAL_REGION" | cut -d' ' -f1 | cut -d',' -f1)
             Y=$(echo "$MANUAL_REGION" | cut -d' ' -f1 | cut -d',' -f2)
             
             ffmpeg -i "$LATEST_FILE" -filter:v "crop=$W:$H:$X:$Y" "cropped_$LATEST_FILE" -y && mv "cropped_$LATEST_FILE" "$LATEST_FILE"
             notify-send "Recording Finished" "Saved to: $PWD/$LATEST_FILE" -a 'Recorder' &
        fi
    fi

    LATEST_FILE=$(ls -1t | grep -E '\.(mp4|mkv|flv|mov)$' | head -1)
    if [[ -n "$LATEST_FILE" ]]; then
        notify-send "Recording Finished" "Saved to: $PWD/$LATEST_FILE" -a 'Recorder' &
        qs -c ii ipc call launchVideoEditor handle "$PWD/$LATEST_FILE"
    fi

    updatestate false
    exit 0
elif [[ "$REC_SERVICE" == "gpu-screen-recorder" ]]; then
    if ! gsr_command; then
        notify-send "GPU Screen Recorder not found" "Fedora: sudo dnf copr enable brycensranch/gpu-screen-recorder-git && sudo dnf install gpu-screen-recorder | Arch: sudo pacman -S gpu-screen-recorder | Flatpak: com.dec05eba.gpu_screen_recorder" -a 'Recorder' &
        updatestate false
        exit 1
    fi

    case "$REC_FORMAT" in
        mp4|mkv|webm|flv) gsr_format="$REC_FORMAT" ;;
        *) gsr_format="mp4" ;;
    esac
    FILENAME="recording_$(getdate).${gsr_format}"

    GSR_ARGS=()
    if [[ "$GSR_CAPTURE_SOURCE" == "portal" ]]; then
        GSR_PORTAL_TOKEN="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/gsr-portal-token"
        mkdir -p "$(dirname "$GSR_PORTAL_TOKEN")"
        GSR_ARGS+=(
            "-w" "portal"
            "-restore-portal-session" "$(bool_to_yesno "$GSR_RESTORE_PORTAL_SESSION")"
            "-portal-session-token-filepath" "$GSR_PORTAL_TOKEN"
        )
    elif [[ $FULLSCREEN_FLAG -eq 1 ]]; then
        MONITOR="$(getactivemonitor)"
        GSR_ARGS+=("-w" "$MONITOR")
    else
        if [[ -n "$MANUAL_REGION" ]]; then
            region="$MANUAL_REGION"
        else
            if ! region="$(slurp 2>&1)"; then
                notify-send "Recording cancelled" "Selection was cancelled" -a 'Recorder' & disown
                updatestate false
                exit 1
            fi
        fi

        pos="${region%% *}"      # x,y
        size="${region##* }"     # WxH
        x="${pos%,*}"
        y="${pos#*,}"
        GSR_ARGS+=("-w" "region" "-region" "${size}+${x}+${y}")
    fi

    GSR_ARGS+=("-c" "$gsr_format" "-f" "$REC_FRAMERATE" "-fm" "$REC_FRAME_SYNC")

    read -r box_w box_h <<< "$(resolution_box)"
    if [[ -n "$box_w" && -n "$box_h" ]]; then
        GSR_ARGS+=("-s" "${box_w}x${box_h}")
    fi

    if [[ "$REC_USE_GPU" == "true" ]]; then
        GSR_ARGS+=("-encoder" "gpu" "-fallback-cpu-encoding" "$(bool_to_yesno "$GSR_FALLBACK_CPU_ENCODING")")
    else
        GSR_ARGS+=("-encoder" "cpu")
    fi

    GSR_ARGS+=("-k" "$GSR_CODEC" "-bm" "$GSR_BITRATE_MODE")
    if [[ "$GSR_BITRATE_MODE" == "cbr" ]]; then
        GSR_ARGS+=("-q" "$GSR_CBR_BITRATE_KBPS")
    else
        GSR_ARGS+=("-q" "$GSR_QUALITY")
    fi

    GSR_ARGS+=(
        "-cr" "$GSR_COLOR_RANGE"
        "-pixfmt" "$GSR_PIXEL_FORMAT"
        "-tune" "$GSR_TUNE"
        "-cursor" "$(bool_to_yesno "$GSR_RECORD_CURSOR")"
        "-keyint" "$GSR_KEYINT"
        "-low-power" "$(bool_to_yesno "$GSR_LOW_POWER")"
    )

    gsr_audio_out=""
    gsr_audio_in=""
    if [[ $SOUND_FLAG -eq 1 ]]; then
        gsr_audio_out="default_output"
    fi
    if [[ $MIC_FLAG -eq 1 ]]; then
        if [[ -n "$REC_MIC_DEVICE" && -n "$MIC_DEVICE" ]]; then
            gsr_audio_in="device:${MIC_DEVICE}"
        else
            gsr_audio_in="default_input"
        fi
    fi

    if [[ -n "$gsr_audio_out" && -n "$gsr_audio_in" ]]; then
        if [[ "$GSR_MERGE_AUDIO_TRACKS" == "true" ]]; then
            GSR_ARGS+=("-a" "${gsr_audio_out}|${gsr_audio_in}")
        else
            GSR_ARGS+=("-a" "$gsr_audio_out" "-a" "$gsr_audio_in")
        fi
    elif [[ -n "$gsr_audio_out" ]]; then
        GSR_ARGS+=("-a" "$gsr_audio_out")
    elif [[ -n "$gsr_audio_in" ]]; then
        GSR_ARGS+=("-a" "$gsr_audio_in")
    fi

    if [[ -n "$gsr_audio_out" || -n "$gsr_audio_in" ]]; then
        GSR_ARGS+=("-ac" "$GSR_AUDIO_CODEC")
        if [[ "$GSR_AUDIO_BITRATE" =~ ^[0-9]+$ ]] && (( GSR_AUDIO_BITRATE > 0 )); then
            GSR_ARGS+=("-ab" "$GSR_AUDIO_BITRATE")
        fi
    fi

    GSR_ARGS+=("-o" "$FILENAME")

    notify-send "Starting recording" "$FILENAME" -a 'Recorder' & disown
    updatestate true
    run_gsr_recorder "${GSR_ARGS[@]}"

    if [[ -f "$FILENAME" ]]; then
        notify-send "Recording Finished" "Saved to: $PWD/$FILENAME" -a 'Recorder' &
        qs -c ii ipc call launchVideoEditor handle "$PWD/$FILENAME"
    fi
    updatestate false
else
    FILENAME="recording_$(getdate).${REC_FORMAT}"

    prepare_wf_audio() {
        if [[ $USE_AUDIO_MIX -eq 1 ]]; then
            if ! setup_audio_mix "$AUDIO_DEVICE" "$MIC_DEVICE"; then
                notify-send "Recording Audio Warning" "Could not mix desktop audio and microphone; recording microphone only." -a 'Recorder' &
                AUDIO_ARGS=("--audio=$MIC_DEVICE" "-C" "aac" "-P" "b=320k")
            fi
        fi
    }

    if [[ $FULLSCREEN_FLAG -eq 1 ]]; then
        MONITOR="$(getactivemonitor)"
        read -r MON_W MON_H <<< "$(hyprctl monitors -j 2>/dev/null | jq -r --arg m "$MONITOR" \
            '[.[] | select(.name == $m)][0] | "\(.width) \(.height)"' 2>/dev/null)"
        if [[ -z "$MON_W" || "$MON_W" == "null" ]]; then
            MON_W=1920
            MON_H=1080
        fi
        choose_codec "$MON_W" "$MON_H" "$MONITOR"
        prepare_wf_audio

        notify-send "Starting recording" "$FILENAME" -a 'Recorder' & disown
        updatestate true
        record_with_codec "$MON_W" "$MON_H" -o "$MONITOR"
    else
        # If a manual region was provided via --region, use it; otherwise run slurp as before.
        if [[ -n "$MANUAL_REGION" ]]; then
            region="$MANUAL_REGION"
        else
            if ! region="$(slurp 2>&1)"; then
                notify-send "Recording cancelled" "Selection was cancelled" -a 'Recorder' & disown
                updatestate false
                exit 1
            fi
        fi

        pos="${region%% *}"      # x,y
        size="${region##* }"     # WxH
        x="${pos%,*}"
        y="${pos#*,}"
        geometry="${x},${y} ${size}"

        # slurp works in logical coordinates; the recorded file is in physical
        # pixels, so the scale of the monitor the selection landed on is what
        # turns one into the other.
        region_scale="$(monitor_scale_at "$x" "$y")"
        read -r REGION_W REGION_H <<< "$(awk -v s="${size%x*}" -v t="${size#*x}" -v scale="$region_scale" 'BEGIN {
            printf "%d %d", int(s * scale + 0.5), int(t * scale + 0.5)
        }')"
        choose_codec "$REGION_W" "$REGION_H" "$(monitor_name_at "$x" "$y")"
        prepare_wf_audio

        notify-send "Starting recording" "$FILENAME" -a 'Recorder' & disown
        updatestate true
        # With a geometry, wf-recorder detects the containing output from the
        # global xdg-output coordinates. Forcing the focused output here makes
        # selections on another monitor invalid and silently records the full
        # output instead.
        record_with_codec "$REGION_W" "$REGION_H" --geometry "$geometry"
    fi

    # Post recording action (launch video editor)
    if [[ -f "$FILENAME" ]]; then
        notify-send "Recording Finished" "Saved to: $PWD/$FILENAME" -a 'Recorder' &
        qs -c ii ipc call launchVideoEditor handle "$PWD/$FILENAME"
    fi
    updatestate false
fi

#!/usr/bin/env bash
# Spectrum of one app's sound: app_spectrum.sh <PipeWire node name> <bands>
# One line per frame on stdout: `v;v;…;`, 0 to 1000, low to high frequencies.
# It taps the app's own stream, so other apps' sound stays out; with no such stream it waits for
# one (never falling back to the microphone). Without pw-record, cava listens to the whole output.
set -u
exec 9>&-
node=$1
bands=$2
command -v cava >/dev/null || exit 127

pids=()
trap 'kill "${pids[@]}" 2>/dev/null' EXIT
trap 'exit 0' TERM INT HUP
# The app may be killed without a chance to stop this script: its children then end with it.
tied=()
command -v setpriv >/dev/null && tied=(setpriv --pdeathsig TERM)

input=""
if command -v pw-record >/dev/null; then
    input=$'[input]\nmethod = fifo\nsource = /dev/stdin\nsample_rate = 44100\nsample_bits = 16'
fi
conf="[general]
framerate = 60
autosens = 1
bars = $bands
lower_cutoff_freq = 45
higher_cutoff_freq = 12000
$input
[output]
method = raw
raw_target = /dev/stdout
data_format = ascii
ascii_max_range = 1000
channels = mono
mono_option = average
[smoothing]
noise_reduction = 45"

if [[ -n $input ]]; then
    exec 3< <(exec "${tied[@]}" pw-record --target "$node" --rate 44100 --channels 2 --format s16 --raw --latency 20ms \
        -P '{ node.name=ii-spectrum node.dont-fallback=true node.linger=true node.dont-move=true state.restore-target=false }' - 2>/dev/null)
    pids+=($!)
    "${tied[@]}" cava -p /dev/fd/4 <&3 4<<<"$conf" &
else
    "${tied[@]}" cava -p /dev/fd/4 4<<<"$conf" &
fi
pids+=($!)
exec 3<&-
# Either one ending (cava also ends when nobody reads it any more) ends the other.
wait -n "${pids[@]}"

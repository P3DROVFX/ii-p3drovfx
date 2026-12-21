#!/usr/bin/env bash
# Measure PSS, Pss_Anon, and child processes of running ii Text Editor (apps/texteditor.qml).
set -euo pipefail

pids="$(pgrep -f 'apps/texteditor\.qml' || true)"
qs_pids=""
for p in $pids; do
    if [[ -r "/proc/$p/comm" ]]; then
        c="$(cat "/proc/$p/comm")"
        if [[ "$c" == "qs" || "$c" == "quickshell" ]]; then
            qs_pids+=" $p"
        fi
    fi
done
if [[ -z "${qs_pids// /}" ]]; then
    echo "No running apps/texteditor.qml process found." >&2
    exit 1
fi

printf '%-8s %-12s %-12s %-10s\n' "PID" "PSS (MB)" "Anon (MB)" "Children"
printf '%-8s %-12s %-12s %-10s\n' "--------" "------------" "------------" "----------"
for pid in $qs_pids; do
    if [[ ! -r "/proc/$pid/smaps_rollup" ]]; then
        continue
    fi
    pss_kb="$(awk '/^Pss:/ { print $2; exit }' "/proc/$pid/smaps_rollup")"
    anon_kb="$(awk '/^Pss_Anon:/ { print $2; exit }' "/proc/$pid/smaps_rollup")"
    children="$(pgrep -P "$pid" | wc -l | tr -d ' ')"
    pss_mb="$(awk -v k="${pss_kb:-0}" 'BEGIN { printf "%.1f", k / 1024.0 }')"
    anon_mb="$(awk -v k="${anon_kb:-0}" 'BEGIN { printf "%.1f", k / 1024.0 }')"
    printf '%-8s %-12s %-12s %-10s\n' "$pid" "$pss_mb" "$anon_mb" "$children"
done

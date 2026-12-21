#!/usr/bin/env bash
# Start and stop the ii hotspot without dropping the Wi-Fi client connection.
#
#   hotspot.sh probe <ifname>         channels the radio can hold with AP + client
#   hotspot.sh status                 "<ifname> <band>" while the concurrent AP runs
#   hotspot.sh start <uuid> <ifname>
#   hotspot.sh stop <uuid>
#
# With the adapter idle, NetworkManager runs the saved profile itself. With the
# adapter connected, NetworkManager cannot help: it would hand a second
# interface to wpa_supplicant, which forces station mode and is refused by any
# radio that allows a single station (iwlwifi and most others). That case runs
# hostapd on an interface NetworkManager ignores, through hotspot-root.sh.
set -o pipefail
export LC_ALL=C

here=$(dirname "$(readlink -f "$0")")
ap=ii-hotspot-ap
root_dir=${II_HOTSPOT_RUN_DIR:-/run/ii-hotspot}
net_dir=${II_HOTSPOT_NET_DIR:-/sys/class/net}
nm_conf=${II_HOTSPOT_NM_CONF:-/run/NetworkManager/conf.d/90-ii-hotspot.conf}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

channels_for() {
    local info phy
    info=$(iw dev "$1" info 2>/dev/null) || return 1
    phy=$(awk '$1 == "wiphy" { print "phy" $2 }' <<< "$info")
    [[ -n $phy ]] || return 1
    iw phy "$phy" info | awk '
        function record(   remaining, group, managed, ap, capacity) {
            remaining = combo
            while (match(remaining, /#\{[^}]+\} <= [0-9]+/)) {
                group = substr(remaining, RSTART, RLENGTH)
                remaining = substr(remaining, RSTART + RLENGTH)
                capacity = group
                sub(/^.*<= /, "", capacity)
                if (group ~ /[ {,]managed[ ,}]/) managed = 1
                if (group ~ /[ {,]AP[ ,}]/) {
                    if (group ~ /[ {,]managed[ ,}]/ && capacity < 2) continue
                    ap = 1
                }
            }
            if (managed && ap && combo ~ /total <= ([2-9]|[1-9][0-9]+)/) {
                if (match(combo, /#channels <= [0-9]+/)) {
                    count = substr(combo, RSTART + 13, RLENGTH - 13) + 0
                    if (count > channels) channels = count
                }
            }
            combo = ""
        }
        /valid interface combinations:/ { found = 1; next }
        found && /^[[:space:]]*\*/ { record(); combo = $0; next }
        found && /^[[:space:]]*[[:alpha:]]/ && !/total <=/ { exit }
        found { combo = combo " " $0 }
        END { record(); if (found) print channels + 0 }
    '
}

# The root helper holds its lock for exactly as long as the hotspot exists.
helper_running() {
    [[ -e $root_dir/lock ]] || return 1
    ! flock -n "$root_dir/lock" true 2>/dev/null
}

helper_status() {
    [[ -r $root_dir/status ]] && cat "$root_dir/status"
}

stop_helper() {
    helper_running || return 0
    [[ -w $root_dir/control ]] || fail "The running hotspot belongs to another user."
    echo stop > "$root_dir/control"
    for ((i = 0; i < 100; i++)); do
        helper_running || return 0
        sleep 0.1
    done
    fail "The hotspot did not stop within 10 seconds."
}

# A helper killed outright leaves its interface and NAT table behind.
cleanup_leftovers() {
    helper_running && return 0
    [[ -e $net_dir/$ap || -e $nm_conf ]] || return 0
    pkexec /usr/bin/env bash "$here/hotspot-root.sh" cleanup ||
        fail "A previous hotspot left its interface behind, and removing it needs administrator approval."
}

action=${1:-}
case $action in
    probe)
        channels_for "${2:-}"
        exit $?
        ;;
    status)
        if helper_running; then
            read -r _ state ifname band _ <<< "$(helper_status)"
            [[ $state == running ]] && printf '%s %s\n' "$ifname" "$band"
        fi
        exit 0
        ;;
    start|stop) ;;
    *) fail "Unknown action: $action" ;;
esac

uuid=${2:-}
[[ $uuid =~ ^[[:xdigit:]-]{36}$ ]] || fail "No hotspot profile is saved yet."
[[ -n $XDG_RUNTIME_DIR ]] || fail "The session has no runtime directory."
exec 9>"$XDG_RUNTIME_DIR/ii-hotspot.lock" || exit 1
flock -n 9 || fail "Another hotspot operation is still running."

stop_helper
if [[ $action == stop ]]; then
    if nmcli -g UUID connection show --active | grep -Fxq "$uuid"; then
        nmcli connection down uuid "$uuid" >/dev/null || fail "NetworkManager could not stop the hotspot."
    fi
    exit 0
fi

parent=${3:-}
[[ -n $parent && $parent != "$ap" ]] || fail "No Wi-Fi adapter is available."
if nmcli -t -f UUID,DEVICE connection show --active | grep -Fxq "$uuid:$parent"; then
    nmcli connection down uuid "$uuid" >/dev/null || exit 1
fi
cleanup_leftovers

state=$(nmcli -g GENERAL.STATE device show "$parent") || fail "NetworkManager does not know the adapter $parent."
case ${state%% *} in
    20) fail "The Wi-Fi adapter is unavailable. Check that Wi-Fi is turned on and not blocked by airplane mode." ;;
    30)
        out=$(nmcli --wait 25 connection up uuid "$uuid" ifname "$parent" 2>&1) && exit 0
        fail "NetworkManager could not start the hotspot: $(sed -n 's/^Error: //p' <<< "$out" | head -n1)"
        ;;
    100) ;;
    *) fail "The Wi-Fi adapter is still connecting or disconnecting. Try again in a few seconds." ;;
esac

# ---- Concurrent access point beside a live client connection ---------------
network=$(nmcli -g GENERAL.CONNECTION device show "$parent")
missing=()
for bin in iw hostapd dnsmasq pkexec; do
    command -v "$bin" >/dev/null || [[ -x /usr/sbin/$bin ]] || missing+=("$bin")
done
command -v nft >/dev/null || command -v iptables >/dev/null || missing+=("nftables")
((${#missing[@]} == 0)) ||
    fail "Sharing Wi-Fi while connected to \"$network\" needs: ${missing[*]}. Install them, or disconnect from \"$network\" to run the hotspot on its own."

channels=$(channels_for "$parent") || channels=0
[[ $channels =~ ^[1-9][0-9]*$ ]] ||
    fail "This adapter cannot run an access point while connected to \"$network\". Disconnect from it, or plug in a cable, to start the hotspot."

info=$(iw dev "$parent" info) || fail "Could not read the channel of \"$network\"."
read -r channel frequency < <(awk '$1 == "channel" {gsub(/\(/, "", $3); print $2, $3}' <<< "$info")
case $frequency in
    24[0-9][0-9]) hw=g ;;
    5[0-9][0-9][0-9]) hw=a ;;
    *) fail "\"$network\" uses a band (${frequency:-unknown} MHz) the hotspot cannot share. Connect to a 2.4 or 5 GHz network." ;;
esac
# The radio follows the AP it is connected to, and an access point may not
# start on a radar (DFS) or passive (no IR) channel.
phy=$(awk '$1 == "wiphy" { print "phy" $2 }' <<< "$info")
if iw phy "$phy" info | grep -E "\[$channel\]" | grep -qiE 'no IR|radar'; then
    fail "\"$network\" is on channel $channel, where regulations forbid starting an access point. Connect to a network on another channel (2.4 GHz always works) to share it."
fi

fields=802-11-wireless.ssid,802-11-wireless.hidden,802-11-wireless-security.key-mgmt
profile=$(nmcli -e no -g "$fields" connection show uuid "$uuid") || fail "The hotspot profile could not be read."
mapfile -t values <<< "$profile"
ssid=${values[0]} hidden=${values[1]} keymgmt=${values[2]:-}
case $keymgmt in
    "") security=open ;;
    sae) security=sae ;;
    *) security=wpa-psk ;;
esac
secret=""
if [[ $security != open ]]; then
    secret=$(nmcli -s -e no -g 802-11-wireless-security.psk connection show uuid "$uuid") ||
        fail "NetworkManager did not hand over the hotspot password."
fi
[[ -n $ssid ]] || fail "The hotspot has no name."
ssid_hex=$(printf '%s' "$ssid" | od -An -v -tx1 | tr -d ' \n')
token=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')

request=$(mktemp "$XDG_RUNTIME_DIR/ii-hotspot.XXXXXX") || exit 1
log=$XDG_RUNTIME_DIR/ii-hotspot.log
printf '%s\n%s\n%s\n%s\n' "$ssid_hex" "$security" "$hidden" "$secret" > "$request"
unset secret
# setsid keeps the helper out of the shell's process group; it outlives this
# script for as long as the hotspot runs.
exec 7< "$request"
rm -f "$request"
setsid pkexec /usr/bin/env bash "$here/hotspot-root.sh" run "$token" "$parent" "$channel" "$hw" \
    <&7 > "$log" 2>&1 9>&- &
helper=$!
exec 7<&-

# The password dialog can stay open for a while; wait as long as pkexec does.
while kill -0 "$helper" 2>/dev/null; do
    read -r tok state rest < <(helper_status 2>/dev/null)
    if [[ $tok == "$token" ]]; then
        case $state in
            running) exit 0 ;;
            failed) wait "$helper"; fail "$rest" ;;
        esac
    fi
    sleep 0.2
done
wait "$helper"
rc=$?
read -r tok state rest < <(helper_status 2>/dev/null)
[[ $tok == "$token" && $state == failed ]] && fail "$rest"
case $rc in
    126) fail "Administrator approval was cancelled, so the hotspot was not started." ;;
    127) fail "Administrator approval was refused, or no authentication agent is running." ;;
esac
fail "The hotspot helper stopped unexpectedly: $(tail -n1 "$log")"

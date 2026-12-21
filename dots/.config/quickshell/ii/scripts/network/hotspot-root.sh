#!/usr/bin/env bash
# Root half of the concurrent hotspot, run through pkexec by hotspot.sh.
#
# NetworkManager hands every Wi-Fi interface to wpa_supplicant, which puts it
# in station mode before bringing it up. Radios that allow only one station
# interface (every iwlwifi card) refuse that with EBUSY, so an access point
# beside a client connection has to be an interface NetworkManager leaves
# alone, served by hostapd, with dnsmasq and a NAT table around it.
#
#   hotspot-root.sh run <token> <parent> <channel> <g|a>   (config on stdin)
#   hotspot-root.sh cleanup
#
# The process lives as long as the hotspot. Writing a line to the control FIFO
# stops it; so does hostapd or dnsmasq exiting.
set -u
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ap=ii-hotspot-ap
dir=/run/ii-hotspot
nm_conf=/run/NetworkManager/conf.d/90-ii-hotspot.conf
table=ii_hotspot

((EUID == 0)) || { echo "hotspot-root.sh must run as root" >&2; exit 1; }
mkdir -p -m 755 "$dir" || exit 1
exec 8>"$dir/lock"
flock -n 8 || { echo "Another hotspot is already running." >&2; exit 1; }

token=""
status() {
    printf '%s %s\n' "$token" "$*" > "$dir/status.tmp" && mv -f "$dir/status.tmp" "$dir/status"
}

remove_iface() {
    [[ -e /sys/class/net/$ap ]] && iw dev "$ap" del 2>/dev/null
    rm -f "$nm_conf"
    nmcli general reload conf >/dev/null 2>&1
}

remove_nat() {
    if [[ -s $dir/rule ]]; then
        read -r -a rule < "$dir/rule"
        ip -4 rule del "${rule[@]}" 2>/dev/null
        rm -f "$dir/rule"
    fi
    if command -v nft >/dev/null; then
        nft delete table inet "$table" 2>/dev/null
    fi
    if [[ -s $dir/iptables ]]; then
        while read -r -a rule; do
            iptables "${rule[@]/#-[AI]/-D}" 2>/dev/null
        done < "$dir/iptables"
        rm -f "$dir/iptables"
    fi
    if [[ -s $dir/firewalld ]]; then
        firewall-cmd -q --zone="$(cat "$dir/firewalld")" --remove-interface="$ap" 2>/dev/null
        rm -f "$dir/firewalld"
    fi
    if [[ -s $dir/ip_forward ]]; then
        cat "$dir/ip_forward" > /proc/sys/net/ipv4/ip_forward
        rm -f "$dir/ip_forward"
    fi
}

if [[ ${1:-} == cleanup ]]; then
    remove_nat
    remove_iface
    rm -f "$dir/control" "$dir/hostapd.conf" "$dir/status"
    exit 0
fi

[[ ${1:-} == run && $# == 5 ]] || { echo "usage: hotspot-root.sh run <token> <parent> <channel> <g|a>" >&2; exit 2; }
token=$2 parent=$3 channel=$4 hw=$5
user=${PKEXEC_UID:-}

fail() {
    status "failed $*"
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

[[ $token =~ ^[[:xdigit:]]{32}$ ]] || exit 2
[[ $parent =~ ^[[:alnum:]_.-]{1,15}$ && $parent != "$ap" ]] || fail "Invalid Wi-Fi adapter name."
[[ $channel =~ ^[0-9]{1,3}$ ]] || fail "Invalid channel."
[[ $hw == g || $hw == a ]] || fail "Invalid band."
[[ $user =~ ^[0-9]+$ ]] || fail "Run this through pkexec."

# Config arrives on stdin so the passphrase never shows up in the process list.
IFS= read -r ssid_hex; IFS= read -r security; IFS= read -r hidden; IFS= read -r secret
[[ $ssid_hex =~ ^([[:xdigit:]]{2}){1,32}$ ]] || fail "The hotspot name must be 1 to 32 bytes."
case $security in
    open) ;;
    wpa-psk|sae)
        [[ ${#secret} -ge 8 && ${#secret} -le 63 && $secret != *[$'\n\r']* ]] ||
            fail "The hotspot password must be 8 to 63 characters."
        ;;
    *) fail "Unsupported security mode: $security." ;;
esac

children=()
teardown() {
    local rc=$?
    trap - EXIT INT TERM HUP
    ((${#children[@]})) && kill "${children[@]}" 2>/dev/null && wait "${children[@]}" 2>/dev/null
    remove_nat
    remove_iface
    rm -f "$dir/control" "$dir/hostapd.conf"
    ((rc == 0)) && status "stopped"
    exit "$rc"
}
trap teardown EXIT
trap 'exit 0' INT TERM HUP

# Keep NetworkManager (and so wpa_supplicant) off the interface before it exists.
mkdir -p /run/NetworkManager/conf.d
printf '[keyfile]\nunmanaged-devices=interface-name:%s\n' "$ap" > "$nm_conf"
nmcli general reload conf >/dev/null 2>&1

[[ -e /sys/class/net/$ap ]] && iw dev "$ap" del 2>/dev/null
random=$(< /proc/sys/kernel/random/uuid)
mac="02:${random:0:2}:${random:2:2}:${random:4:2}:${random:6:2}:${random:9:2}"
iw dev "$parent" interface add "$ap" type __ap addr "$mac" 2>"$dir/iw.err" ||
    fail "The Wi-Fi driver refused a second interface: $(tail -n1 "$dir/iw.err")"
nmcli device set "$ap" managed no >/dev/null 2>&1

# A /24 nobody on this machine already routes, in any table (VPNs and policy
# routing keep theirs outside main).
subnet=""
for third in 12 13 14 15 42 43 44; do
    if ! ip -4 route show table all | grep -qE "(^| )192\.168\.$third\.[0-9]+(/| |$)"; then
        subnet=192.168.$third
        break
    fi
done
[[ -n $subnet ]] || fail "No free private subnet is left for the hotspot."
gateway=$subnet.1
ip addr add "$gateway/24" dev "$ap" || fail "Could not give the hotspot interface an address."

# Policy routing (a VPN, or a rule like "from 192.168.12.0/24 lookup 100") can
# send what this machine says to its clients -- DHCP and DNS replies from
# dnsmasq, ICMP -- to a table whose only route is the upstream default, and
# the clients lose name resolution. Traffic to the hotspot subnet always looks
# up main, which holds the interface's connected route, ahead of every other
# rule but the local table.
first=$(ip -4 rule show | awk -F: '$1 > 0 {print $1 + 0; exit}')
priority=$(( ${first:-32766} > 100 ? 100 : ${first:-32766} - 1 ))
((priority >= 1)) || priority=1
rule=(to "$subnet.0/24" lookup main priority "$priority")
ip -4 rule add "${rule[@]}" || fail "Could not add the hotspot's routing rule."
printf '%s\n' "${rule[*]}" > "$dir/rule"

umask 077
{
    printf 'interface=%s\ndriver=nl80211\nssid2=%s\nhw_mode=%s\nchannel=%s\n' "$ap" "$ssid_hex" "$hw" "$channel"
    printf 'ieee80211n=1\nwmm_enabled=1\nauth_algs=1\n'
    [[ $hidden == yes ]] && printf 'ignore_broadcast_ssid=1\n'
    case $security in
        wpa-psk) printf 'wpa=2\nwpa_key_mgmt=WPA-PSK\nrsn_pairwise=CCMP\nwpa_passphrase=%s\n' "$secret" ;;
        sae) printf 'wpa=2\nwpa_key_mgmt=SAE\nrsn_pairwise=CCMP\nieee80211w=2\nsae_password=%s\n' "$secret" ;;
    esac
} > "$dir/hostapd.conf"
umask 022
unset secret

hostapd "$dir/hostapd.conf" > "$dir/hostapd.log" 2>&1 &
children+=($!)
for ((i = 0; i < 100; i++)); do
    grep -q 'AP-ENABLED' "$dir/hostapd.log" && break
    if ! kill -0 "${children[0]}" 2>/dev/null; then
        reason=$(grep -m1 -iE 'could not|failed|invalid|not allowed|no IR|DFS' "$dir/hostapd.log")
        fail "hostapd could not start the access point on channel $channel${reason:+ ($reason)}."
    fi
    sleep 0.1
done
grep -q 'AP-ENABLED' "$dir/hostapd.log" ||
    fail "The access point did not come up on channel $channel within 10 seconds."

dnsmasq --keep-in-foreground --conf-file=/dev/null --pid-file= --leasefile-ro \
    --interface="$ap" --bind-interfaces --except-interface=lo --listen-address="$gateway" \
    --dhcp-range="$subnet.10,$subnet.254,255.255.255.0,12h" --dhcp-authoritative \
    --dhcp-option=option:router,"$gateway" --dhcp-option=option:dns-server,"$gateway" \
    > "$dir/dnsmasq.log" 2>&1 &
children+=($!)
sleep 0.3
kill -0 "${children[1]}" 2>/dev/null ||
    fail "dnsmasq could not serve addresses: $(tail -n1 "$dir/dnsmasq.log")"

cat /proc/sys/net/ipv4/ip_forward > "$dir/ip_forward"
echo 1 > /proc/sys/net/ipv4/ip_forward
if command -v nft >/dev/null; then
    nft -f - <<EOF || fail "Could not install the hotspot's NAT rules."
table inet $table {
    chain forward {
        type filter hook forward priority filter - 1; policy accept;
        iifname "$ap" accept
        oifname "$ap" ct state established,related accept
    }
    chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        ip saddr $subnet.0/24 oifname != "$ap" masquerade
    }
}
EOF
else
    rules=("-t nat -A POSTROUTING -s $subnet.0/24 ! -o $ap -j MASQUERADE"
           "-I FORWARD -i $ap -j ACCEPT"
           "-I FORWARD -o $ap -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT")
    for rule in "${rules[@]}"; do
        read -r -a args <<< "$rule"
        iptables "${args[@]}" || fail "Could not install the hotspot's NAT rules."
        printf '%s\n' "$rule" >> "$dir/iptables"
    done
fi
# firewalld rejects forwarded traffic from interfaces outside its zones; the
# zone NetworkManager uses for shared connections accepts it.
if firewall-cmd -q --state 2>/dev/null; then
    zone=nm-shared
    firewall-cmd --get-zones 2>/dev/null | grep -qw nm-shared || zone=trusted
    firewall-cmd -q --zone="$zone" --add-interface="$ap" ||
        fail "firewalld refused the hotspot interface."
    printf '%s\n' "$zone" > "$dir/firewalld"
fi

rm -f "$dir/control"
mkfifo -m 600 "$dir/control" && chown "$user" "$dir/control" || fail "Could not create the control pipe."
( IFS= read -r _ <> "$dir/control" ) &
reader=$!
children+=("$reader")

band=$([[ $hw == a ]] && echo a || echo bg)
status "running $ap $band $channel $gateway"
wait -n "${children[@]}"
if kill -0 "$reader" 2>/dev/null; then
    reason=$(tail -n1 "$dir/hostapd.log")
    fail "The access point stopped on its own${reason:+ ($reason)}."
fi
exit 0

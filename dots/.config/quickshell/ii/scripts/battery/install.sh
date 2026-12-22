#!/bin/sh
# Installs ii-charge system-wide. Run as root (the Settings page runs it through pkexec).
#   install.sh            install / update
#   install.sh --remove   lift the limit and uninstall
set -e
HERE=$(dirname "$(readlink -f "$0")")

if [ "$1" = "--remove" ]; then
    /usr/local/bin/ii-charge set '{"enabled":false}' 2>/dev/null || true
    systemctl disable ii-charge.service 2>/dev/null || true
    rm -f /usr/local/bin/ii-charge /etc/systemd/system/ii-charge.service \
          /etc/udev/rules.d/90-ii-charge.rules /usr/share/polkit-1/actions/org.ii.charge.policy
    rm -rf /etc/ii-charge /run/ii-charge
    systemctl daemon-reload
    udevadm control --reload
    echo "ii-charge removed"
    exit 0
fi

install -Dm755 "$HERE/ii-charge" /usr/local/bin/ii-charge
install -Dm644 "$HERE/ii-charge.service" /etc/systemd/system/ii-charge.service
install -Dm644 "$HERE/90-ii-charge.rules" /etc/udev/rules.d/90-ii-charge.rules
install -Dm644 "$HERE/org.ii.charge.policy" /usr/share/polkit-1/actions/org.ii.charge.policy
systemctl daemon-reload
systemctl enable ii-charge.service
udevadm control --reload
echo "ii-charge installed"

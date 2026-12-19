pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * ii link over a USB cable (PROTOCOL.md "USB"). With the phone plugged in and USB
 * debugging allowed for this PC, `adb reverse tcp:<port>` makes 127.0.0.1:<port> on the
 * phone this PC's helper, so the link works with no network at all. A broadcast to the
 * app (`dev.ii.tools.USB_LINK`) then makes it connect at once.
 *
 * Costs nothing unless the helper runs and Settings → ii tools → USB cable is on: one
 * `udevadm monitor`, blocked on its netlink socket, says when a USB device comes or goes.
 * adb is touched only when a device shows the ADB interface (class ff/42/01) in sysfs,
 * so plugging a mouse never starts the adb server.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.iiTools?.usb?.enable ?? true
    readonly property bool active: root.enabled && IiLinkService.running
    readonly property int port: IiLinkService.port

    /// Phones with the reverse in place: [{serial, model, port}]; `model` as adb lists it.
    property var devices: []
    /// "" (nothing plugged), "noAdb", "unauthorized", "noApp", "ready".
    property string state: ""
    readonly property bool ready: root.devices.length > 0

    property bool _again: false

    onActiveChanged: root.active ? root.scan() : root._clear()
    onPortChanged: {
        if (!root.active)
            return;
        root._clear();
        root.scan();
    }

    /// Look at the USB devices again (soon: a plug fires a burst of events).
    function scan(): void {
        if (root.active)
            debounce.restart();
    }

    /// The adb serial of the connected phone [dev] (its model, or the only phone on USB).
    function serialFor(dev: string): string {
        // adb writes the model with `_` where Build.MODEL has spaces or dashes.
        const norm = m => String(m ?? "").replace(/[^A-Za-z0-9]/g, "").toLowerCase();
        const model = norm(IiLinkService.connections[dev]?.model);
        const byModel = root.devices.find(d => model !== "" && norm(d.model) === model);
        if (byModel)
            return byModel.serial;
        return root.devices.length === 1 ? root.devices[0].serial : "";
    }

    function _clear(): void {
        for (const d of root.devices)
            Quickshell.execDetached(["adb", "-s", d.serial, "reverse", "--remove", `tcp:${d.port}`]);
        root.devices = [];
        root.state = "";
        track.running = false;
    }

    Timer {
        id: debounce
        interval: 800
        onTriggered: {
            if (!root.active)
                return;
            if (scanProc.running) {
                root._again = true;
                return;
            }
            scanProc.port = root.port;
            scanProc.running = true;
        }
    }

    Process {
        id: monitor
        running: root.active
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=usb"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("UDEV"))
                    root.scan();
            }
        }
    }

    // Waits (blocked, up to 2 min) for the user to allow debugging for this PC, then sets
    // the reverse on every USB phone with the app. Lines: `ready <serial> <model>`,
    // `unauthorized <serial>`, `noapp <serial>`, `state noAdb|none`.
    Process {
        id: scanProc
        property int port: 0
        command: ["bash", "-c",
            "command -v adb >/dev/null 2>&1 || { echo 'state noAdb'; exit 0; }; " +
            "found=; for d in /sys/bus/usb/devices/*:*; do " +
            "  [ \"$(cat \"$d/bInterfaceClass\" \"$d/bInterfaceSubClass\" \"$d/bInterfaceProtocol\" 2>/dev/null | tr -d '\\n')\" = ff4201 ] && { found=1; break; }; " +
            "done; " +
            "[ -n \"$found\" ] || { echo 'state none'; exit 0; }; " +
            "timeout 120 adb wait-for-usb-device >/dev/null 2>&1; " +
            "list=$(timeout 5 adb devices -l) || exit 1; " +
            "printf '%s\\n' \"$list\" | awk '/ usb:/ && $2 == \"unauthorized\" { print \"unauthorized\", $1 }'; " +
            "printf '%s\\n' \"$list\" | awk '$2 == \"device\" && / usb:/ { m = \"-\"; for (i = 3; i <= NF; i++) if ($i ~ /^model:/) m = substr($i, 7); print $1, m }' | " +
            "while read -r serial model; do " +
            "  timeout 5 adb -s \"$serial\" shell pm path dev.ii.tools </dev/null 2>/dev/null | grep -q '^package:' || { echo \"noapp $serial\"; continue; }; " +
            "  timeout 5 adb -s \"$serial\" reverse \"tcp:$1\" \"tcp:$1\" </dev/null >/dev/null 2>&1 || continue; " +
            "  timeout 5 adb -s \"$serial\" shell am broadcast -f 0x20 -a dev.ii.tools.USB_LINK -n dev.ii.tools/.link.UsbNudge </dev/null >/dev/null 2>&1; " +
            "  echo \"ready $serial $model\"; " +
            "done",
            "ii-link-usb", String(scanProc.port)]
        stdout: StdioCollector {
            id: scanOut
        }
        onExited: code => {
            const lines = String(scanOut.text ?? "").split("\n").map(l => l.trim().split(/\s+/)).filter(f => f[0] !== "");
            const next = lines.filter(f => f[0] === "ready").map(f => ({ serial: f[1], model: f[2] === "-" ? "" : String(f[2] ?? ""), port: scanProc.port }));
            const has = kind => lines.some(f => f[0] === kind);
            root.devices = root.active ? next : [];
            track.running = root.ready;
            root.state = next.length > 0 ? "ready"
                : has("unauthorized") ? "unauthorized"
                : has("noapp") ? "noApp"
                : lines.some(f => f[0] === "state" && f[1] === "noAdb") ? "noAdb"
                : "";
            if (root._again) {
                root._again = false;
                root.scan();
            }
        }
    }

    // `adb kill-server` drops the reverse with no USB event; track-devices exits with the server.
    // It also lists a phone that came up after the scan (two phones after a server restart).
    Process {
        id: track
        command: ["adb", "track-devices", "-l"]
        stdout: SplitParser {
            onRead: line => {
                // `<serial> <state> usb:...`, the first line of each list prefixed with its hex length.
                const f = line.trim().split(/\s+/);
                if (f[1] === "device" && line.includes(" usb:") && !root.devices.some(d => f[0].endsWith(d.serial)))
                    root.scan();
            }
        }
        onExited: {
            if (root.ready)
                root.scan();
        }
    }

    IpcHandler {
        target: "iiLinkUsb"

        /// {"enabled", "active", "state", "devices"}
        function status(): string {
            return JSON.stringify({ enabled: root.enabled, active: root.active, state: root.state, devices: root.devices });
        }
        function rescan(): string {
            root.scan();
            return root.active ? "ok" : "inactive";
        }
    }
}

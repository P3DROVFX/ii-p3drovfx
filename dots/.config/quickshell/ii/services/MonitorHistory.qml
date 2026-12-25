pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Keeps the history of the System Monitor app while the app is closed: `sysmon record` writes one
 * line of readings a minute, which its 1 h and 24 h charts read. With the app open its own helper
 * writes instead (a file lock decides), so both can run. The same process follows the batteries of
 * Bluetooth accessories: how long a charge lasts and how much of it was spent playing.
 *
 * It also passes on the helper's warning when the processor stays at its limit, if the app's
 * "Warn when it is heavy" setting is on.
 */
Singleton {
    id: root

    readonly property string helper: Quickshell.shellPath("scripts/sysmon/run.sh")
    readonly property bool enabled: Config.ready && (Config.options?.monitorApp?.enable ?? true) && (Config.options?.monitorApp?.history ?? true) && Quickshell.env("II_SANDBOX") !== "1"
    property int _failures: 0

    onEnabledChanged: {
        root._failures = 0;
        retry.stop();
        recorder.running = root.enabled;
    }

    Process {
        id: recorder
        command: ["bash", root.helper, root._failures === 0 ? "auto" : "run", "record"]
        running: root.enabled
        stdout: SplitParser {
            onRead: line => {
                try {
                    const message = JSON.parse(line);
                    if (message.type === "alert")
                        root._warn(message);
                } catch (error) {
                    console.warn("[MonitorHistory] Unreadable line:", error);
                }
            }
        }
        onExited: {
            if (!root.enabled)
                return;
            // Never download in a retry loop. A repair in the app also restores recording.
            root._failures++;
            retry.restart();
        }
    }

    Timer {
        id: retry
        interval: root._failures > 3 ? 600000 : 60000
        onTriggered: recorder.running = root.enabled
    }

    FileView {
        id: appSettings
        path: `${FileUtils.trimFileProtocol(Directories.state)}/user/apps/monitor.json`
        blockLoading: true
        printErrors: false
    }

    function _warn(message): void {
        appSettings.reload();
        try {
            if (JSON.parse(appSettings.text() || "{}").alert === false)
                return;
        } catch (error) {}
        Quickshell.execDetached(["notify-send", Translation.tr("The processor is at %1%").arg(Math.round(message.value)),
            message.who ? Translation.tr("%1 is using the most").arg(message.who) : "", "-a", Translation.tr("System Monitor"), "-i", "ii-monitor"]);
    }
}

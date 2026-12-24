pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions

Singleton {
    id: root

    property var current: null
    property string message: ""
    readonly property bool busy: helper.running
    readonly property bool ready: current !== null

    function duration(seconds) {
        if (seconds <= 0)
            return Translation.tr("Never");
        const rest = seconds % 60;
        const minutes = Math.floor(seconds / 60);
        if (!minutes)
            return Translation.tr("%1 s").arg(rest);
        return Idle.formatMinutes(minutes) + (rest ? " " + Translation.tr("%1 s").arg(rest) : "");
    }

    function run(request = null) {
        if (busy)
            return;
        message = "";
        const args = ["python3", "-I", FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/hyprland/idle_timeouts.py"))];
        if (request)
            args.push(JSON.stringify(request));
        helper.command = args;
        helper.running = true;
    }

    Process {
        id: helper
        stdout: StdioCollector {
            onStreamFinished: {
                let data;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    data = {error: "file"};
                }
                if (data.error === "changed")
                    root.message = Translation.tr("The file changed elsewhere. Reload before editing.");
                else if (data.error === "unsupported")
                    root.message = Translation.tr("Hypridle needs one recognizable lock rule and one suspend rule.");
                else if (data.error)
                    root.message = Translation.tr("Could not read or write hypridle.conf.");
                else {
                    root.current = data;
                    if (data.applied === false)
                        root.message = Translation.tr("Saved. Restart Hypridle to use the new times.");
                }
            }
        }
    }
}

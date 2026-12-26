import QtQuick
import Quickshell.Io
import qs.services
import "logic/AudioOutputs.js" as Outputs

/** The outputs worth offering, as the shell's own mixer shows them. Asks the system once per use. */
Item {
    id: root

    property var engine: null
    property bool active: true

    property var _sinks: []
    readonly property var outputs: {
        const auto = {
            name: "auto",
            label: Translation.tr("Automatic"),
            detail: Outputs.defaultLabel(root._sinks),
            icon: "auto_awesome"
        };
        const current = String(root.engine?.audioDevice || "auto");
        return [auto].concat(Outputs.list(root.engine?.audioDevices, root._sinks, current));
    }

    visible: false

    function refresh(): void {
        if (!root.active)
            return;
        if (typeof root.engine?.refreshAudioDevices === "function")
            root.engine.refreshAudioDevices();
        sinksProc.running = true;
    }

    function labelFor(deviceName: string): string {
        if (!deviceName || deviceName === "auto")
            return Translation.tr("Automatic");
        return Outputs.labelFor(root._sinks, deviceName);
    }

    Component.onCompleted: root.refresh()
    onActiveChanged: root.refresh()
    onEngineChanged: root.refresh()

    Process {
        id: sinksProc
        command: ["python3", VideoStore.libraryScriptPath, "audio-outputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._sinks = JSON.parse(this.text);
                } catch (e) {
                    root._sinks = [];
                }
            }
        }
    }
}

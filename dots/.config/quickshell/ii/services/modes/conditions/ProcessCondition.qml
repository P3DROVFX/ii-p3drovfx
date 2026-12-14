import QtQuick
import Quickshell.Io
import "../ModeSchema.js" as ModeSchema
import ".."

/**
 * A process whose name (/proc/<pid>/comm, cut to 15 characters by the
 * kernel) is exactly one of `names` is running: "claude" catches Claude
 * Code in any terminal, which a window class cannot. There is no process
 * start event without root, so pgrep polls — every 5 s, and only while the
 * owner can start on its own.
 */
ModeCondition {
    id: root
    readonly property var names: ModeSchema.stringList(root.params?.names)
    property string found: ""

    satisfied: root.found.length > 0
    reason: root.found

    property Process probe: Process {
        // pgrep's pattern is a regex anchored by -x; names are literal.
        command: ["pgrep", "-x", "-l", root.names.map(n => n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")]
        stdout: StdioCollector {
            // "<pid> <name>" per match; nothing (exit 1) when none runs.
            onStreamFinished: root.found = text.split("\n")[0].split(" ")[1] ?? ""
        }
    }

    property Timer poll: Timer {
        interval: 5000
        repeat: true
        triggeredOnStart: true
        running: root.armed && root.names.length > 0
        onTriggered: root.probe.running = true
    }
}

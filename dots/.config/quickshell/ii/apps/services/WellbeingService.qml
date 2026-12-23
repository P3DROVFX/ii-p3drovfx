pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The shell's wellbeing numbers (screen time, limits, breaks, water, bedtime
 * nights, vitals) for standalone apps: one JSON snapshot over IPC, refreshed
 * once a minute and only while something on screen watches it.
 */
Singleton {
    id: root

    property int watchers: 0
    property var snapshot: ({})
    property bool loaded: false
    // The shell answered: without it there is nothing to show.
    property bool available: false

    readonly property var screen: root.snapshot.screen ?? null
    readonly property var pause: root.snapshot.pause ?? null
    readonly property var water: root.snapshot.water ?? null
    readonly property var nights: root.snapshot.nights ?? []
    readonly property var vitals: root.snapshot.vitals ?? null

    function watch(on: bool): void {
        root.watchers = Math.max(0, root.watchers + (on ? 1 : -1));
    }

    function refresh(): void {
        if (!reader.running)
            reader.running = true;
    }

    function drink(delta: int): void {
        if (root.water)
            root.snapshot = Object.assign({}, root.snapshot, { water: Object.assign({}, root.water, { glasses: Math.max(0, root.water.glasses + delta) }) });
        root._call(["drink", String(delta)]);
    }

    function takeBreak(): void {
        if (root.pause)
            root.snapshot = Object.assign({}, root.snapshot, { pause: Object.assign({}, root.pause, { minutes: 0 }) });
        root._call(["takeBreak"]);
    }

    function openUsage(tab: string): void {
        root._call(["openUsage", tab]);
    }

    function _call(args): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "wellbeing"].concat(args));
        settle.restart();
    }

    Timer {
        id: settle
        interval: 700
        onTriggered: root.refresh()
    }

    // The shell loads the past days when first asked: ask again shortly after.
    Timer {
        id: second
        interval: 2500
        onTriggered: root.refresh()
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.watchers > 0
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: reader
        command: ["qs", "-c", "ii", "ipc", "call", "wellbeing", "snapshot"]
        stdout: StdioCollector {
            onStreamFinished: {
                let next = null;
                try {
                    next = JSON.parse(this.text);
                } catch (e) {
                    // No shell, or one without this IPC: it prints an error instead.
                }
                root.available = next !== null;
                if (next) {
                    root.snapshot = next;
                    if (!root.loaded)
                        second.start();
                }
                root.loaded = true;
            }
        }
    }
}

pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The app's side of the shell's socket (services/PhoneAppLink.qml): what the shell knows of the
 * phone, one property per topic, and the way to ask it for something.
 *
 * A topic only travels while something on screen follows it (components/Follow.qml), so a page
 * nobody looks at costs neither process anything. Without the shell every topic keeps its empty
 * value and `online` is false.
 */
Singleton {
    id: root

    /// A JSON file with topics, for pictures and tests: no socket, nothing is sent.
    readonly property string fixture: Quickshell.env("II_TOOLS_FIXTURE") ?? ""
    readonly property bool online: root.fixture !== "" || socket.connected
    /// The first attempt has ended: before that, "no shell" would only be a flash.
    property bool settled: root.fixture !== ""
    /// Topics that arrived at least once.
    property var loaded: ({})

    property var device: ({ service: "iiTools", backend: "ii tools", isIi: true, active: null, others: [], recent: [], requests: [], adb: "", ringing: false })
    property var notifs: ({ groups: [], lives: [] })
    property var call: ({ state: "idle" })
    property var mirror: ({ available: true, missing: [], window: "idle", embed: "idle", error: "", since: 0, aspect: 0.45, recording: false })
    property var apps: ({ supported: true, version: "", loading: false, list: [], running: [] })
    property var camera: ({ backend: "ii", state: "idle", available: true, missing: [], error: "", since: 0, lenses: [] })
    property var mic: ({ backend: "ii", state: "idle", available: true, missing: [], error: "", since: 0, gain: 100 })
    property var level: ({ peak: 0 })
    property var gallery: ({ state: "ready", loading: true, albums: [], items: [], total: -1, album: "", thumbs: "", files: false })
    property var files: ({ thumbs: [], full: {}, progress: {}, errors: {}, saved: [] })
    property var recents: ({ state: "", items: [], thumbs: "" })
    property var clip: ({ enabled: true, items: [] })
    property var transfers: ({ open: 0, items: [] })
    property var perf: ({ available: true, live: false, sample: null, ram: [] })
    property var contacts: ({ enabled: true, ready: false, list: [], favorites: [], hidden: 0 })
    property var link: ({ peers: [], pcs: [], pcFound: [], addresses: [], notifApps: [], web: { peers: [], devices: 0 }, build: {}, pairing: null })
    property var config: ({})

    signal toasted(string text, bool ok)

    // ── Following ───────────────────────────────────────────────────────

    property var _followers: ({}) // topic → how many
    function follow(topics: var, on: bool): void {
        for (const topic of topics)
            root._followers[topic] = Math.max(0, (root._followers[topic] ?? 0) + (on ? 1 : -1));
        // Later: a page change drops topics the next page asks for in the same breath.
        settle.restart();
    }
    property string _sent: ""
    Timer {
        id: settle
        interval: 0
        onTriggered: {
            const topics = Object.keys(root._followers).filter(t => root._followers[t] > 0).sort();
            const key = topics.join();
            if (!socket.connected || key === root._sent)
                return;
            root._sent = key;
            root._write({ sub: topics });
        }
    }

    // ── Asking ──────────────────────────────────────────────────────────

    /// Runs one of PhoneAppBridge's commands. Without the shell it says so instead of doing nothing.
    function ask(command: string, ...args): void {
        if (root.fixture !== "") {
            console.info("[fixture]", command, JSON.stringify(args));
            return;
        }
        if (!socket.connected)
            root.toasted(ToolsFormat.noShell, false);
        else
            root._write({ call: command, args: args });
    }
    /// An option of the shell, by its path in config.json.
    function option(path: string, fallback: var): var {
        return root.config[path] ?? fallback;
    }
    function setOption(path: string, value: var): void {
        const next = Object.assign({}, root.config);
        next[path] = value;
        root.config = next; // shown at once; the shell's answer follows
        if (root.fixture !== "")
            return;
        if (socket.connected)
            root._write({ set: { [path]: value } });
        else
            root.toasted(ToolsFormat.noShell, false);
    }

    function _write(message: var): void {
        socket.write(JSON.stringify(message) + "\n");
        socket.flush();
    }
    function _take(message: var): void {
        if (message.topic) {
            if (root[message.topic] === undefined || message.data === null)
                return;
            root[message.topic] = message.data;
            if (!root.loaded[message.topic])
                root.loaded = Object.assign({ [message.topic]: true }, root.loaded);
        } else if (message.toast) {
            root.toasted(message.toast, message.ok !== false);
        }
    }

    // ── The socket ──────────────────────────────────────────────────────

    Socket {
        id: socket
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/ii-tools-app.sock`
        connected: false
        parser: SplitParser {
            onRead: line => {
                try {
                    root._take(JSON.parse(line));
                } catch (e) {
                    console.warn("[PhoneLink] unreadable line from the shell:", e);
                }
            }
        }
        onConnectedChanged: {
            root._sent = "";
            if (socket.connected) {
                root.settled = true;
                settle.restart();
            }
        }
    }
    Timer { // the shell may start, or reload, after the app
        interval: 1500
        repeat: true
        triggeredOnStart: true
        running: root.fixture === "" && !socket.connected
        property int tries: 0
        onTriggered: {
            if (tries++ > 0)
                root.settled = true;
            socket.connected = true;
        }
    }

    FileView {
        id: file
        path: root.fixture
        blockLoading: true
        onLoaded: root._takeFixture()
    }
    function _takeFixture(): void {
        const topics = JSON.parse(file.text());
        for (const topic of Object.keys(topics))
            root._take({ topic: topic, data: topics[topic] });
    }
    Component.onCompleted: if (root.fixture !== "") file.text()
}

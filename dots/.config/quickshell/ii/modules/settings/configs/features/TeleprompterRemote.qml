pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.services

// Mirror the shell's session. Only the island measures and advances the script.
PreviewPrompter {
    id: remote

    property bool active: false
    property bool statusOnly: false
    readonly property bool connected: link.connected && remote.active
    running: false
    text: ""
    phase: "idle"

    function send(message) {
        if (!remote.active || !remote.link.connected)
            return;
        link.write(JSON.stringify(message) + "\n");
        link.flush();
    }

    function start(script) { remote.send({op: "start", text: script}); }
    function stop() { remote.send({op: "stop"}); }
    function togglePause() { remote.send({op: "togglePause"}); }
    function restart() { remote.send({op: "restart"}); }
    function nudge(delta) { remote.send({op: "nudge", delta: delta}); }
    function reportLayout(contentHeight, viewportHeight) {}

    property Socket link: Socket {
        path: Teleprompter.settingsSocket
        onConnectedChanged: {
            if (connected)
                remote.send({op: "watch", statusOnly: remote.statusOnly});
            else {
                remote.running = false;
                remote.text = "";
            }
        }
        parser: SplitParser {
            onRead: line => {
                let state;
                try { state = JSON.parse(line); } catch (e) { return; }
                remote.running = state.running;
                if (remote.statusOnly)
                    return;
                if (state.text !== undefined)
                    remote.text = state.text;
                remote.phase = state.phase;
                remote.paused = state.paused;
                remote.countdownLeft = state.countdownLeft;
                remote.contentHeight = state.contentHeight;
                remote.viewportHeight = state.viewportHeight;
                remote.scrollY = state.scrollY;
            }
        }
    }

    // Config can reach Settings before the shell loads its optional source.
    property Timer reconnect: Timer {
        running: remote.active && !remote.connected && remote.link.path !== ""
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: remote.link.connected = true
    }
    onActiveChanged: if (!remote.active && remote.link) remote.link.connected = false
}

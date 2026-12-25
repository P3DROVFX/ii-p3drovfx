//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import qs.modules.common.video

ShellRoot {
    id: root
    readonly property string mediaFile: Quickshell.env("VIDEO_TEST_FILE")
    readonly property string backendMode: Quickshell.env("VIDEO_TEST_BACKEND") || "qt"
    property bool finished: false
    property bool gotLoaded: false
    property bool gotSeeked: false
    property string errorMsg: ""

    function finish(ok, detail) {
        if (root.finished)
            return;
        root.finished = true;
        console.warn((ok ? "PASS " : "FAIL ") + root.backendMode + ": " + detail);
        Qt.exit(ok ? 0 : 1);
    }

    FloatingWindow {
        implicitWidth: 320
        implicitHeight: 180
        visible: true
        title: "ii Video behaviour test"

        VideoPlayer {
            id: player
            anchors.fill: parent
            preferredBackend: root.backendMode
            active: true
            settings: ({
                muted: true,
                volume: 0,
                paused: false,
                positionInterval: 50,
                source: root.mediaFile
            })
        }
    }

    Connections {
        target: player.engine
        ignoreUnknownSignals: true
        function onLoaded() {
            const e = player.engine;
            if (!e)
                return;
            root.gotLoaded = true;
            if (e.duration > 0) {
                e.seek(0.8);
                root.gotSeeked = true;
            }
            checkTimer.restart();
        }
        function onDurationChanged() {
            const e = player.engine;
            if (root.gotLoaded && !root.gotSeeked && e && e.duration > 0) {
                e.seek(0.8);
                root.gotSeeked = true;
                checkTimer.restart();
            }
        }
        function onErrorOccurred(msg) {
            root.errorMsg = msg;
            root.finish(false, "errorOccurred: " + msg);
        }
    }

    Timer {
        id: checkTimer
        interval: 600
        onTriggered: {
            const e = player.engine;
            if (!e) {
                root.finish(false, "engine destroyed");
                return;
            }
            if (!root.gotSeeked && e.duration > 0) {
                e.seek(0.8);
                root.gotSeeked = true;
            }
            if (e.duration <= 0) {
                root.finish(false, "duration <= 0 after loaded (backend=" + e.backendName + ")");
                return;
            }
            if (e.backendName !== (root.backendMode === "qt" ? "QtMultimedia" : "libmpv") && root.backendMode === "qt") {
                root.finish(false, "unexpected backend: " + e.backendName);
                return;
            }
            const info = e.mediaInfo();
            const summary = "backend=" + e.backendName
                + " dur=" + e.duration.toFixed(2)
                + " pos=" + e.position.toFixed(2)
                + " size=" + e.videoWidth + "x" + e.videoHeight
                + " fallback=" + (player.fallbackReason || "none")
                + " infoKeys=" + Object.keys(info).length;
            player.active = false;
            Qt.callLater(() => {
                if (player.engine !== null) {
                    root.finish(false, "engine not destroyed when active=false");
                    return;
                }
                root.finish(root.gotLoaded && root.gotSeeked, summary);
            });
        }
    }

    Timer {
        interval: 15000
        running: true
        onTriggered: root.finish(false, "timeout loaded=" + root.gotLoaded + " err=" + root.errorMsg)
    }
}

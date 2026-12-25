pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets
import qs.services

Item {
    id: root

    property bool active: true
    property string preferredBackend: "auto" // "auto" | "qt"
    property var settings: ({})

    readonly property var engine: engineLoader.item
    readonly property string fallbackReason: root._fallbackReason
    readonly property var caps: engineLoader.item?.caps ?? root._emptyCaps
    readonly property bool _wantsAuto: root.preferredBackend !== "qt"
    readonly property bool _waitingForEngine: root.active && root._wantsAuto && !root._useQtFallback && !root._latchedQt
        && (VideoEngineSetup.state === "unknown" || VideoEngineSetup.state === "checking" || VideoEngineSetup.state === "installing")
    readonly property bool preparing: root._waitingForEngine && root._showPreparing

    signal engineReady()

    // Retained across fallback between engines
    property string _carrySource: ""
    property real _carryStartAt: 0
    property bool _carryPaused: false
    property real _carryVolume: 100
    property bool _hasCarry: false
    property bool _useQtFallback: false
    property bool _latchedQt: false
    property bool _showPreparing: false
    property string _fallbackReason: ""

    readonly property var _emptyCaps: ({
        tracks: false,
        chapters: false,
        subtitleStyle: false,
        externalSubtitles: false,
        abLoop: false,
        frameStep: false,
        picture: false,
        zoom: false,
        deinterlace: false,
        audioDevices: false,
        audioDelay: false,
        normalize: false,
        boost: false,
        stats: false,
        hwdec: false,
        network: false
    })

    // Qt 6.11 caches a failed `import MpvPlayer`, not a missing directory before the first import.
    // Never resolve MpvEngine.qml until VideoEngineSetup.state is "ready".
    readonly property string _targetUrl: {
        if (!root.active)
            return "";
        if (!root._wantsAuto || root._useQtFallback || root._latchedQt)
            return Qt.resolvedUrl("QtEngine.qml");
        if (VideoEngineSetup.state === "ready")
            return Qt.resolvedUrl("MpvEngine.qml");
        if (VideoEngineSetup.state === "unavailable")
            return Qt.resolvedUrl("QtEngine.qml");
        return "";
    }

    function applySettings(map): void {
        if (!map)
            return;
        const e = engineLoader.item;
        if (!e)
            return;
        const keys = Object.keys(map);
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            if (k in e) {
                try {
                    e[k] = map[k];
                } catch (err) {
                }
            }
        }
    }

    function _triggerFallback(reason: string): void {
        if (root._useQtFallback || root.preferredBackend === "qt")
            return;
        const e = engineLoader.item;
        if (e) {
            root._carrySource = e.source || "";
            root._carryStartAt = e.position > 0 ? e.position : (e.startAt || 0);
            root._carryPaused = e.paused;
            root._carryVolume = e.volume;
            root._hasCarry = true;
        }
        root._fallbackReason = reason;
        root._useQtFallback = true;
    }

    function _kickSetup(): void {
        if (root.active && root._wantsAuto)
            VideoEngineSetup.ensure();
    }

    function _syncWaitTimers(): void {
        if (root._waitingForEngine) {
            if (!prepareDelayTimer.running && !root._showPreparing)
                prepareDelayTimer.start();
            if (!prepareTimeoutTimer.running)
                prepareTimeoutTimer.start();
        } else {
            prepareDelayTimer.stop();
            prepareTimeoutTimer.stop();
            root._showPreparing = false;
        }
    }

    onSettingsChanged: root.applySettings(root.settings)

    onPreferredBackendChanged: {
        if (root.preferredBackend === "auto") {
            root._useQtFallback = false;
            root._latchedQt = false;
            root._fallbackReason = "";
            root._kickSetup();
        }
        root._syncWaitTimers();
    }

    onActiveChanged: {
        if (!root.active) {
            root._hasCarry = false;
            root._latchedQt = false;
        } else {
            root._kickSetup();
        }
        root._syncWaitTimers();
    }

    on_WaitingForEngineChanged: root._syncWaitTimers()

    Component.onCompleted: {
        root._kickSetup();
        root._syncWaitTimers();
    }

    Timer {
        id: prepareDelayTimer
        interval: 400
        repeat: false
        onTriggered: {
            if (root._waitingForEngine)
                root._showPreparing = true;
        }
    }

    Timer {
        id: prepareTimeoutTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (root._waitingForEngine) {
                root._latchedQt = true;
                root._fallbackReason = "timeout";
            }
        }
    }

    Loader {
        id: engineLoader
        anchors.fill: parent
        active: root.active && root._targetUrl.length > 0
        source: root._targetUrl

        onStatusChanged: {
            if (status === Loader.Error && !root._useQtFallback && root._wantsAuto) {
                // Later: this runs while _targetUrl is still being evaluated, and changing what it
                // depends on here is a binding loop, after which it no longer updates.
                Qt.callLater(() => {
                    if (engineLoader.status === Loader.Error && !root._useQtFallback)
                        root._triggerFallback("libmpv plugin unavailable");
                });
            }
        }

        onLoaded: {
            const e = engineLoader.item;
            if (!e)
                return;
            if (e.backendName === "libmpv")
                VideoEngineSetup.markPluginLoaded();
            root.applySettings(root.settings);
            if (root._hasCarry) {
                e.volume = root._carryVolume;
                e.paused = root._carryPaused;
                e.startAt = root._carryStartAt;
                if (root._carrySource)
                    e.source = root._carrySource;
                root._hasCarry = false;
            }
            root.engineReady();
        }
    }

    Loader {
        active: root.preparing
        anchors.centerIn: parent
        sourceComponent: Rectangle {
            width: Math.max(168, prepCol.implicitWidth + 40)
            height: prepCol.implicitHeight + 32
            radius: VideoStyle.radiusLarge
            color: VideoStyle.colPill

            Column {
                id: prepCol
                anchors.centerIn: parent
                spacing: 12

                MaterialLoadingIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: 44
                    loading: true
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Translation.tr("Preparing the player…")
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colText
                }
            }
        }
    }

    Connections {
        target: engineLoader.item
        ignoreUnknownSignals: true
        function onFailedChanged() {
            if (engineLoader.item && engineLoader.item.failed && !root._useQtFallback && root._wantsAuto) {
                root._triggerFallback(engineLoader.item.errorString || "libmpv failed to initialize");
            }
        }
    }
}

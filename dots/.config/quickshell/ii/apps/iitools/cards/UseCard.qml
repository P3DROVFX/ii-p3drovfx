import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The phone as this PC's screen, camera and microphone: one panel each, with its own switch.
Item {
    id: root
    property int columns: 4
    property int rows: 3
    readonly property bool stacked: root.width <= 508
    readonly property bool snug: root.width <= 590
    readonly property bool tiny: root.width <= 300
    readonly property bool big: root.height > 320

    readonly property var camera: PhoneLink.camera
    readonly property var mic: PhoneLink.mic
    function phase(state: string): string {
        return state === "live" ? "live" : state === "idle" ? "idle" : "busy";
    }

    component Panel: Rectangle {
        id: panel
        property string name: ""
        property string what: ""
        property string state_: "idle"
        property color fill: MonitorStyle.sc
        property color on: MonitorStyle.onsc
        property var corners: [32, 32, 32, 32]
        property var line: clock => ""
        property double since: 0
        property bool lead: false
        readonly property bool live: panel.state_ === "live"
        readonly property color ink: panel.live ? MonitorStyle.onp : panel.on
        readonly property color back: panel.live ? MonitorStyle.p : panel.fill
        default property alias picture: art.data
        signal opened
        signal toggled

        color: panel.back
        clip: true
        topLeftRadius: panel.live && !root.stacked ? 32 : panel.corners[0]
        topRightRadius: panel.live && !root.stacked ? 32 : panel.corners[1]
        bottomRightRadius: panel.live && !root.stacked ? 32 : panel.corners[2]
        bottomLeftRadius: panel.live && !root.stacked ? 32 : panel.corners[3]
        Behavior on topLeftRadius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
        Behavior on topRightRadius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
        Behavior on bottomRightRadius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
        Behavior on bottomLeftRadius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
        Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }

        DynCard {
            anchors.fill: parent
            clickable: true
            base: "transparent"
            color: hovered ? MonitorStyle.alpha(panel.ink, 0.06) : "transparent"
            radii: [panel.topLeftRadius, panel.topRightRadius, panel.bottomRightRadius, panel.bottomLeftRadius]
            label: Translation.tr("Open %1").arg(panel.what)
            onClicked: panel.opened()
        }
        Item {
            id: art
            anchors.fill: parent
            SequentialAnimation on opacity {
                running: panel.state_ === "busy" && !MonitorStyle.still
                loops: Animation.Infinite
                NumberAnimation { to: 0.45; duration: 1100; easing.type: Easing.InOutQuad }
                NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutQuad }
                onRunningChanged: if (!running) art.opacity = 1
            }
        }
        DynCard {
            id: button
            readonly property real side: root.tiny ? 40 : root.stacked ? 46 : root.snug ? 44 : 52
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.stacked ? 12 : root.snug ? 14 : 16
            width: side
            height: side
            radii: panel.live ? 18 : side / 2
            clickable: true
            base: panel.ink
            color: panel.ink
            label: `${panel.state_ === "live" ? Translation.tr("Stop") : panel.state_ === "busy" ? Translation.tr("Cancel") : Translation.tr("Start")} ${panel.what}`
            onClicked: panel.toggled()
            MaterialSymbol {
                anchors.centerIn: parent
                text: panel.state_ === "live" ? "stop" : panel.state_ === "busy" ? "close" : "play_arrow"
                iconSize: button.side * 0.54
                fill: 1
                color: panel.back
            }
            Tip { text: button.label; shown: button.hovered }
        }
        Column {
            anchors {
                left: parent.left; right: button.left
                bottom: parent.bottom
                leftMargin: button.anchors.margins; rightMargin: 8; bottomMargin: button.anchors.margins
            }
            MText {
                width: parent.width
                text: panel.name
                size: root.big ? 25 : panel.lead && !root.stacked ? 23 : root.tiny ? 16 : 17.5
                leading: size * 1.24
                axes: MonitorStyle.axesWide
                color: panel.ink
            }
            Elapsed {
                width: parent.width
                since: panel.live ? panel.since : 0
                write: panel.line
                size: 13
                leading: 18
                wrapMode: Text.Wrap
                maximumLineCount: 2
                tabular: false
                color: MonitorStyle.alpha(panel.ink, 0.86)
            }
        }
    }

    readonly property real room: root.width - 8
    function grow(live: bool, lead: bool): real {
        return live ? 1.5 : lead ? 1.4 : 1;
    }
    readonly property var share: {
        const g = [root.grow(screen.live, true), root.grow(lens.live, false), root.grow(voice.live, false)];
        const sum = g[0] + g[1] + g[2];
        return g.map(v => v / sum * root.room);
    }
    component Spread: NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutBack; easing.overshoot: 0.8 }

    Panel {
        id: screen
        lead: true
        name: Translation.tr("Screen")
        what: Translation.tr("the screen")
        state_: ToolsStore.mirrorState
        fill: MonitorStyle.pc
        on: MonitorStyle.onpc
        corners: root.stacked ? [32, 32, 10, 10] : [32, 10, 10, 32]
        width: root.stacked ? root.width : root.share[0]
        height: root.stacked ? (root.height - 4) * 0.574 : root.height
        since: PhoneLink.mirror.since
        line: clock => !PhoneLink.mirror.available ? Translation.tr("scrcpy is not installed") : screen.live ? Translation.tr("On for %1").arg(clock) : screen.state_ === "busy" ? Translation.tr("Connecting…") : PhoneLink.device.adb ? Translation.tr("ADB ready") : Translation.tr("ADB not found yet")
        onOpened: ToolsStore.go("screen")
        onToggled: screen.state_ === "idle" ? ToolsStore.startMirror() : ToolsStore.stopMirror()
        Behavior on width { enabled: !MonitorStyle.still && !root.stacked; Spread {} }

        Rectangle { // a corner of the desktop, with the phone in it
            anchors.fill: parent
            anchors.margins: root.stacked ? 12 : 16
            anchors.bottomMargin: root.stacked ? 12 : 88
            radius: 19
            color: root.stacked ? "transparent" : MonitorStyle.alpha(screen.ink, 0.13)
            clip: true
            Column {
                visible: !root.stacked
                x: 14
                y: 14
                spacing: 7
                Repeater {
                    model: [86, 124, 58]
                    Rectangle { required property int modelData; width: modelData; height: 8; radius: 4; color: MonitorStyle.alpha(screen.ink, 0.28) }
                }
            }
            PhoneMockup {
                id: mini
                readonly property real maxW: root.stacked ? parent.width * 0.40 : parent.width * 0.46
                anchors.right: parent.right
                anchors.rightMargin: root.stacked ? 56 : 16
                y: 10
                height: Math.min(238, parent.height * 1.4)
                maxWidth: maxW
                width: Math.min(maxW, implicitWidth)
                mockupOnly: true
                shadow: false
                picture: ToolsStore.phone?.picture ?? ""
                device: ToolsStore.phoneKey
                MText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 26
                    text: Qt.formatTime(new Date(), "hh:mm")
                    size: 34
                    axes: MonitorStyle.axesDigits
                    color: "white"
                }
            }
        }
    }
    Panel {
        id: lens
        name: Translation.tr("Camera")
        what: Translation.tr("the camera")
        state_: root.phase(root.camera.state)
        fill: MonitorStyle.tc
        on: MonitorStyle.ontc
        corners: root.stacked ? [10, 10, 10, 32] : [10, 10, 10, 10]
        x: root.stacked ? 0 : screen.width + 4
        y: root.stacked ? screen.height + 4 : 0
        width: root.stacked ? (root.width - 4) / 2 : root.share[1]
        height: root.height - y
        since: root.camera.since
        line: clock => !root.camera.available ? Translation.tr("Packages missing") : lens.live ? Translation.tr("On for %1").arg(clock) : root.camera.state === "asking" ? Translation.tr("Confirm on the phone") : lens.state_ === "busy" ? Translation.tr("Connecting…") : root.camera.quality || Translation.tr("Ready")
        onOpened: ToolsStore.go("camera")
        onToggled: ToolsStore.toggleCamera()

        Item { // someone in the frame
            anchors.fill: parent
            anchors.margins: root.stacked ? 14 : 18
            anchors.bottomMargin: root.stacked ? 62 : 92
            clip: true
            opacity: 0.36
            Rectangle {
                id: head
                readonly property real s: Math.min(parent.height * 0.42, parent.width * 0.42)
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * 0.14
                width: s
                height: s
                radius: s / 2
                color: lens.ink
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: head.y + head.height + parent.height * 0.05
                width: head.s * 2
                height: parent.height
                radius: head.s * 0.7
                color: lens.ink
            }
        }
        Repeater {
            model: root.stacked ? 0 : 4
            Item { // a corner of the viewfinder
                required property int index
                readonly property bool far: index % 2 === 1
                readonly property bool low: index > 1
                x: far ? lens.width - 44 : 18
                y: low ? lens.height - 118 : 18
                width: 26
                height: 26
                clip: true
                opacity: 0.8
                Rectangle {
                    x: parent.far ? -34 : 0
                    y: parent.low ? -34 : 0
                    width: 60
                    height: 60
                    radius: 12
                    color: "transparent"
                    border.width: 3
                    border.color: lens.ink
                }
            }
        }
    }
    Panel {
        id: voice
        name: Translation.tr("Mic")
        what: Translation.tr("the microphone")
        state_: root.phase(root.mic.state)
        fill: MonitorStyle.sc
        on: MonitorStyle.onsc
        corners: root.stacked ? [10, 10, 32, 10] : [10, 32, 32, 10]
        x: root.stacked ? lens.width + 4 : lens.x + lens.width + 4
        y: lens.y
        width: root.width - x
        height: root.height - y
        since: root.mic.muted ? 0 : root.mic.since
        line: clock => !root.mic.available ? Translation.tr("Packages missing") : root.mic.state === "asking" ? Translation.tr("Tap the notification on the phone") : voice.state_ === "busy" ? Translation.tr("Connecting…") : !voice.live ? Translation.tr("Ready") : root.mic.muted ? Translation.tr("Muted") : Translation.tr("On for %1").arg(clock)
        onOpened: ToolsStore.go("camera")
        onToggled: ToolsStore.toggleMic()

        Follow { topics: ["level"]; active: voice.live && !root.mic.muted }
        Row {
            id: bars
            readonly property int count: Math.max(0, Math.min(11, Math.floor((voice.width - 36) / 13)))
            readonly property real loud: voice.live && !root.mic.muted ? 0.3 + 0.7 * Math.min(1, PhoneLink.level.peak / 70) : 0.36
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.stacked ? 10 : 26
            height: voice.height - y - (root.stacked ? 62 : 100)
            spacing: 6
            Repeater {
                model: bars.count
                Rectangle {
                    required property int index
                    readonly property real peak: [34, 62, 46, 88, 70, 100, 58, 78, 40, 64, 30][(index + Math.floor((11 - bars.count) / 2)) % 11] / 100
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7
                    height: Math.max(9, bars.height * peak * bars.loud)
                    radius: 5
                    color: MonitorStyle.alpha(voice.ink, voice.live ? 1 : 0.55)
                    Behavior on height { enabled: !MonitorStyle.still; NumberAnimation { duration: 120 } }
                }
            }
        }
    }
}

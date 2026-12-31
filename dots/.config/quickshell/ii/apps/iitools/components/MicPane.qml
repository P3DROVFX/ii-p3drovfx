import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The phone as this PC's microphone: its level, its one button, the gain and how it is used.
Pane {
    id: root
    readonly property var mic: PhoneLink.mic
    readonly property bool live: root.mic.state === "live"
    readonly property bool heard: root.live && !root.mic.muted

    Follow { topics: ["level"]; active: root.heard }

    Row {
        width: parent.width
        spacing: 12
        ShapeIcon {
            text: root.live && root.mic.muted ? "mic_off" : "mic"
            shape: !root.live ? MaterialShape.Shape.Clover4Leaf : root.mic.muted ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.SoftBurst
            tone: root.heard ? "primary" : "secondary"
        }
        Column {
            width: parent.width - 112
            MText { width: parent.width; text: Translation.tr("Microphone"); size: 18; leading: 24; axes: MonitorStyle.axesStrong }
            Elapsed {
                width: parent.width
                since: root.heard ? root.mic.since : 0
                write: clock => !root.mic.available ? Translation.tr("Packages are missing on this PC") : root.live ? `${root.mic.muted ? Translation.tr("Muted") : Translation.tr("On for %1").arg(clock)} · ${root.mic.backend === "ii" ? "ii tools" : "DroidCam"}`
                    : root.mic.state === "asking" ? Translation.tr("Tap the notification on the phone") : root.mic.state === "busy" ? Translation.tr("Connecting…") : root.mic.error || (root.mic.backend === "ii" ? Translation.tr("Ready through ii tools") : Translation.tr("Uses scrcpy or DroidCam"))
                size: 13
                leading: 18
                tabular: false
                color: root.mic.error && root.mic.state === "idle" ? MonitorStyle.er : MonitorStyle.sub
            }
        }
        RoundButton { quiet: true; icon: "tune"; text: Translation.tr("Microphone options"); onClicked: ToolsStore.toggleSheet("mic") }
    }
    Row { // the last seconds of the level, newest at the right
        id: level
        property var past: []
        height: 112
        spacing: 4
        readonly property int count: Math.floor((parent.width + 4) / 14)
        Timer {
            interval: 90
            repeat: true
            running: root.heard && root.visible
            onRunningChanged: if (!running) level.past = []
            onTriggered: level.past = [...level.past, Math.min(1, PhoneLink.level.peak / 100)].slice(-level.count)
        }
        Repeater {
            model: level.count
            Rectangle {
                required property int index
                readonly property real loud: level.past[index - (level.count - level.past.length)] ?? 0
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: Math.max(9, 112 * loud)
                radius: 5
                color: root.heard ? MonitorStyle.p : MonitorStyle.hst
            }
        }
    }
    Row {
        width: parent.width
        spacing: 8
        TextButton {
            width: parent.width - (root.live ? 60 : 0)
            height: 52
            tone: root.live ? "danger" : "primary"
            icon: !root.mic.available ? "download" : root.live ? "stop" : root.mic.state !== "idle" ? "close" : "mic"
            text: !root.mic.available ? Translation.tr("How to install") : root.live ? Translation.tr("Stop microphone") : root.mic.state !== "idle" ? Translation.tr("Cancel") : Translation.tr("Start microphone")
            onClicked: ToolsStore.toggleMic()
        }
        RoundButton {
            visible: root.live
            size: 52
            icon: root.mic.muted ? "mic_off" : "mic"
            base: root.mic.muted ? MonitorStyle.p : MonitorStyle.sc
            ink: root.mic.muted ? MonitorStyle.onp : MonitorStyle.onsc
            text: root.mic.muted ? Translation.tr("Unmute the microphone") : Translation.tr("Mute the microphone")
            onClicked: PhoneLink.ask("mic.mute")
        }
    }
    Rectangle {
        width: parent.width
        height: 84
        radius: 23
        color: MonitorStyle.l2
        Section { x: 12; y: 12; text: Translation.tr("Input volume") }
        MText { anchors { right: parent.right; rightMargin: 16 } y: 10; text: `${Math.round(gain.value)}%`; leading: 20; axes: MonitorStyle.axesStrong }
        StyledSlider {
            id: gain
            x: 16
            y: 36
            width: parent.width - 32
            configuration: StyledSlider.Configuration.M
            from: 0
            to: 200
            stepSize: 5
            snapMode: StyledSlider.SnapAlways
            stopIndicatorValues: [100]
            usePercentTooltip: false
            value: root.mic.gain
            onMoved: PhoneLink.ask("mic.gain", Math.round(value))
        }
    }
    Row {
        width: parent.width
        spacing: 8
        ToggleTile { width: (parent.width - 8) / 2; icon: "star"; text: Translation.tr("Default input"); tip: Translation.tr("Makes the phone the PC's audio input while it is on"); checked: ToolsOptions.on("phone.microphone.setAsDefault"); onClicked: PhoneLink.ask("mic.default", !checked) }
        ToggleTile { width: (parent.width - 8) / 2; enabled: root.live; icon: "hearing"; text: Translation.tr("Hear yourself"); tip: Translation.tr("Only with the microphone on"); checked: root.mic.hearing; onClicked: PhoneLink.ask("mic.hear") }
    }
    Section { text: ToolsOptions.micByLink ? Translation.tr("Audio effects") : Translation.tr("Connection") }
    OptionRows {
        width: parent.width
        surface: MonitorStyle.l2
        rows: ToolsOptions.micByLink ? ToolsOptions.effects : ToolsOptions.micConnection
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// 22-bar live level meter driven by real vuA/vuB telemetry.
// Smoothed and capped at 30 fps; stops completely when hidden, paused or muted.
Item {
    id: root

    property real level: 0.0
    property bool active: false
    property int seed: 1
    property color barColor: MusicStyle.colOnPrimaryContainer

    property real smoothLevel: 0.0
    property real phase: 0.0

    readonly property int barCount: 22
    readonly property int spacing: 3
    readonly property bool animating: root.active && root.visible && MusicPlayer.windowVisible && MusicStyle.animate

    implicitWidth: 176
    implicitHeight: 40

    Timer {
        interval: 33 // 30 fps max
        repeat: true
        running: root.animating
        onTriggered: {
            const target = Math.max(0, Math.min(1, root.level));
            root.smoothLevel += (target - root.smoothLevel) * (target > root.smoothLevel ? 0.45 : 0.18);
            root.phase += 0.11;
        }
    }

    onActiveChanged: {
        if (!active) root.smoothLevel = 0;
    }

    Row {
        anchors.fill: parent
        spacing: root.spacing

        Repeater {
            model: root.barCount
            delegate: Rectangle {
                id: bar
                required property int index
                readonly property real baseShape: Math.abs(Math.sin(index * 1.7 + root.seed)) * (1 - index / 40)
                readonly property real waveMod: root.animating
                    ? (0.35 + 0.65 * (0.5 + 0.5 * Math.sin(root.phase * (1.8 + (index * 7 % 5) * 0.32) + index * 0.9)))
                    : 0.0
                readonly property real amp: root.active
                    ? (0.26 + 0.70 * baseShape) * (MusicStyle.animate ? waveMod : 1.0) * Math.max(0.35, Math.min(1.0, root.smoothLevel > 0.01 ? root.smoothLevel * 1.35 : 0.85))
                    : 0.08
                width: Math.max(2, (root.width - (root.barCount - 1) * root.spacing) / root.barCount)
                height: Math.max(3, Math.round(root.height * amp))
                anchors.verticalCenter: parent.verticalCenter
                radius: 3
                color: root.barColor
            }
        }
    }
}

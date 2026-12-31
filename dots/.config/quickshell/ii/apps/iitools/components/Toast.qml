import QtQuick
import QtQuick.Effects
import qs.modules.common.widgets
import qs.iitools
import qs.monitor
import qs.monitor.components

/// What just happened, for three seconds. Slides in from above.
Rectangle {
    id: root
    property real room: 600
    property var shown: null
    readonly property bool open: ToolsStore.notice !== null
    readonly property bool ok: root.shown?.ok ?? true
    Connections {
        target: ToolsStore
        function onNoticeChanged() {
            if (ToolsStore.notice)
                root.shown = ToolsStore.notice;
        }
    }
    width: Math.min(root.room - 32, row.implicitWidth + 34)
    height: Math.max(44, words.implicitHeight + 24)
    radius: Math.min(23, height / 2)
    color: root.ok ? MonitorStyle.pc : MonitorStyle.erc
    opacity: root.open ? 1 : 0
    visible: opacity > 0
    transform: Translate {
        y: root.open ? 0 : -10
        Behavior on y { enabled: !MonitorStyle.still; NumberAnimation { duration: 1.6 * MonitorStyle.fast; easing.type: Easing.OutCubic } }
    }
    Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
    Accessible.role: Accessible.AlertMessage
    Accessible.name: words.text

    RectangularShadow {
        z: -1
        anchors.fill: parent
        radius: parent.radius
        offset.y: 8
        blur: 24
        spread: -8
        color: Qt.rgba(0, 0, 0, 0.4)
    }
    Row {
        id: row
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: root.ok ? "check_circle" : "error"
            iconSize: 22
            fill: 1
            color: words.color
        }
        MText {
            id: words
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.room - 100)
            text: root.shown?.text ?? ""
            size: 14.5
            leading: 19
            wrapMode: Text.Wrap
            tabular: false
            axes: MonitorStyle.axesStrong
            color: root.ok ? MonitorStyle.onpc : MonitorStyle.onerc
        }
    }
}

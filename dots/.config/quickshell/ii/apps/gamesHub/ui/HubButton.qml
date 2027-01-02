import QtQuick
import qs.services

/**
 * A button with an icon, a text or both. Only the one with the focus is in the primary colour.
 */
Rectangle {
    id: root

    property string icon: ""
    property string text: ""
    property bool focused: false
    /// Chosen or on.
    property bool selected: false
    property bool filled: root.selected
    property real size: 68
    readonly property color content: root.focused ? HubTheme.m3onPrimary : root.selected ? HubTheme.m3onSecondaryContainer : HubTheme.m3onSurface

    signal pressed

    implicitHeight: Math.round(root.size * HubTheme.u)
    implicitWidth: root.text === "" ? implicitHeight : row.width + Math.round(root.size * 0.82 * HubTheme.u)
    radius: height / 2
    color: root.focused ? HubTheme.m3primary : root.selected ? HubTheme.m3secondaryContainer : HubTheme.m3surfaceContainerHigh

    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: root.content
        opacity: mouse.pressed ? 0.14 : mouse.containsMouse ? 0.08 : 0
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Math.round(root.size * 0.16 * HubTheme.u)

        HubIcon {
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            size: root.size * 0.42
            filled: root.filled
            color: root.content
        }
        HubLabel {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.content
            font.pixelSize: Math.round(root.size * 0.32 * HubTheme.u)
            font.weight: Font.DemiBold
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.pressed()
    }
}

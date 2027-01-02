import QtQuick
import qs.services

/**
 * What is being looked for, in the page that looks for it. The letters come from Hub.qml.
 */
Rectangle {
    id: root

    property string hint: ""
    readonly property bool active: HubState.searching
    property color content: root.active ? HubTheme.m3onPrimary : HubTheme.m3onSecondaryContainer

    implicitWidth: Math.max(Math.round(360 * HubTheme.u), typed.implicitWidth + Math.round(90 * HubTheme.u))
    implicitHeight: Math.round(52 * HubTheme.u)
    radius: height / 2
    color: root.active ? HubTheme.m3primary : HubTheme.m3secondaryContainer

    Behavior on color {
        HubTint {}
    }
    Behavior on content {
        HubTint {}
    }
    Behavior on implicitWidth {
        HubMove {}
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: HubState.search()
    }
    HubIcon {
        x: Math.round(16 * HubTheme.u)
        anchors.verticalCenter: parent.verticalCenter
        text: "search"
        color: root.content
    }
    HubLabel {
        id: typed
        x: Math.round(52 * HubTheme.u)
        anchors.verticalCenter: parent.verticalCenter
        text: HubState.query || root.hint
        opacity: HubState.query === "" ? 0.7 : 1
        color: root.content
        font.pixelSize: Math.round(20 * HubTheme.u)
        weight: Font.DemiBold
    }
    Rectangle {
        visible: root.active
        x: HubState.query === "" ? typed.x - Math.round(5 * HubTheme.u) : typed.x + typed.width + Math.round(3 * HubTheme.u)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(1, Math.round(2 * HubTheme.u))
        height: Math.round(24 * HubTheme.u)
        color: root.content

        SequentialAnimation on opacity {
            running: root.active
            loops: Animation.Infinite
            PauseAnimation {
                duration: 500
            }
            PropertyAction {
                value: 0
            }
            PauseAnimation {
                duration: 400
            }
            PropertyAction {
                value: 1
            }
        }
    }
}

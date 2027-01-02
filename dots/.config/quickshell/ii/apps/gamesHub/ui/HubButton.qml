import QtQuick
import qs.modules.common.widgets
import qs.services

/**
 * A button with an icon, a text or both. It is the shell's own, with its ripple and its motion.
 * Only the one with the focus is in the primary colour.
 */
RippleButton {
    id: root

    property string face: ""
    property string label: ""
    property bool focused: false
    /// Chosen or on.
    property bool selected: false
    property bool filled: root.selected
    property real size: 68
    readonly property color content: root.focused ? HubTheme.m3onPrimary : root.selected ? HubTheme.m3onSecondaryContainer : HubTheme.m3onSurface

    signal activated

    implicitHeight: Math.round(root.size * HubTheme.u)
    implicitWidth: root.label === "" ? implicitHeight : row.implicitWidth + Math.round(root.size * 0.82 * HubTheme.u)
    padding: 0
    // The keys are the hub's: see Hub.qml.
    focusPolicy: Qt.NoFocus
    buttonRadius: height / 2
    buttonRadiusPressed: height / 3
    colBackground: root.focused ? HubTheme.m3primary : root.selected ? HubTheme.m3secondaryContainer : HubTheme.m3surfaceContainerHigh
    visualScale: root.focused ? 1.04 : 1
    requireReleaseInside: true
    releaseAction: () => root.activated()

    Behavior on visualScale {
        HubMove {}
    }
    Behavior on implicitWidth {
        HubMove {}
    }

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Math.round(root.size * 0.16 * HubTheme.u)

            HubIcon {
                visible: root.face !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.face
                size: root.size * 0.42
                filled: root.filled
                color: root.content
                Behavior on color {
                    HubTint {}
                }
            }
            HubLabel {
                visible: root.label !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                color: root.content
                font.pixelSize: Math.round(root.size * 0.32 * HubTheme.u)
                weight: Font.DemiBold
                Behavior on color {
                    HubTint {}
                }
            }
        }
    }
}

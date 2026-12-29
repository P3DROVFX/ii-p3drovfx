// Mix pill button with embedded toggle switch, matching MixPlaylist and x_off prototypes.
// Active state uses tertiaryContainer/onTertiaryContainer; inactive uses secondaryContainer.
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

Rectangle {
    id: root

    property bool checked: false
    property bool compact: false
    property bool interactive: true
    property string label: Translation.tr("Mix")
    property color checkedBg: MusicStyle.colTertiaryContainer
    property color checkedBgHover: MusicStyle.colTertiaryContainerHover
    property color checkedBgActive: MusicStyle.colTertiaryContainerActive
    property color checkedFg: MusicStyle.colOnTertiaryContainer
    property color offBg: MusicStyle.colSecondaryContainer
    property color offBgHover: MusicStyle.colSecondaryContainerHover
    property color offBgActive: MusicStyle.colSecondaryContainerActive
    property color offFg: MusicStyle.colOnSecondaryContainer

    signal toggled(bool next)

    readonly property color fg: root.checked ? root.checkedFg : root.offFg
    readonly property bool hovered: hoverHandler.hovered

    implicitHeight: root.compact ? 44 : 52
    implicitWidth: row.implicitWidth + (root.compact ? 26 : 36)
    radius: height / 2
    color: root.checked
        ? (tapArea.pressed ? root.checkedBgActive : root.hovered ? root.checkedBgHover : root.checkedBg)
        : (tapArea.pressed ? root.offBgActive : root.hovered ? root.offBgHover : root.offBg)
    opacity: root.enabled ? 1.0 : 0.55
    activeFocusOnTab: root.interactive

    Accessible.role: Accessible.CheckBox
    Accessible.name: root.label
    Accessible.checked: root.checked
    Keys.onSpacePressed: if (root.interactive && root.enabled) root.toggled(!root.checked)
    Keys.onReturnPressed: if (root.interactive && root.enabled) root.toggled(!root.checked)

    Behavior on color {
        enabled: MusicStyle.animate
        ColorAnimation { duration: MusicStyle.motionFast.duration }
    }

    HoverHandler {
        id: hoverHandler
        cursorShape: root.interactive && root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    MouseArea {
        id: tapArea
        anchors.fill: parent
        enabled: root.interactive && root.enabled
        onClicked: root.toggled(!root.checked)
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: root.compact ? 6 : 12

        MusicIcon {
            symbol: "join_inner"
            filled: MusicStyle.mixIconFilled
            size: root.compact ? 20 : 24
            color: root.fg
            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }
        }

        MusicText {
            text: root.label
            font.pixelSize: root.compact ? 14 : 16
            font.weight: 700
            color: root.fg
            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }
        }

        // Outlined pill switch matching MixPlaylist prototype (dark thumb right when on)
        Rectangle {
            id: swTrack
            Layout.preferredWidth: root.compact ? 36 : 44
            Layout.preferredHeight: root.compact ? 22 : 26
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: root.fg

            Behavior on border.color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }

            Rectangle {
                id: swThumb
                width: root.compact ? 12 : 16
                height: width
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                x: root.checked ? (swTrack.width - width - 5) : 5
                color: root.fg

                Behavior on x {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
        }
    }

    MusicFocusRing {
        active: root.activeFocus
        radiusValue: root.radius
    }
}

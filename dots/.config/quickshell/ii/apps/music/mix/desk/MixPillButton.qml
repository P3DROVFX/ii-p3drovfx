pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music

// Tertiary container "Mix" button/pill that opens the Live Desk.
// Animated visibility (opacity + width/scale) when Mix mode is turned on or off.
AbstractButton {
    id: root

    property bool showLabel: true
    property real btnHeight: 40
    property real btnWidth: showLabel ? (labelRow.implicitWidth + 28) : btnHeight
    property real iconSize: showLabel ? 20 : 22
    property real cornerRadius: btnHeight / 2
    property real topLeftR: cornerRadius
    property real topRightR: cornerRadius
    property real bottomLeftR: cornerRadius
    property real bottomRightR: cornerRadius

    readonly property bool isActive: MusicMix.playback.active
    readonly property string tipText: MusicMix.playback.inTransition
        ? Translation.tr("Mixing, %1%. Open live desk").arg(Math.round(MusicMix.playback.transitionProgress * 100))
        : Translation.tr("Mix on. Open live desk")

    implicitHeight: root.btnHeight
    implicitWidth: root.btnWidth
    padding: 0
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    activeFocusOnTab: visible
    visible: isActive
    Accessible.name: root.tipText
    onClicked: MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen

    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        color: root.down
            ? MusicStyle.colTertiaryContainerActive
            : (root.hovered ? MusicStyle.colTertiaryContainerHover : MusicStyle.colTertiaryContainer)
        topLeftRadius: root.topLeftR
        topRightRadius: root.topRightR
        bottomLeftRadius: root.bottomLeftR
        bottomRightRadius: root.bottomRightR

        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: root.cornerRadius
        }
    }

    contentItem: Item {
        Row {
            id: labelRow
            anchors.centerIn: parent
            spacing: 6

            MusicIcon {
                anchors.verticalCenter: parent.verticalCenter
                symbol: "join_inner"
                size: root.iconSize
                filled: MusicStyle.mixIconFilled
                color: MusicStyle.colOnTertiaryContainer
            }

            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.showLabel
                text: Translation.tr("Mix")
                font.pixelSize: 14
                font.weight: 700
                color: MusicStyle.colOnTertiaryContainer
            }
        }
    }

    MusicToolTip { text: root.tipText }
}

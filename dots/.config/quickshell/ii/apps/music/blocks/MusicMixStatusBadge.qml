pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music

// Compact translucent Material 3 pill shown on the bottom floating player bar / dock
// whenever DJ Mix mode is actively driving playback. Pulses during live transitions.
AbstractButton {
    id: root

    property bool compact: false
    property var scheme: null

    visible: MusicMix.playback.active
    implicitHeight: root.compact ? 18 : 22
    implicitWidth: row.implicitWidth + (root.compact ? 12 : 16)
    padding: 0
    hoverEnabled: true
    Accessible.name: MusicMix.playback.inTransition
        ? Translation.tr("Mix activo · mezclando canciones")
        : Translation.tr("Modo Mix activo")

    onClicked: {
        // Open Live DJ Performance Deck directly from the bottom floating bar!
        MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen;
    }

    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: height / 2
        color: MusicMix.playback.inTransition
            ? MusicStyle.sc(root.scheme, "colPrimary")
            : hov.hovered
                ? MusicStyle.sc(root.scheme, "colPrimaryContainerHover")
                : MusicStyle.sc(root.scheme, "colPrimaryContainer")
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: height / 2
        }
    }

    contentItem: Row {
        id: row
        anchors.centerIn: parent
        spacing: 4

        MusicIcon {
            anchors.verticalCenter: parent.verticalCenter
            symbol: "graphic_eq"
            size: root.compact ? 11 : 13
            color: MusicMix.playback.inTransition
                ? MusicStyle.sc(root.scheme, "colOnPrimary")
                : MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
            SequentialAnimation on opacity {
                running: MusicMix.playback.active && MusicMix.playback.inTransition && MusicStyle.animate
                loops: Animation.Infinite
                NumberAnimation { to: 0.45; duration: 420 }
                NumberAnimation { to: 1.0; duration: 420 }
            }
        }

        MusicText {
            anchors.verticalCenter: parent.verticalCenter
            text: MusicMix.playback.inTransition
                ? (root.compact ? "MIX" : Translation.tr("MIX · %1%").arg(Math.round(MusicMix.playback.transitionProgress * 100)))
                : "MIX"
            color: MusicMix.playback.inTransition
                ? MusicStyle.sc(root.scheme, "colOnPrimary")
                : MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
            font.pixelSize: root.compact ? 10 : 11
            font.weight: Font.Bold
            font.letterSpacing: 0.4
        }
    }
}

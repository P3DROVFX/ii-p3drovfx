pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../ui"

// Which deck the knobs turn, and the crossfader. Pulling it brings the next song in, in time with this one,
// and the transition goes as far as the hand does. While Auto mixes it only shows where Auto is.
GridLayout {
    id: root

    property bool stacked: false
    readonly property var live: MusicMix.playback
    readonly property bool autoRuns: live.inTransition && !live.byHand
    readonly property bool usable: live.active && !autoRuns
    readonly property real shown: autoRuns ? live.transitionProgress : live.liveFader

    columns: root.stacked ? 1 : 2
    columnSpacing: 14
    rowSpacing: 8

    MixSegment {
        Layout.fillWidth: root.stacked
        equalWidths: root.stacked
        controlHeight: 48
        fontSize: 14
        sidePadding: 18
        selectedId: root.live.liveTarget
        items: [
            { id: "a", label: "A", tooltip: Translation.tr("The knobs turn the song playing") },
            { id: "both", label: Translation.tr("Both"), tooltip: Translation.tr("The knobs turn both songs") },
            { id: "b", label: "B", tooltip: Translation.tr("The knobs turn the next song, even before it comes in") }
        ]
        onPicked: id => root.live.liveTarget = id
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Item {
            id: fader
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            opacity: root.live.active ? 1 : 0.42
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: Translation.tr("Crossfader")
            Keys.onLeftPressed: root.live.setFader(root.live.liveFader - 0.05)
            Keys.onRightPressed: root.live.setFader(root.live.liveFader + 0.05)

            readonly property real handleW: 14
            readonly property real at: root.shown * (width - handleW)

            Rectangle {
                anchors.fill: parent
                radius: 20
                color: MusicStyle.colPrimaryContainer
            }
            Rectangle {
                width: fader.at
                height: parent.height
                topLeftRadius: 20
                bottomLeftRadius: 20
                color: MusicStyle.colTertiaryContainer
            }
            Rectangle {
                x: fader.at
                width: fader.handleW
                height: parent.height
                color: MusicStyle.colPage
                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: parent.height - (mouse.pressed ? 0 : 8)
                    radius: 3
                    color: root.usable ? MusicStyle.colPrimary : MusicStyle.colOutline
                }
            }
            MusicText {
                // On the wider side, clear of the handle.
                readonly property bool onB: root.shown > 0.5
                readonly property real room: onB ? fader.at : fader.width - fader.at - fader.handleW
                x: (onB ? 0 : fader.at + fader.handleW) + (room - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, room - 24)
                elide: Text.ElideRight
                visible: root.autoRuns || root.live.handWaiting || !root.live.byHand
                text: root.autoRuns ? Translation.tr("Auto is mixing")
                    : root.live.handWaiting ? Translation.tr("The next song comes in on the bar")
                    : Translation.tr("Drag to mix the next song by hand")
                font.pixelSize: 14
                font.weight: 650
                color: onB ? MusicStyle.colOnTertiaryContainer : MusicStyle.colOnPrimaryContainer
            }
            MusicFocusRing { active: fader.activeFocus && MusicStore.keyboardNav; radiusValue: 20 }

            MouseArea {
                id: mouse
                // The hand moves the fader from where it is, so a click never cuts to the other song.
                property real grabX: 0
                property real grabValue: 0
                property bool letGo: false
                anchors.fill: parent
                enabled: root.usable
                preventStealing: true
                cursorShape: Qt.SizeHorCursor
                onPressed: m => {
                    grabX = m.x;
                    grabValue = root.live.liveFader;
                    letGo = false;
                }
                onPositionChanged: m => {
                    if (pressed && !letGo) root.live.setFader(grabValue + (m.x - grabX) / (width - fader.handleW));
                }
                onWheel: wheel => {
                    root.live.setFader(root.live.liveFader + (wheel.angleDelta.y > 0 ? 0.05 : -0.05));
                    wheel.accepted = true;
                }
                Connections {
                    target: root.live
                    function onHandDone() { mouse.letGo = true; }
                }
            }
        }

        AbstractButton {
            id: back
            visible: root.live.byHand || root.live.handWaiting
            Layout.preferredHeight: 48
            implicitWidth: backText.implicitWidth + 36
            padding: 0
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: backText.text
            onClicked: root.live.handBack()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 24
                color: back.hovered ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer
                MusicFocusRing { active: back.visualFocus; radiusValue: 24 }
            }
            contentItem: Item {
                MusicText {
                    id: backText
                    anchors.centerIn: parent
                    text: Translation.tr("Give up this mix")
                    font.pixelSize: 14
                    font.weight: 650
                    color: MusicStyle.colOnSecondaryContainer
                }
            }
        }
    }
}

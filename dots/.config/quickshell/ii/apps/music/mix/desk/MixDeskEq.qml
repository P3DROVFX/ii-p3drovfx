pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// 3-band vertical EQ fader card (Bass, Mids, Treble) with drag, wheel, keyboard & mute pills.
Rectangle {
    id: root

    property bool muteLow: false
    property bool muteMid: false
    property bool muteHigh: false
    signal toggleMute(string band)
    signal valueEdited(string band, real value)

    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1
    implicitWidth: 340
    implicitHeight: 320

    RowLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        Repeater {
            // Fixed rows: values are read by each fader, so a drag never rebuilds it.
            model: [
                { key: "eqLow",  band: "lo", label: Translation.tr("Bass"),   muteLabel: Translation.tr("Mute bass") },
                { key: "eqMid",  band: "mi", label: Translation.tr("Mids"),   muteLabel: Translation.tr("Mute mids") },
                { key: "eqHigh", band: "hi", label: Translation.tr("Treble"), muteLabel: Translation.tr("Mute treble") }
            ]
            delegate: ColumnLayout {
                id: col
                required property var modelData
                readonly property real val: modelData.band === "lo" ? MusicMix.playback.liveEqLow
                    : (modelData.band === "mi" ? MusicMix.playback.liveEqMid : MusicMix.playback.liveEqHigh)
                readonly property bool muted: modelData.band === "lo" ? root.muteLow
                    : (modelData.band === "mi" ? root.muteMid : root.muteHigh)
                readonly property real pct: Math.round(val * 100)
                readonly property real fillRatio: muted ? 0 : Math.max(0, Math.min(1, val / 1.4))

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1   // three equal columns whatever the labels say
                spacing: 6

                // Vertical fader track
                Item {
                    id: fader
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 160
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Slider
                    Accessible.name: col.modelData.label

                    function applyY(yPos: real): void {
                        if (height <= 0) return;
                        const norm = Math.max(0, Math.min(1, 1 - yPos / height));
                        root.valueEdited(col.modelData.band, Math.round(norm * 140) / 100);
                    }

                    Keys.onUpPressed: root.valueEdited(col.modelData.band, Math.min(1.4, col.val + 0.05))
                    Keys.onDownPressed: root.valueEdited(col.modelData.band, Math.max(0, col.val - 0.05))

                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        color: MusicStyle.colSurfaceHighest
                        clip: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: parent.height * col.fillRatio
                            topLeftRadius: Math.max(14, 28 - (parent.height - height))
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: 28
                            bottomRightRadius: 28
                            color: col.muted ? MusicStyle.colOutline : MusicStyle.colPrimary
                            Behavior on height {
                                enabled: MusicStyle.animate && !faderMouse.pressed
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: 150 }
                            }
                        }

                        // 100% nominal reference line (100 / 140 = 71.4% from bottom)
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            y: parent.height * (1 - 100 / 140) - 1
                            height: 2
                            color: MusicStyle.colOutline
                        }
                    }

                    MusicFocusRing {
                        active: fader.activeFocus && MusicStore.keyboardNav
                        radiusValue: 28
                    }

                    MouseArea {
                        id: faderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => fader.applyY(mouse.y)
                        onPositionChanged: mouse => { if (pressed) fader.applyY(mouse.y); }
                        onWheel: wheel => {
                            const delta = wheel.angleDelta.y > 0 ? 0.05 : -0.05;
                            root.valueEdited(col.modelData.band, Math.max(0, Math.min(1.4, col.val + delta)));
                            wheel.accepted = true;
                        }
                    }
                }

                // Label + value
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 4

                    MusicText {
                        text: col.modelData.label
                        font.pixelSize: 14
                        font.weight: 700
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 20
                        color: MusicStyle.colOnSurface
                    }

                    Item { Layout.fillWidth: true }

                    MusicText {
                        text: col.muted ? Translation.tr("Muted") : (col.pct + "%")
                        font.pixelSize: 13
                        font.weight: 600
                        font.features: MusicStyle.tabular
                        color: MusicStyle.colSubtext
                    }
                }

                // Mute pill button
                AbstractButton {
                    id: muteBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: true
                    Accessible.checkable: true
                    Accessible.checked: col.muted
                    Accessible.name: col.modelData.muteLabel
                    onClicked: root.toggleMute(col.modelData.band)

                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                    background: Rectangle {
                        radius: 20
                        color: col.muted
                            ? (muteBtn.hovered ? MusicStyle.colPrimaryHover : MusicStyle.colPrimary)
                            : (muteBtn.hovered ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer)
                        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
                        MusicFocusRing { active: muteBtn.visualFocus; radiusValue: 20 }
                    }

                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: col.muted ? "volume_off" : "volume_up"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: col.muted ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }
        }
    }
}

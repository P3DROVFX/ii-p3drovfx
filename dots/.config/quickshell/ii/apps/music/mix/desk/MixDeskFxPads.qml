pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// 2x3 latched live FX pad grid with outer-corner shaping and full-pill morph when active.
GridLayout {
    id: root

    readonly property var pads: [
        { id: "echo_34",     title: Translation.tr("Echo"),        sub: Translation.tr("Repeats on the beat"), icon: "graphic_eq" },
        { id: "reverb_wash", title: Translation.tr("Reverb"),      sub: Translation.tr("Stadium sound"),       icon: "waves" },
        { id: "roll_14",     title: Translation.tr("Loop ¼"),      sub: Translation.tr("Locks the beat"),      icon: "repeat" },
        { id: "roll_18",     title: Translation.tr("Build ⅛"),     sub: Translation.tr("Fast roll"),           icon: "fast_forward" },
        { id: "flanger",     title: Translation.tr("Flanger"),     sub: Translation.tr("Sweep"),               icon: "air" },
        { id: "vinyl_brake", title: Translation.tr("Vinyl brake"), sub: Translation.tr("Stops the platter"),   icon: "album" }
    ]

    columns: 2
    columnSpacing: 4
    rowSpacing: 4
    implicitWidth: 440
    implicitHeight: 320

    Repeater {
        model: root.pads
        delegate: AbstractButton {
            id: pad
            required property var modelData
            required property int index
            readonly property bool lit: MusicMix.playback.liveFxPad === modelData.id
            readonly property real activeR: Math.min(height / 2, 44)
            readonly property real outerR: 28
            readonly property real innerR: 8
            readonly property real tlR: lit ? activeR : (index === 0 ? outerR : innerR)
            readonly property real trR: lit ? activeR : (index === 1 ? outerR : innerR)
            readonly property real blR: lit ? activeR : (index === 4 ? outerR : innerR)
            readonly property real brR: lit ? activeR : (index === 5 ? outerR : innerR)

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            Layout.minimumHeight: 88
            padding: 0
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            activeFocusOnTab: true
            Accessible.checkable: true
            Accessible.checked: pad.lit
            Accessible.name: pad.modelData.title + ". " + pad.modelData.sub
            onClicked: MusicMix.playback.setLiveControl({ fxPad: pad.lit ? "none" : pad.modelData.id })

            HoverHandler { cursorShape: Qt.PointingHandCursor }

            background: Rectangle {
                color: pad.lit
                    ? (pad.hovered ? MusicStyle.colPrimaryContainerHover : MusicStyle.colPrimaryContainer)
                    : (pad.hovered ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer)
                topLeftRadius: pad.down ? Math.max(innerR, pad.tlR - 6) : pad.tlR
                topRightRadius: pad.down ? Math.max(innerR, pad.trR - 6) : pad.trR
                bottomLeftRadius: pad.down ? Math.max(innerR, pad.blR - 6) : pad.blR
                bottomRightRadius: pad.down ? Math.max(innerR, pad.brR - 6) : pad.brR

                Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 180 } }
                Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }

                MusicFocusRing {
                    active: pad.visualFocus
                    radiusValue: pad.lit ? pad.activeR : pad.innerR
                }
            }

            contentItem: Item {
                Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 18
                    anchors.rightMargin: 14
                    spacing: 14

                    MusicIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: pad.modelData.icon
                        size: 30
                        filled: MusicStyle.mixIconFilled
                        color: pad.lit ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSecondaryContainer
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - 44)
                        spacing: 1

                        MusicText {
                            width: parent.width
                            text: pad.modelData.title
                            font.pixelSize: 17
                            font.weight: 750
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 22
                            color: pad.lit ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSecondaryContainer
                            elide: Text.ElideRight
                        }

                        MusicText {
                            width: parent.width
                            text: pad.modelData.sub
                            font.pixelSize: 13
                            font.weight: 450
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 17
                            opacity: 0.88
                            color: pad.lit ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSecondaryContainer
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}

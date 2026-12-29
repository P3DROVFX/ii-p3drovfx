pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Latched live FX pads with outer-corner shaping and full-pill morph when active, over one amount slider.
ColumnLayout {
    id: root

    readonly property int columns: 3
    readonly property var pads: [
        { id: "echo_34",     title: Translation.tr("Echo"),        sub: Translation.tr("Repeats on the beat"), icon: "graphic_eq" },
        { id: "dub_echo",    title: Translation.tr("Dub echo"),    sub: Translation.tr("Dark tape repeats"),   icon: "cached" },
        { id: "reverb_wash", title: Translation.tr("Reverb"),      sub: Translation.tr("Stadium sound"),       icon: "waves" },
        { id: "freeze",      title: Translation.tr("Freeze"),      sub: Translation.tr("Holds the last chord"), icon: "ac_unit" },
        { id: "roll_14",     title: Translation.tr("Loop ¼"),      sub: Translation.tr("Locks the beat"),      icon: "repeat" },
        { id: "roll_18",     title: Translation.tr("Build ⅛"),     sub: Translation.tr("Fast roll"),           icon: "fast_forward" },
        { id: "gate_116",    title: Translation.tr("Gate"),        sub: Translation.tr("Chops with the beat"), icon: "content_cut" },
        { id: "phaser",      title: Translation.tr("Phaser"),      sub: Translation.tr("Slow swirl"),          icon: "cyclone" },
        { id: "flanger",     title: Translation.tr("Flanger"),     sub: Translation.tr("Sweep"),               icon: "air" },
        { id: "bitcrush",    title: Translation.tr("Crush"),       sub: Translation.tr("Old sampler"),         icon: "grain" },
        { id: "radio",       title: Translation.tr("Radio"),       sub: Translation.tr("Small speaker"),       icon: "radio" },
        { id: "vinyl_brake", title: Translation.tr("Vinyl brake"), sub: Translation.tr("Stops the platter"),   icon: "album" }
    ]
    readonly property bool canScale: MusicMix.playback.liveFxPad !== "vinyl_brake"

    spacing: 8
    implicitWidth: 440
    implicitHeight: 320

    GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: root.columns
        columnSpacing: 4
        rowSpacing: 4

        Repeater {
            model: root.pads
            delegate: AbstractButton {
                id: pad
                required property var modelData
                required property int index
                readonly property bool lit: MusicMix.playback.liveFxPad === modelData.id
                readonly property int count: root.pads.length
                readonly property real activeR: Math.min(height / 2, 44)
                readonly property real outerR: 28
                readonly property real innerR: 8
                readonly property real tlR: lit ? activeR : (index === 0 ? outerR : innerR)
                readonly property real trR: lit ? activeR : (index === root.columns - 1 ? outerR : innerR)
                readonly property real blR: lit ? activeR : (index === count - root.columns ? outerR : innerR)
                readonly property real brR: lit ? activeR : (index === count - 1 ? outerR : innerR)

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.minimumHeight: 52
                padding: 0
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                activeFocusOnTab: true
                Accessible.checkable: true
                Accessible.checked: pad.lit
                Accessible.name: pad.modelData.title + ". " + pad.modelData.sub
                MusicToolTip { visible: pad.hovered; text: pad.modelData.sub }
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
                        anchors.leftMargin: 14
                        anchors.rightMargin: 8
                        spacing: 9

                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: pad.modelData.icon
                            size: 22
                            filled: MusicStyle.mixIconFilled
                            color: pad.lit ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSecondaryContainer
                        }

                        MusicText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - 31)
                            text: pad.modelData.title
                            font.pixelSize: 14
                            font.weight: 700
                            color: pad.lit ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSecondaryContainer
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // How strong the pad is
    Item {
        id: amount
        readonly property real value: MusicMix.playback.liveFxAmount
        function set(v: real): void { MusicMix.playback.setLiveControl({ fxAmount: Math.max(0.05, Math.min(1, v)) }); }

        Layout.fillWidth: true
        Layout.preferredHeight: 44
        enabled: root.canScale
        opacity: enabled ? 1 : 0.42
        activeFocusOnTab: true
        Accessible.role: Accessible.Slider
        Accessible.name: Translation.tr("Effect amount")
        Keys.onLeftPressed: amount.set(amount.value - 0.05)
        Keys.onRightPressed: amount.set(amount.value + 0.05)

        Rectangle {
            anchors.fill: parent
            radius: 20
            color: MusicStyle.colSurfaceHighest

            Rectangle {
                width: Math.max(height, parent.width * amount.value)
                height: parent.height
                radius: 20
                color: MusicStyle.colPrimaryContainer
            }
            MusicText {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Amount") + "  " + Math.round(amount.value * 100) + "%"
                font.pixelSize: 13
                font.weight: 650
                font.features: MusicStyle.tabular
                color: amount.value * amount.width > 130 ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSurface
            }
        }
        MusicFocusRing { active: amount.activeFocus && MusicStore.keyboardNav; radiusValue: 20 }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => amount.set(mouse.x / width)
            onPositionChanged: mouse => { if (pressed) amount.set(mouse.x / width); }
            onWheel: wheel => {
                amount.set(amount.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05));
                wheel.accepted = true;
            }
        }
    }
}

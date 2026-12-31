pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** What is playing and where; pressing it unfolds the other output devices in place. */
ColumnLayout {
    id: root

    property bool open: false
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property bool playing: MprisController.activePlayer?.isPlaying ?? false
    property real openProgress: open ? 1 : 0
    Behavior on openProgress {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    signal used()

    spacing: 0

    RippleButton {
        id: header
        Layout.fillWidth: true
        implicitHeight: Math.max(64, names.implicitHeight + 24)
        buttonRadius: Appearance.rounding.large
        colBackground: AndroidOsdStyle.track
        colBackgroundHover: AndroidOsdStyle.hover
        colBackgroundActive: AndroidOsdStyle.press
        colRipple: AndroidOsdStyle.press
        onClicked: {
            root.open = !root.open;
            root.used();
        }

        contentItem: Item {
            ColumnLayout {
                id: names
                anchors {
                    left: parent.left
                    right: badge.left
                    verticalCenter: parent.verticalCenter
                    leftMargin: AndroidOsdStyle.panelPadding
                    rightMargin: AndroidOsdStyle.gap
                }
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: root.playing
                        ? Translation.tr("Playing %1 on").arg(MprisController.activePlayer?.identity ?? "")
                        : Translation.tr("Output device")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Audio.friendlyDeviceName(root.sink)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSurface
                }
            }

            Rectangle {
                id: badge
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    rightMargin: 12
                }
                width: AndroidOsdStyle.buttonSize
                height: AndroidOsdStyle.buttonSize
                radius: Appearance.rounding.small
                color: Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.open ? "keyboard_arrow_up" : Audio.outputDeviceIcon(root.sink)
                    iconSize: AndroidOsdStyle.iconSize
                    fill: 1
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: (devices.implicitHeight + 4) * root.openProgress
        visible: root.openProgress > 0
        opacity: root.openProgress
        clip: true

        Column {
            id: devices
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            spacing: 4

            Repeater {
                model: Audio.selectableOutputDevices

                RippleButton {
                    id: device
                    required property var modelData
                    width: devices.width
                    implicitHeight: Math.max(44, deviceName.implicitHeight + 16)
                    toggled: modelData.id === root.sink?.id
                    buttonRadius: toggled ? AndroidOsdStyle.pill(height) : Appearance.rounding.small
                    colBackground: AndroidOsdStyle.track
                    colBackgroundHover: AndroidOsdStyle.hover
                    colBackgroundActive: AndroidOsdStyle.press
                    colRipple: AndroidOsdStyle.press
                    readonly property color contentColor: toggled ? Appearance.colors.colOnPrimary : AndroidOsdStyle.trackContent
                    onClicked: {
                        Audio.setDefaultSink(modelData);
                        root.used();
                    }

                    contentItem: RowLayout {
                        spacing: AndroidOsdStyle.gap

                        MaterialSymbol {
                            Layout.leftMargin: AndroidOsdStyle.panelPadding
                            text: Audio.outputDeviceIcon(device.modelData)
                            iconSize: AndroidOsdStyle.iconSize
                            fill: device.toggled ? 1 : 0
                            color: device.contentColor
                        }
                        StyledText {
                            id: deviceName
                            Layout.fillWidth: true
                            Layout.rightMargin: AndroidOsdStyle.panelPadding
                            text: Audio.friendlyDeviceName(device.modelData)
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: device.contentColor
                        }
                    }
                }
            }
        }
    }
}

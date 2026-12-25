pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property bool open: false
    property real anchorX: 0
    property real anchorY: 0
    property var session: null
    property int currentIndex: -1

    signal closeRequested()

    readonly property var items: [
        { icon: root.session && root.session.isPlaying ? "pause" : "play_arrow", label: root.session && root.session.isPlaying ? Translation.tr("Pause") : Translation.tr("Play"), action: "playPause", hint: "Space" },
        { icon: "skip_previous", label: Translation.tr("Previous"), action: "previous", hint: "Shift+N" },
        { icon: "skip_next", label: Translation.tr("Next"), action: "next", hint: "N", gapAfter: true },
        { icon: "subtitles", label: Translation.tr("Subtitles"), action: "subtitlesSheet", hint: "V" },
        { icon: "audiotrack", label: Translation.tr("Audio tracks"), action: "audioSheet", hint: "A" },
        { icon: "tune", label: Translation.tr("Picture"), action: "pictureSheet", hint: "" },
        { icon: "speed", label: Translation.tr("Playback"), action: "playbackSheet", hint: "" },
        { icon: "queue_music", label: Translation.tr("Queue"), action: "queueSheet", hint: "P" },
        { icon: "info", label: Translation.tr("Media info"), action: "info", hint: "I" },
        { icon: "keyboard", label: Translation.tr("Keyboard shortcuts"), action: "shortcuts", hint: "?", gapAfter: true },
        { icon: "repeat", label: Translation.tr("Repeat video"), action: "loop", hint: "R" },
        { icon: "picture_in_picture_alt", label: Translation.tr("Picture-in-Picture"), action: "pip", hint: "Ctrl+P" },
        { icon: VideoStore.fullscreen ? "fullscreen_exit" : "fullscreen", label: Translation.tr("Fullscreen"), action: "fullscreen", hint: "F" }
    ]

    function trigger(index: int): void {
        if (index < 0 || index >= root.items.length)
            return;
        const act = root.items[index].action;
        root.closeRequested();
        if (!root.session)
            return;
        if (act === "pictureSheet")
            root.session.toggleSheet("picture");
        else if (act === "playbackSheet")
            root.session.toggleSheet("playback");
        else
            root.session.handleAction(act);
    }

    anchors.fill: parent
    visible: root.open
    z: 80

    onOpenChanged: {
        if (root.open) {
            root.currentIndex = -1;
            menuCard.forceActiveFocus();
        }
    }

    // Outside click dismiss
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.closeRequested()
    }

    Rectangle {
        id: menuCard
        readonly property real pad: 12
        width: 268
        height: Math.min(root.height - pad * 2, menuCol.implicitHeight + 12)
        x: Math.max(pad, Math.min(root.width - width - pad, root.anchorX))
        y: Math.max(pad, Math.min(root.height - height - pad, root.anchorY))
        radius: VideoStyle.radiusLarge
        color: VideoStyle.colPill
        focus: root.open

        Keys.onUpPressed: event => {
            root.currentIndex = root.currentIndex <= 0 ? (root.items.length - 1) : (root.currentIndex - 1);
            event.accepted = true;
        }
        Keys.onDownPressed: event => {
            root.currentIndex = root.currentIndex < 0 ? 0 : (root.currentIndex + 1) % root.items.length;
            event.accepted = true;
        }
        Keys.onReturnPressed: event => {
            if (root.currentIndex >= 0)
                root.trigger(root.currentIndex);
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (root.currentIndex >= 0)
                root.trigger(root.currentIndex);
            event.accepted = true;
        }
        Keys.onEscapePressed: event => {
            root.closeRequested();
            event.accepted = true;
        }

        Column {
            id: menuCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 6
            spacing: 2

            Repeater {
                model: root.items

                Column {
                    required property var modelData
                    required property int index
                    width: menuCol.width
                    spacing: 0

                    AbstractButton {
                        id: rowBtn
                        readonly property var itemData: parent.modelData
                        readonly property int itemIndex: parent.index
                        width: parent.width
                        height: 36
                        hoverEnabled: true
                        onHoveredChanged: if (hovered) root.currentIndex = itemIndex
                        onClicked: root.trigger(itemIndex)

                        HoverHandler {
                            cursorShape: rowBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        }

                        background: Rectangle {
                            radius: VideoStyle.radiusSmall
                            color: rowBtn.down
                                ? VideoStyle.colSecondaryContainerActive
                                : ((root.currentIndex === rowBtn.itemIndex || rowBtn.hovered) ? VideoStyle.colSecondaryContainer : "transparent")
                        }

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            MaterialSymbol {
                                text: rowBtn.itemData.icon
                                iconSize: 20
                                color: (root.currentIndex === rowBtn.itemIndex || rowBtn.hovered)
                                    ? VideoStyle.colOnSecondaryContainer
                                    : VideoStyle.colText
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: rowBtn.itemData.label
                                elide: Text.ElideRight
                                font.family: VideoStyle.family
                                font.pixelSize: 13
                                font.variableAxes: VideoStyle.axesText
                                color: (root.currentIndex === rowBtn.itemIndex || rowBtn.hovered)
                                    ? VideoStyle.colOnSecondaryContainer
                                    : VideoStyle.colText
                            }

                            StyledText {
                                visible: Boolean(rowBtn.itemData.hint)
                                text: rowBtn.itemData.hint || ""
                                font.family: VideoStyle.family
                                font.pixelSize: 11
                                font.variableAxes: VideoStyle.axesText
                                color: (root.currentIndex === rowBtn.itemIndex || rowBtn.hovered)
                                    ? VideoStyle.colOnSecondaryContainer
                                    : VideoStyle.colSubtext
                                opacity: 0.78
                            }
                        }
                    }

                    Item {
                        visible: Boolean(parent.modelData.gapAfter)
                        width: parent.width
                        height: 8
                    }
                }
            }
        }
    }
}

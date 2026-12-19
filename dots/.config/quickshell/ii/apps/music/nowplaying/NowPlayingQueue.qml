pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Queue tab (§9.18). The whole queue stays in one list: songs already played sit above
// the current one (dimmed, still playable), the rest below. The list follows playback,
// keeping the current song one row from the top; a manual scroll stops that until
// "Now playing" is pressed. Drag by the cover to reorder, Ctrl+↑/↓ moves, Delete removes.
Item {
    id: root
    readonly property int current: MusicPlayer.currentIndex

    // Follows playback unless the list was scrolled by hand.
    onCurrentChanged: if (list.follow) Qt.callLater(list.recenter, true)

    // Autoplay and the position line stay put; only the songs scroll.
    ColumnLayout {
        id: top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: MusicStyle.gapSmall
        Rectangle {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            implicitHeight: MusicStyle.npAutoplayRow
            radius: MusicStyle.quickRowRadius
            color: MusicStyle.colLayer2
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.gapLarge
                anchors.rightMargin: MusicStyle.gap
                spacing: MusicStyle.gap
                MusicIcon {
                    symbol: "autoplay"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colOnSurface
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    MusicText {
                        text: Translation.tr("Autoplay")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: MusicStyle.textLabelWeight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicPlayer.autoplay ? Translation.tr("On · related songs continue after the queue")
                            : Translation.tr("Off · the queue stops at the end")
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                StyledSwitch {
                    checked: MusicPlayer.autoplay
                    onClicked: MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            visible: list.count > 0
            spacing: MusicStyle.gapSmall
            MusicText {
                text: Translation.tr("Queue")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            Item { Layout.fillWidth: true }
            MusicText {
                text: root.current >= 0
                    ? Translation.tr("%1 of %2").arg(root.current + 1).arg(list.count)
                    : Translation.tr("%1 songs").arg(list.count)
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.features: MusicStyle.tabular
            }
        }
        MusicEmptyState {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: MusicStyle.emptyMargin
            visible: list.count === 0
            symbol: "queue_music"
            title: Translation.tr("The queue is empty")
        }
    }

    ListView {
        id: list
        // Rows of history kept above the current song while following.
        readonly property int contextRows: 1
        property bool follow: true
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: top.bottom
        anchors.topMargin: MusicStyle.gapSmall
        anchors.bottom: parent.bottom

        clip: true
        spacing: MusicStyle.rowGap
        boundsBehavior: Flickable.StopAtBounds
        model: MusicPlayer.queue
        reuseItems: true
        ScrollBar.vertical: ScrollBar {}

        // Where contentY should rest so the current row sits `contextRows` below the top.
        function followTarget(): real {
            if (root.current < 0) return list.originY;
            const from = list.contentY;
            list.positionViewAtIndex(Math.max(0, root.current - list.contextRows), ListView.Beginning);
            const to = root.current - list.contextRows < 0 ? list.originY : list.contentY;
            list.contentY = from;
            return Math.max(list.originY, Math.min(to, list.originY + Math.max(0, list.contentHeight - list.height)));
        }
        function recenter(animated: bool): void {
            if (list.count === 0 || list.height <= 0) return;
            const to = list.followTarget();
            if (animated && MusicStyle.animate && Math.abs(to - list.contentY) > 1) {
                followAnim.to = to;
                followAnim.restart();
            } else {
                followAnim.stop();
                list.contentY = to;
            }
        }
        NumberAnimation {
            id: followAnim
            target: list
            property: "contentY"
            duration: MusicStyle.motion.duration
            easing.type: MusicStyle.motion.type
            easing.bezierCurve: MusicStyle.motion.bezierCurve
        }
        onHeightChanged: if (list.follow) Qt.callLater(list.recenter, false)
        Component.onCompleted: Qt.callLater(list.recenter, false)
        onMovementStarted: {
            followAnim.stop();
            list.follow = false;
        }

        delegate: Item {
            id: slot
            required property int index
            readonly property bool played: slot.index < root.current
            width: list.width
            height: row.height
            MusicTrackRow {
                id: row
                width: parent.width
                item: MusicPlayer.queue.get(slot.index)
                itemIndex: slot.index
                count: list.count
                showHandle: true
                showLike: false
                current: slot.index === root.current
                // History stays readable and comes back to full strength on hover.
                opacity: slot.played && !row.hovered && !row.visualFocus ? MusicStyle.npPlayedOpacity : 1
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                menuContext: "queue"
                onActivated: MusicPlayer.selectTrack(slot.index)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Delete) {
                        MusicPlayer.queueRemove(slot.index);
                        event.accepted = true;
                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Up && slot.index > 0) {
                        MusicPlayer.queueMove(slot.index, slot.index - 1);
                        event.accepted = true;
                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Down && slot.index < list.count - 1) {
                        MusicPlayer.queueMove(slot.index, slot.index + 1);
                        event.accepted = true;
                    }
                }
                // Drag by the row (the cover shows the handle): the drop position decides the new index.
                DragHandler {
                    id: drag
                    target: null
                    xAxis.enabled: false
                    onActiveChanged: {
                        if (active) {
                            list.follow = false;
                            return;
                        }
                        const delta = Math.round(translation.y / (row.height + list.spacing));
                        const to = Math.max(0, Math.min(list.count - 1, slot.index + delta));
                        if (to !== slot.index) MusicPlayer.queueMove(slot.index, to);
                    }
                }
                transform: Translate { y: drag.active ? drag.translation.y : 0 }
                z: drag.active ? 1 : 0
            }
        }

        footer: MusicEndNote {
            width: list.width
            visible: list.count > 0 && !MusicPlayer.autoplay
            symbol: "playlist_play"
            text: Translation.tr("End of the queue · turn on autoplay to continue")
        }
    }

    // Back to the song playing, once the list was scrolled away from it.
    MusicButton {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.gap
        visible: !list.follow && root.current >= 0
        kind: "tonal"
        size: MusicStyle.buttonHeightSmall
        symbol: "graphic_eq"
        label: Translation.tr("Now playing")
        onClicked: {
            list.follow = true;
            list.recenter(true);
        }
    }
}

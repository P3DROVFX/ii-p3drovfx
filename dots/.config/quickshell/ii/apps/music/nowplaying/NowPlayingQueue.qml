pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.services
import qs.music

// Queue tab (§9.18). The whole queue stays in one list: songs already played sit above
// the current one (dimmed, still playable), the rest below. The list follows playback,
// keeping the current song one row from the top; a manual scroll stops that until
// "Now playing" is pressed. Drag by the cover to reorder, Ctrl+↑/↓ moves, Delete removes.
Item {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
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
            color: MusicStyle.sc(root.scheme, "colLayer2")
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.gapLarge
                anchors.rightMargin: MusicStyle.gap
                spacing: MusicStyle.gap
                MusicIcon {
                    symbol: "autoplay"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.sc(root.scheme, "colOnSurface")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    MusicText {
                        text: Translation.tr("Autoplay")
                        color: MusicStyle.sc(root.scheme, "colOnSurface")
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: MusicStyle.textLabelWeight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicPlayer.autoplay ? Translation.tr("On · related songs continue after the queue")
                            : Translation.tr("Off · the queue stops at the end")
                        elide: Text.ElideRight
                        color: MusicStyle.sc(root.scheme, "colSubtext")
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                StyledSwitch {
                    id: autoplaySwitch
                    checked: MusicPlayer.autoplay
                    onClicked: MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
                }
                // The shell switch keeps the shell's colours unless a scheme (album art) is on.
                Binding { target: autoplaySwitch; property: "activeColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colPrimary") }
                Binding { target: autoplaySwitch; property: "inactiveColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colSurfaceHighest") }
                Binding { target: autoplaySwitch; property: "activeThumbColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colOnPrimary") }
                Binding { target: autoplaySwitch; property: "inactiveThumbColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colSubtext") }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            visible: list.count > 0
            spacing: MusicStyle.gapSmall
            MusicText {
                text: Translation.tr("Queue")
                color: MusicStyle.sc(root.scheme, "colSubtext")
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
                color: MusicStyle.sc(root.scheme, "colSubtext")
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

    // Rows scrolled past the top or bottom are cut by the group's rounded corners, not by
    // a square edge (a ListView's clip is its box).
    ClippingRectangle {
        id: listClip
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: top.bottom
        anchors.topMargin: MusicStyle.gapSmall
        anchors.bottom: parent.bottom
        color: "transparent"
        radius: MusicStyle.trackGroupRadius
        ListView {
            id: list
            // Rows of history kept above the current song while following.
            readonly property int contextRows: 1
            property bool follow: true
            anchors.fill: parent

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

            // Drag reorder: the lifted row follows the pointer; the rows it passes slide out of
            // its way (one shift each, never a second animation on the same row).
            property int dragFrom: -1
            property int dragTo: -1
            property real dragDy: 0
            property real pressContentY: 0
            property real pointerY: 0           // viewport coordinates
            property bool settling: false
            property int pressedIndex: -1
            readonly property real pitch: MusicStyle.trackRowHeight + list.spacing
            function updateDrag(): void {
                list.dragDy = list.pointerY + list.contentY - list.pressContentY;
                list.dragTo = Math.max(0, Math.min(list.count - 1, list.dragFrom + Math.round(list.dragDy / list.pitch)));
            }
            function beginDrag(index: int, viewportY: real): void {
                followAnim.stop();
                list.follow = false;
                list.pressedIndex = index;
                list.pointerY = viewportY;
                list.pressContentY = viewportY + list.contentY;
                list.dragDy = 0;
                list.dragFrom = index;
                list.dragTo = index;
            }
            function endDrag(): void {
                if (list.dragFrom < 0) return;
                const from = list.dragFrom, to = list.dragTo;
                const residual = list.dragDy - (to - from) * list.pitch;
                list.settling = true;
                list.dragFrom = -1;
                list.dragTo = -1;
                list.dragDy = 0;
                list.pressedIndex = -1;
                if (to !== from) MusicPlayer.queueMove(from, to);
                const moved = list.itemAtIndex(to);
                if (moved) moved.settleFrom(residual);
                Qt.callLater(() => list.settling = false);
            }
            // Scrolls while the lifted row sits in the top or bottom band.
            Timer {
                interval: 16
                repeat: true
                running: list.dragFrom >= 0 && (list.pointerY < MusicStyle.queueAutoScrollBand
                    || list.pointerY > list.height - MusicStyle.queueAutoScrollBand)
                onTriggered: {
                    const up = list.pointerY < MusicStyle.queueAutoScrollBand;
                    const max = list.originY + Math.max(0, list.contentHeight - list.height);
                    list.contentY = Math.max(list.originY, Math.min(max, list.contentY + (up ? -1 : 1) * MusicStyle.queueAutoScrollStep));
                    list.updateDrag();
                }
            }

            delegate: Item {
                id: slot
                required property int index
                required property var model
                readonly property bool played: slot.index < root.current
                readonly property bool lifted: list.dragFrom === slot.index
                // Rows between the origin and the drop slot step one row towards the origin.
                readonly property real shift: list.dragFrom < 0 || slot.lifted ? 0
                    : (slot.index > list.dragFrom && slot.index <= list.dragTo) ? -list.pitch
                    : (slot.index < list.dragFrom && slot.index >= list.dragTo) ? list.pitch : 0
                property real settle: 0
                function settleFrom(offset: real): void {
                    settleAnim.stop();
                    slot.settle = offset;
                    if (MusicStyle.animate) settleAnim.start();
                    else slot.settle = 0;
                }
                NumberAnimation {
                    id: settleAnim
                    target: slot
                    property: "settle"
                    to: 0
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
                width: list.width
                height: row.height
                z: slot.lifted ? 2 : 0
                NowPlayingQueueRow {
                    scheme: root.scheme
                    id: row
                    width: parent.width
                    item: slot.model
                    itemIndex: slot.index
                    count: list.count
                    current: slot.index === root.current
                    prevActive: list.dragFrom < 0 && (slot.index - 1 === root.current || slot.index - 1 === list.pressedIndex)
                    nextActive: list.dragFrom < 0 && (slot.index + 1 === root.current || slot.index + 1 === list.pressedIndex)
                    lifted: slot.lifted
                    dragViewport: list
                    scale: slot.lifted ? MusicStyle.queueLiftScale : 1
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }
                    // History stays readable and comes back to full strength on hover.
                    opacity: slot.played && !row.engaged && !slot.lifted ? MusicStyle.npPlayedOpacity : 1
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    transform: Translate {
                        y: slot.lifted ? list.dragDy : slot.shift + slot.settle
                        Behavior on y {
                            enabled: MusicStyle.animate && !slot.lifted && !list.settling && !settleAnim.running
                            NumberAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }
                    }
                    onPressedChanged: {
                        if (row.pressed) list.pressedIndex = slot.index;
                        else if (list.pressedIndex === slot.index && list.dragFrom < 0) list.pressedIndex = -1;
                    }
                    onDragStarted: y => list.beginDrag(slot.index, y)
                    onDragMoved: y => {
                        list.pointerY = y;
                        list.updateDrag();
                    }
                    onDragEnded: list.endDrag()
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
                }
            }

            footer: MusicEndNote {
                width: list.width
                visible: list.count > 0 && !MusicPlayer.autoplay
                symbol: "playlist_play"
                text: Translation.tr("End of the queue · turn on autoplay to continue")
            }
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

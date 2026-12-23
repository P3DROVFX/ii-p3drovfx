pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// What plays next in the relief Now Playing: the next song big and solid, the rest on glass,
// then the recommendations every queue ends with. Same queue as the other styles
// (MusicPlayer.queue), from the song after the current one. Drag by the handle to reorder;
// Ctrl+↑/↓ moves, Delete removes.
Item {
    id: root
    required property ReliefMap map
    required property NowPlayingSuggestions suggestions
    property point origin: Qt.point(0, 0)       // our corner on the page, for the glass
    readonly property int first: MusicPlayer.currentIndex + 1
    readonly property int upcoming: Math.max(0, MusicPlayer.queue.count - first)
    readonly property int bigHeight: 104
    readonly property int rowHeight: 66
    readonly property int gap: 3

    NowPlayingQueueLength { id: queueLength }
    property int dataVersion: 0
    Connections {
        target: MusicPlayer.queue
        function onDataChanged() { root.dataVersion++; }
        function onRowsMoved() { root.dataVersion++; }
        function onCountChanged() { root.dataVersion++; }
    }

    MusicText {
        id: heading
        height: 48
        verticalAlignment: Text.AlignVCenter
        text: Translation.tr("Up next")
        axes: MusicStyle.axesReliefTitle
        color: MusicStyle.reliefInk
        font.family: MusicStyle.fontTitle
        font.pixelSize: 26
        font.letterSpacing: -0.5
    }
    MusicText {
        anchors.left: heading.right
        anchors.leftMargin: 16
        anchors.right: parent.right
        height: 48
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: queueLength.text
        color: MusicStyle.reliefInk
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }

    // Rows are places in the queue, not songs: when the song changes the list stays, and each
    // place shows the next one.
    ListModel { id: places }
    function syncPlaces(): void {
        while (places.count > root.upcoming) places.remove(places.count - 1);
        while (places.count < root.upcoming) places.append({ place: places.count });
    }
    onUpcomingChanged: root.syncPlaces()
    Component.onCompleted: root.syncPlaces()
    onFirstChanged: {
        list.contentY = list.originY;
        if (MusicStyle.animate) stepUp.restart();
    }
    property real rise: 0
    NumberAnimation { id: stepUp; target: root; property: "rise"; from: root.rowHeight; to: 0; duration: 380; easing.type: Easing.OutQuint }

    function heightAt(i: int): int { return i === 0 ? root.bigHeight : root.rowHeight; }
    function topAt(i: int): int { return i === 0 ? 0 : root.bigHeight + root.gap + (i - 1) * (root.rowHeight + root.gap); }

    // The lifted row follows the hand; the ones it passes step aside by its height.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragStart: 0
    property real dragDy: 0
    property real pointerY: 0
    property bool settling: false
    function beginDrag(i: int, y: real): void {
        wheel.stop();
        root.pointerY = y;
        root.dragStart = y + list.contentY;
        root.dragDy = 0;
        root.dragTo = i;
        root.dragFrom = i;
    }
    function updateDrag(): void {
        const y = root.pointerY + list.contentY;
        root.dragDy = y - root.dragStart;
        const at = y - list.originY;
        const i = at < root.bigHeight ? 0 : 1 + Math.floor((at - root.bigHeight - root.gap) / (root.rowHeight + root.gap));
        root.dragTo = Math.max(0, Math.min(places.count - 1, i));
    }
    function endDrag(): void {
        if (root.dragFrom < 0) return;
        const from = root.dragFrom, to = root.dragTo;
        root.settling = true;
        root.dragFrom = -1;
        root.dragTo = -1;
        root.dragDy = 0;
        if (to !== from) MusicPlayer.queueMove(root.first + from, root.first + to);
        Qt.callLater(() => root.settling = false);
    }
    Timer {
        interval: 16
        repeat: true
        running: root.dragFrom >= 0 && (root.pointerY < MusicStyle.queueAutoScrollBand || root.pointerY > list.height - MusicStyle.queueAutoScrollBand)
        onTriggered: {
            const up = root.pointerY < MusicStyle.queueAutoScrollBand;
            const max = list.originY + Math.max(0, list.contentHeight - list.height);
            list.contentY = Math.max(list.originY, Math.min(max, list.contentY + (up ? -1 : 1) * MusicStyle.queueAutoScrollStep));
            root.updateDrag();
        }
    }
    property int pendingFocus: -1
    function restoreFocus(): void {
        const i = Math.max(0, Math.min(places.count - 1, root.pendingFocus));
        root.pendingFocus = -1;
        list.positionViewAtIndex(i, ListView.Contain);
        (list.itemAtIndex(i) as QueueRow)?.forceActiveFocus();
    }
    function checkMore(): void {
        if (MusicPlayer.queueHasMore && !MusicPlayer.queueLoadingMore && !MusicPlayer.queueMoreError
                && list.height > 0 && list.contentY + list.height * 2 >= list.originY + list.contentHeight)
            MusicPlayer.loadMoreQueue();
    }
    Binding {
        target: root.suggestions
        property: "nearEnd"
        value: list.height > 0 && list.contentY + list.height * 2 >= list.originY + root.topAt(places.count)
    }

    ListView {
        id: list
        y: 54
        width: parent.width
        height: parent.height - y
        model: places
        reuseItems: false
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        onContentYChanged: root.checkMore()
        onContentHeightChanged: Qt.callLater(root.checkMore)
        layer.enabled: true
        layer.effect: ReliefFade { view: list }
        readonly property rect onPage: Qt.rect(root.origin.x, root.origin.y + y, width, height)
        TouchpadScrollHandler {
            id: wheel
            flickable: list
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
            scrollAllowed: root.dragFrom < 0
        }
        delegate: QueueRow {}
        footer: Column {
            width: list.width
            MusicText {
                width: parent.width
                visible: root.upcoming === 0 && !root.suggestions.visibleBlock
                topPadding: 12
                wrapMode: Text.Wrap
                text: MusicPlayer.autoplay && MusicPlayer.autoplayAvailable
                    ? Translation.tr("Nothing queued. Related songs continue after this one")
                    : Translation.tr("Nothing queued after this song")
                color: MusicStyle.reliefInk
                font.pixelSize: 18
                font.weight: Font.DemiBold
            }
            ReliefButton {
                map: root.map
                visible: Boolean(MusicPlayer.queueMoreError) && !MusicPlayer.queueLoadingMore
                symbol: "refresh"
                text: Translation.tr("Try again")
                onClicked: MusicPlayer.loadMoreQueue()
            }
            NowPlayingMore {
                width: parent.width
                view: recommended
                suggestions: root.suggestions
            }
        }
    }
    // Sizes and colours of the recommendations, for NowPlayingMore.
    QtObject {
        id: recommended
        readonly property bool big: false
        readonly property bool narrow: true
        readonly property int rowHeight: root.rowHeight
        readonly property int pitch: root.rowHeight + root.gap
        readonly property int coverSize: 46
        readonly property int coverRadius: 13
        readonly property int titleSize: 18
        readonly property real outer: 32
        readonly property color rowColor: MusicStyle.reliefGlassFlat
        readonly property color rowHover: Qt.tint(MusicStyle.reliefGlassFlat, MusicStyle.reliefHover)
        readonly property color rowActive: Qt.tint(MusicStyle.reliefGlassFlat, MusicStyle.reliefPress)
        readonly property color ink: MusicStyle.reliefInk
        readonly property color sub: MusicStyle.reliefInk
        readonly property color nowBg: MusicStyle.reliefInk
        readonly property color nowInk: MusicStyle.reliefBase
    }

    component QueueRow: AbstractButton {
        id: row
        required property int index
        readonly property bool big: index === 0
        readonly property bool last: index === places.count - 1
        readonly property bool lifted: root.dragFrom === index
        readonly property int at: root.first + index
        readonly property var song: {
            void MusicPlayer.queueVersion;
            void root.dataVersion;
            return at < MusicPlayer.queue.count ? MusicPlayer.queue.get(at) : null;
        }
        readonly property bool unavailable: song?.available === false
        readonly property real lengthMs: Number(song?.durationMs || 0)
        readonly property color ink: big ? MusicStyle.reliefBase : MusicStyle.reliefInk
        readonly property real shift: root.dragFrom < 0 || lifted ? 0
            : index > root.dragFrom && index <= root.dragTo ? -(root.heightAt(root.dragFrom) + root.gap)
            : index < root.dragFrom && index >= root.dragTo ? root.heightAt(root.dragFrom) + root.gap : 0
        readonly property real upper: big || lifted ? 32 : 8
        readonly property real lower: last || lifted ? 32 : 8
        width: list.width
        height: root.heightAt(index) + root.gap
        padding: 0
        bottomInset: root.gap
        bottomPadding: root.gap
        z: lifted ? 2 : 0
        hoverEnabled: true
        transform: Translate {
            y: (row.lifted ? root.dragDy : row.shift) + (row.big ? 0 : root.rise)
            Behavior on y {
                enabled: MusicStyle.animate && !row.lifted && !root.settling && root.dragFrom >= 0
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }
        Accessible.role: Accessible.ListItem
        Accessible.name: [song?.title, MusicStore.subtitle(song)].filter(Boolean).join(", ")
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        onClicked: {
            if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
            else MusicPlayer.selectTrack(at);
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: point => {
                const p = row.mapToItem(null, point.position.x, point.position.y);
                MusicStore.openMenu("queue", row.song, null, p.x, p.y, row.at);
            }
        }
        Keys.onMenuPressed: MusicStore.openMenu("queue", song, row, 0, 0, at)
        Keys.onPressed: event => {
            const step = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
            if (event.key === Qt.Key_Delete) {
                root.pendingFocus = index;
                MusicPlayer.queueRemove(at);
            } else if (step && (event.modifiers & Qt.ControlModifier)) {
                const to = index + step;
                if (to < 0 || to >= places.count) return;
                root.pendingFocus = to;
                MusicPlayer.queueMove(at, root.first + to);
            } else {
                return;
            }
            Qt.callLater(root.restoreFocus);
            event.accepted = true;
        }

        background: Item {
            ReliefGlass {
                anchors.fill: parent
                visible: !row.big
                map: root.map
                target: list.onPage
                topLeft: row.upper
                topRight: row.upper
                bottomRight: row.lower
                bottomLeft: row.lower
            }
            Rectangle {
                anchors.fill: parent
                topLeftRadius: row.upper
                topRightRadius: row.upper
                bottomRightRadius: row.lower
                bottomLeftRadius: row.lower
                color: row.big ? (row.down || row.lifted ? Qt.tint(MusicStyle.reliefInk, Qt.alpha(MusicStyle.reliefBase, 0.18))
                        : row.hovered || row.visualFocus ? Qt.tint(MusicStyle.reliefInk, Qt.alpha(MusicStyle.reliefBase, 0.1)) : MusicStyle.reliefInk)
                    : row.down || row.lifted ? MusicStyle.reliefPress : row.hovered || row.visualFocus ? MusicStyle.reliefHover : "transparent"
                MusicFocusRing {
                    active: row.visualFocus
                    inset: true
                    radiusValue: row.upper
                    ringColor: row.ink
                }
            }
        }
        contentItem: Item {
            // Small covers sit on the axis of the big one, and so do the titles beside them.
            MusicCover {
                x: row.big ? 12 : 29
                anchors.verticalCenter: parent.verticalCenter
                size: row.big ? 80 : 46
                radius: row.big ? 22 : 13
                url: row.song?.coverUrl || row.song?.thumbnail || ""
                fallbackBackground: MusicStyle.colTertiaryContainer
                fallbackColor: MusicStyle.colOnTertiaryContainer
            }
            Column {
                x: 108
                width: length.x - x - 16
                anchors.verticalCenter: parent.verticalCenter
                opacity: row.unavailable ? 0.6 : 1
                MusicText {
                    width: parent.width
                    text: row.song?.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: row.ink
                    axes: row.big ? MusicStyle.axesReliefTitle : MusicStyle.axesReliefText
                    font.family: MusicStyle.fontTitle
                    font.pixelSize: row.big ? 30 : 18
                    font.letterSpacing: row.big ? -0.3 : -0.18
                    lineHeightMode: Text.FixedHeight
                    lineHeight: row.big ? 36 : 23
                }
                MusicText {
                    width: parent.width
                    text: MusicStore.subtitle(row.song) || Translation.tr("Unknown artist")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: row.ink
                    font.pixelSize: row.big ? 16 : 14
                    font.weight: Font.Medium
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 20
                }
            }
            MusicText {
                id: length
                anchors.right: grip.left
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: row.lengthMs > 0 ? MusicStyle.formatTime(row.lengthMs) : ""
                color: row.ink
                font.pixelSize: 15
                font.weight: MusicStyle.textTitleRowWeight
                font.features: MusicStyle.tabular
            }
            Item {
                id: grip
                width: 44
                height: parent.height
                anchors.right: parent.right
                anchors.rightMargin: 10
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "drag_indicator"
                    size: 22
                    color: row.ink
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    function listY(mouse): real { return mapToItem(list, mouse.x, mouse.y).y; }
                    onPressed: mouse => root.beginDrag(row.index, listY(mouse))
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        root.pointerY = listY(mouse);
                        root.updateDrag();
                    }
                    onReleased: root.endDrag()
                    onCanceled: root.endDrag()
                }
            }
        }
    }
}

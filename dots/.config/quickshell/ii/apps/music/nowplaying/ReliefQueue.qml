pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// What plays in the relief Now Playing: previously played songs sit dimmed above the
// current one (like Classic), the next song is big and solid, the rest on glass, then
// the recommendations every queue ends with. Same queue as the other styles
// (MusicPlayer.queue). Drag by the handle to reorder; Ctrl+↑/↓ moves, Delete removes.
Item {
    id: root
    required property ReliefMap map
    required property NowPlayingSuggestions suggestions
    property point origin: Qt.point(0, 0)       // our corner on the page, for the glass
    readonly property int current: MusicPlayer.currentIndex
    readonly property int first: root.current + 1
    readonly property int total: MusicPlayer.queue.count
    readonly property int upcoming: Math.max(0, root.total - root.first)
    readonly property int historyCount: root.current > 0 ? root.current : 0
    readonly property int bigHeight: 104
    readonly property int rowHeight: 66
    readonly property int gap: 3
    readonly property int sectionHeaderHeight: 30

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

    // Rows mirror the whole MusicPlayer.queue (0..count-1) so history stays scrollable above.
    ListModel { id: places }
    function syncPlaces(): void {
        while (places.count > root.total) places.remove(places.count - 1);
        while (places.count < root.total) places.append({ place: places.count });
    }
    onTotalChanged: root.syncPlaces()
    Component.onCompleted: {
        root.syncPlaces();
        Qt.callLater(root.recenter, false);
    }

    function headerFor(i: int): var {
        if (i === 0 && root.current > 0)
            return { kind: "history", label: Translation.tr("History"), count: String(root.historyCount) };
        if (i === root.current && root.current >= 0)
            return { kind: "current", label: Translation.tr("Now playing"), count: "" };
        if (i === root.first && root.first > 0 && root.upcoming > 0)
            return { kind: "upNext", label: Translation.tr("Up next"), count: String(root.upcoming) };
        return null;
    }
    function hasHeaderAt(i: int): bool { return root.headerFor(i) !== null; }
    function cardHeightAt(i: int): int { return i === root.first ? root.bigHeight : root.rowHeight; }
    function heightAt(i: int): int { return (root.hasHeaderAt(i) ? root.sectionHeaderHeight : 0) + root.cardHeightAt(i) + root.gap; }
    function topAt(i: int): int {
        const clamped = Math.max(0, Math.min(i, places.count));
        let y = clamped * (root.rowHeight + root.gap);
        if (root.first >= 0 && root.first < clamped) y += root.bigHeight - root.rowHeight;
        if (root.current > 0 && 0 < clamped) y += root.sectionHeaderHeight;
        if (root.current >= 0 && root.current < clamped) y += root.sectionHeaderHeight;
        if (root.first > 0 && root.upcoming > 0 && root.first < clamped) y += root.sectionHeaderHeight;
        return y;
    }
    function indexAtY(y: real): int {
        if (places.count <= 0) return 0;
        if (y <= 0) return 0;
        for (let i = 0; i < places.count; i++) {
            if (y < root.topAt(i + 1)) return i;
        }
        return places.count - 1;
    }

    // Follows playback (keeping 1 history row above the current song like Classic) until scrolled.
    property bool follow: true
    function followTarget(): real {
        if (places.count === 0 || list.height <= 0) return list.originY;
        const anchorIdx = root.current >= 0 ? Math.max(0, root.current - 1) : 0;
        const to = list.originY + root.topAt(anchorIdx);
        const maxY = list.originY + Math.max(0, list.contentHeight - list.height);
        return Math.max(list.originY, Math.min(to, maxY));
    }
    function recenter(animated: bool): void {
        if (places.count === 0 || list.height <= 0) return;
        wheel.stop();
        const to = root.followTarget();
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
        duration: 380
        easing.type: Easing.OutQuint
    }
    onCurrentChanged: if (root.follow) Qt.callLater(root.recenter, true)

    // The lifted row follows the hand; the ones it passes step aside by its height.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragStart: 0
    property real dragDy: 0
    property real pointerY: 0
    property bool settling: false
    function beginDrag(i: int, y: real): void {
        wheel.stop();
        followAnim.stop();
        root.follow = false;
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
        root.dragTo = root.indexAtY(at);
    }
    function endDrag(): void {
        if (root.dragFrom < 0) return;
        const from = root.dragFrom, to = root.dragTo;
        root.settling = true;
        root.dragFrom = -1;
        root.dragTo = -1;
        root.dragDy = 0;
        if (to !== from) MusicPlayer.queueMove(from, to);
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
        if (places.count === 0) { root.pendingFocus = -1; return; }
        const i = Math.max(0, Math.min(places.count - 1, root.pendingFocus));
        root.pendingFocus = -1;
        list.positionViewAtIndex(i, ListView.Contain);
        (list.itemAtIndex(i) as QueueRow)?.focusRow();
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
        onContentHeightChanged: {
            if (root.follow) Qt.callLater(root.recenter, false);
            Qt.callLater(root.checkMore);
        }
        onHeightChanged: {
            if (root.follow) Qt.callLater(root.recenter, false);
            Qt.callLater(root.checkMore);
        }
        onMovementStarted: {
            followAnim.stop();
            root.follow = false;
        }
        layer.enabled: true
        layer.effect: ReliefFade { view: list }
        readonly property rect onPage: Qt.rect(root.origin.x, root.origin.y + y, width, height)
        TouchpadScrollHandler {
            id: wheel
            flickable: list
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
            scrollAllowed: root.dragFrom < 0
            onScrolled: {
                followAnim.stop();
                root.follow = false;
            }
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

    component QueueRow: Item {
        id: slot
        required property int index
        readonly property var secHeader: root.headerFor(index)
        readonly property bool hasHeader: secHeader !== null
        readonly property real headerOffset: hasHeader ? root.sectionHeaderHeight : 0
        readonly property bool played: index < root.current
        readonly property bool isCurrent: index === root.current
        readonly property bool big: index === root.first
        readonly property bool sectionFirst: index === 0 || hasHeader
        readonly property bool sectionLast: index === places.count - 1 || root.hasHeaderAt(index + 1)
        readonly property bool lifted: root.dragFrom === index
        readonly property int at: index
        readonly property var song: {
            void MusicPlayer.queueVersion;
            void root.dataVersion;
            return at < MusicPlayer.queue.count ? MusicPlayer.queue.get(at) : null;
        }
        readonly property bool unavailable: song?.available === false
        readonly property real lengthMs: Number(song?.durationMs || 0)
        readonly property color ink: big ? MusicStyle.reliefBase : MusicStyle.reliefInk
        readonly property real shift: root.dragFrom < 0 || lifted ? 0
            : index > root.dragFrom && index <= root.dragTo ? -(root.cardHeightAt(root.dragFrom) + root.gap)
            : index < root.dragFrom && index >= root.dragTo ? root.cardHeightAt(root.dragFrom) + root.gap : 0
        readonly property real upper: big || sectionFirst || lifted ? 32 : 8
        readonly property real lower: sectionLast || lifted ? 32 : 8
        function focusRow(): void { row.forceActiveFocus(); }

        width: list.width
        height: headerOffset + root.cardHeightAt(index) + root.gap
        z: lifted ? 2 : 0

        Item {
            visible: slot.hasHeader
            width: parent.width
            height: slot.headerOffset
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                MusicIcon {
                    visible: slot.secHeader?.kind === "current"
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "graphic_eq"
                    size: 16
                    color: MusicStyle.reliefInk
                }
                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: slot.secHeader?.label || ""
                    color: MusicStyle.reliefInk
                    opacity: slot.secHeader?.kind === "current" ? 0.95 : 0.7
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 0.7
                    font.capitalization: Font.AllUppercase
                }
            }
            MusicText {
                visible: Boolean(slot.secHeader?.count)
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: slot.secHeader?.count || ""
                color: MusicStyle.reliefInk
                opacity: 0.65
                font.pixelSize: 12
                font.weight: Font.Bold
                font.features: MusicStyle.tabular
            }
        }

        AbstractButton {
            id: row
            y: slot.headerOffset
            width: parent.width
            height: root.cardHeightAt(slot.index)
            padding: 0
            hoverEnabled: true
            opacity: slot.played && !row.hovered && !row.visualFocus && !slot.lifted ? MusicStyle.npPlayedOpacity : 1
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: 180 }
            }
            transform: Translate {
                y: slot.lifted ? root.dragDy : slot.shift
                Behavior on y {
                    enabled: MusicStyle.animate && !slot.lifted && !root.settling && root.dragFrom >= 0
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }
            Accessible.role: Accessible.ListItem
            Accessible.name: [slot.song?.title, MusicStore.subtitle(slot.song)].filter(Boolean).join(", ")
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: {
                if (slot.unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
                else {
                    root.follow = true;
                    MusicPlayer.selectTrack(slot.at);
                    Qt.callLater(root.recenter, true);
                }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => {
                    const p = row.mapToItem(null, point.position.x, point.position.y);
                    MusicStore.openMenu("queue", slot.song, null, p.x, p.y, slot.at);
                }
            }
            Keys.onMenuPressed: MusicStore.openMenu("queue", slot.song, row, 0, 0, slot.at)
            Keys.onPressed: event => {
                const step = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
                if (event.key === Qt.Key_Delete) {
                    root.pendingFocus = slot.index;
                    MusicPlayer.queueRemove(slot.at);
                } else if (step && (event.modifiers & Qt.ControlModifier)) {
                    const to = slot.index + step;
                    if (to < 0 || to >= places.count) return;
                    root.pendingFocus = to;
                    MusicPlayer.queueMove(slot.at, to);
                } else {
                    return;
                }
                Qt.callLater(root.restoreFocus);
                event.accepted = true;
            }

            background: Item {
                ReliefGlass {
                    anchors.fill: parent
                    visible: !slot.big
                    map: root.map
                    target: list.onPage
                    topLeft: slot.upper
                    topRight: slot.upper
                    bottomRight: slot.lower
                    bottomLeft: slot.lower
                }
                Rectangle {
                    anchors.fill: parent
                    topLeftRadius: slot.upper
                    topRightRadius: slot.upper
                    bottomRightRadius: slot.lower
                    bottomLeftRadius: slot.lower
                    color: slot.big ? (row.down || slot.lifted ? Qt.tint(MusicStyle.reliefInk, Qt.alpha(MusicStyle.reliefBase, 0.18))
                            : row.hovered || row.visualFocus ? Qt.tint(MusicStyle.reliefInk, Qt.alpha(MusicStyle.reliefBase, 0.1)) : MusicStyle.reliefInk)
                        : row.down || slot.lifted ? MusicStyle.reliefPress : row.hovered || row.visualFocus ? MusicStyle.reliefHover : "transparent"
                    MusicFocusRing {
                        active: row.visualFocus
                        inset: true
                        radiusValue: slot.upper
                        ringColor: slot.ink
                    }
                }
            }
            contentItem: Item {
                // Small covers sit on the axis of the big one, and so do the titles beside them.
                MusicCover {
                    x: slot.big ? 12 : 29
                    anchors.verticalCenter: parent.verticalCenter
                    size: slot.big ? 80 : 46
                    radius: slot.big ? 22 : 13
                    url: slot.song?.coverUrl || slot.song?.thumbnail || ""
                    fallbackBackground: MusicStyle.colTertiaryContainer
                    fallbackColor: MusicStyle.colOnTertiaryContainer
                }
                Column {
                    x: 108
                    width: length.x - x - 16
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: slot.unavailable ? 0.6 : 1
                    MusicText {
                        width: parent.width
                        text: slot.song?.title || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: slot.ink
                        axes: slot.big ? MusicStyle.axesReliefTitle : MusicStyle.axesReliefText
                        font.family: MusicStyle.fontTitle
                        font.pixelSize: slot.big ? 30 : 18
                        font.letterSpacing: slot.big ? -0.3 : -0.18
                        lineHeightMode: Text.FixedHeight
                        lineHeight: slot.big ? 36 : 23
                    }
                    MusicText {
                        width: parent.width
                        text: MusicStore.subtitle(slot.song) || Translation.tr("Unknown artist")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: slot.ink
                        font.pixelSize: slot.big ? 16 : 14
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
                    text: slot.lengthMs > 0 ? MusicStyle.formatTime(slot.lengthMs) : ""
                    color: slot.ink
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
                        color: slot.ink
                    }
                    MouseArea {
                        anchors.fill: parent
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        function listY(mouse): real { return mapToItem(list, mouse.x, mouse.y).y; }
                        onPressed: mouse => root.beginDrag(slot.index, listY(mouse))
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
}

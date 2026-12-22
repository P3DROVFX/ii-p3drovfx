pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// The queue of the marquee and curtain Now Playing, opened on what plays next. Songs keep their
// place when another one plays: the list only glides up, with the played ones above and the
// recommendations after the last. `big` is the marquee's size. Drag by the handle to reorder;
// Ctrl+↑/↓ moves, Delete removes.
ListView {
    id: root
    required property NowPlayingSuggestions suggestions
    property bool big: false
    property color rowColor: MusicStyle.colLayer2
    property color rowHover: MusicStyle.colLayer2Hover
    property color rowActive: MusicStyle.colLayer2Active
    property color ink: MusicStyle.colOnSurface
    property color sub: MusicStyle.colSubtext
    property color nowBg: MusicStyle.marqueeBg      // the song playing
    property color nowInk: MusicStyle.marqueeInk
    property real outer: big ? 28 : MusicStyle.trackGroupRadius
    readonly property int current: MusicPlayer.currentIndex
    readonly property bool narrow: width < 680
    readonly property int gap: 3

    readonly property int rowHeight: big ? (narrow ? 70 : 76) : 64
    readonly property int coverSize: big ? (narrow ? 54 : 60) : 44
    readonly property int coverRadius: big ? 16 : 12
    readonly property int titleSize: big ? (narrow ? 26 : 42) : 15
    readonly property int pitch: rowHeight + gap

    // Header line: how many songs, and how long when every length is known.
    readonly property string summary: {
        void MusicPlayer.queueVersion;
        const tail = Array.isArray(MusicPlayer.windowTail) ? MusicPlayer.windowTail : [];
        let songs = tail.length, ms = 0, known = true;
        const add = row => {
            const d = Number(row?.durationMs || 0);
            if (d > 0) ms += d; else known = false;
        };
        tail.forEach(add);
        for (let i = root.current + 1; i < MusicPlayer.queue.count; i++) {
            songs++;
            add(MusicPlayer.queue.get(i));
        }
        if (songs === 0) return "";
        const more = MusicPlayer.queueHasMore;
        const label = songs === 1 && !more ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(songs + (more ? "+" : ""));
        return known && !more ? label + " · " + MusicStyle.longDuration(Math.round(ms / 1000)) : label;
    }
    readonly property bool nothingNext: count === 0 || current >= count - 1
    function openSleep(anchor): void {
        const options = [0, -1, 15, 30, 45, 60];
        MusicStore.openActions([options.map(m => ({
            label: m === 0 ? Translation.tr("Off") : m < 0 ? Translation.tr("End of track") : Translation.tr("%1m").arg(m),
            checked: m === 0 ? !MusicStore.sleepActive : m < 0 ? MusicStore.sleepAtTrackEnd : false,
            run: () => MusicStore.setSleepTimer(m)
        }))], anchor);
    }

    clip: true
    spacing: 0
    model: MusicPlayer.queue
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    ScrollBar.vertical: MusicScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
        scrollAllowed: root.dragFrom < 0
        onScrolled: root.letGo()
    }
    // The song after the current one sits at the top, until the list is scrolled by hand.
    property bool follow: true
    // Counted, not contentHeight: that one is an estimate that moves as the list scrolls.
    readonly property real fullHeight: root.count * root.pitch + (root.footerItem?.height ?? 0)
    onFullHeightChanged: Qt.callLater(root.recenter, false)
    function recenter(animated: bool): void {
        if (!root.follow || root.count === 0 || root.height <= 0 || root.dragFrom >= 0) return;
        const end = root.originY + Math.max(0, root.fullHeight - root.height);
        const to = Math.max(root.originY, Math.min(end, root.originY + (root.current + 1) * root.pitch));
        if (animated && MusicStyle.animate && Math.abs(to - root.contentY) > 1) {
            glide.to = to;
            glide.restart();
        } else if (!glide.running) {
            root.contentY = to;
        } else if (Math.abs(glide.to - to) > 1) {
            glide.to = to;
            glide.restart();
        }
    }
    NumberAnimation {
        id: glide
        target: root
        property: "contentY"
        duration: MusicStyle.motion.duration
        easing.type: MusicStyle.motion.type
        easing.bezierCurve: MusicStyle.motion.bezierCurve
    }
    function letGo(): void {
        glide.stop();
        root.follow = false;
    }
    onMovementStarted: root.letGo()
    onCurrentChanged: {
        scrollHandler.stop();
        root.follow = true;
        Qt.callLater(root.recenter, true);
    }
    onHeightChanged: Qt.callLater(root.recenter, false)
    // By the songs alone: what follows them depends on this.
    readonly property bool nearEnd: height > 0 && contentY + height * 2 >= originY + count * pitch
    Binding { target: root.suggestions; property: "nearEnd"; value: root.nearEnd }
    function checkMore(): void {
        if (MusicPlayer.queueHasMore && !MusicPlayer.queueLoadingMore && !MusicPlayer.queueMoreError
                && root.height > 0 && root.contentY + root.height * 2 >= root.originY + root.contentHeight)
            MusicPlayer.loadMoreQueue();
    }
    onContentYChanged: root.checkMore()
    onContentHeightChanged: Qt.callLater(root.checkMore)
    Component.onCompleted: {
        Qt.callLater(root.recenter, false);
        Qt.callLater(root.checkMore);
    }

    // Reorder: the lifted row follows the hand, the rows it passes step aside.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragStart: 0
    property real dragDy: 0
    property real pointerY: 0
    property bool settling: false
    function indexAtY(y: real): int {
        const at = Math.floor((y - root.originY) / root.pitch);
        return Math.max(root.current + 1, Math.min(root.count - 1, at));
    }
    function beginDrag(index: int, y: real): void {
        scrollHandler.stop();
        root.letGo();
        root.pointerY = y;
        root.dragStart = y + root.contentY;
        root.dragDy = 0;
        root.dragTo = index;
        root.dragFrom = index;
    }
    function updateDrag(): void {
        root.dragDy = root.pointerY + root.contentY - root.dragStart;
        root.dragTo = root.indexAtY(root.pointerY + root.contentY);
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
        running: root.dragFrom >= 0 && (root.pointerY < MusicStyle.queueAutoScrollBand || root.pointerY > root.height - MusicStyle.queueAutoScrollBand)
        onTriggered: {
            const up = root.pointerY < MusicStyle.queueAutoScrollBand;
            const max = root.originY + Math.max(0, root.contentHeight - root.height);
            root.contentY = Math.max(root.originY, Math.min(max, root.contentY + (up ? -1 : 1) * MusicStyle.queueAutoScrollStep));
            root.updateDrag();
        }
    }

    property int pendingFocus: -1
    function restoreFocus(): void {
        const i = Math.max(root.current + 1, Math.min(root.count - 1, root.pendingFocus));
        root.pendingFocus = -1;
        root.positionViewAtIndex(i, ListView.Contain);
        root.itemAtIndex(i)?.focusRow();
    }

    delegate: Item {
        id: slot
        required property int index
        required property var model
        readonly property bool lifted: root.dragFrom === index
        readonly property real shift: root.dragFrom < 0 || slot.lifted ? 0
            : index > root.dragFrom && index <= root.dragTo ? -root.pitch
            : index < root.dragFrom && index >= root.dragTo ? root.pitch : 0
        function focusRow(): void { rowLoader.item?.forceActiveFocus(); }
        width: root.width
        height: root.pitch
        z: slot.lifted ? 2 : 0
        transform: Translate {
            y: slot.lifted ? root.dragDy : slot.shift
            Behavior on y {
                enabled: MusicStyle.animate && !slot.lifted && !root.settling
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }

        Loader {
            id: rowLoader
            width: parent.width
            sourceComponent: NowPlayingUpNextRow {
                view: root
                song: slot.model
                index: slot.index
                playing: slot.index === root.current
                played: slot.index < root.current
                first: slot.index === 0
                last: slot.index === root.count - 1
                lifted: slot.lifted
                onChosen: playing ? MusicPlayer.togglePlay() : MusicPlayer.selectTrack(slot.index)
                Keys.onPressed: event => {
                    const step = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
                    if (event.key === Qt.Key_Delete) {
                        root.pendingFocus = slot.index;
                        MusicPlayer.queueRemove(slot.index);
                    } else if (step && (event.modifiers & Qt.ControlModifier)) {
                        const to = slot.index + step;
                        if (slot.index <= root.current || to <= root.current || to >= root.count) return;
                        root.pendingFocus = to;
                        MusicPlayer.queueMove(slot.index, to);
                    } else {
                        return;
                    }
                    Qt.callLater(root.restoreFocus);
                    event.accepted = true;
                }
            }
        }
    }

    component Retry: NowPlayingStageButton {
        anchors.horizontalCenter: parent.horizontalCenter
        implicitHeight: 40
        symbol: "refresh"
        text: Translation.tr("Try again")
        bg: root.rowColor
        bgHover: root.rowHover
        bgActive: root.rowActive
        ink: root.ink
    }
    component Note: MusicText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        topPadding: 14
        bottomPadding: 14
        color: root.sub
        font.pixelSize: MusicStyle.textBodySize
    }

    // The end of the queue, then the recommendations that play after it.
    footer: Column {
        id: tail
        readonly property bool moreFailed: Boolean(MusicPlayer.queueMoreError) && !MusicPlayer.queueLoadingMore
        readonly property string status: MusicPlayer.queueLoadingMore ? Translation.tr("Loading more")
            : MusicPlayer.queueHasMore || moreFailed || root.count === 0 || (MusicPlayer.repeatMode || "off") !== "off" ? ""
            : !MusicPlayer.autoplayAvailable ? Translation.tr("End of the queue")
            : !MusicPlayer.autoplay ? Translation.tr("End of the queue · turn on autoplay to continue") : ""
        width: root.width
        Note {
            visible: text.length > 0
            text: tail.status
        }
        Retry {
            visible: tail.moreFailed
            onClicked: MusicPlayer.loadMoreQueue()
        }
        NowPlayingMore {
            width: parent.width
            view: root
            suggestions: root.suggestions
        }
        Item { width: 1; height: 16 }
    }

    MusicText {
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 420)
        visible: root.nothingNext && !root.suggestions.visibleBlock
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: MusicPlayer.autoplay && MusicPlayer.autoplayAvailable
            ? Translation.tr("Nothing queued. Related songs continue after this one")
            : Translation.tr("Nothing queued after this song")
        color: root.sub
        font.pixelSize: MusicStyle.textTitleRowSize
        font.weight: Font.DemiBold
    }
}

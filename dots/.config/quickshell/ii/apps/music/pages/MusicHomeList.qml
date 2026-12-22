pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// Base of the three homes: the page's own opening blocks (`base`), then the endless feed.
// The model only counts slots, so blocks added at the end never rebuild the ones on screen.
ListView {
    id: root
    property string look: "rail"
    property bool narrow: false
    // What floats over the page's edges; the page's header leaves topInset free.
    property real topInset: 0
    property real bottomInset: 0
    // Where "Back to top" goes: above the edge blur when there is one.
    property Item overlay: root
    property string status: MusicStore.homeStatus
    property var base: []
    readonly property bool ready: status === "ready" || status === "partial"
    readonly property MusicHomeFeed feed: MusicStore.homeFeed
    readonly property var blocks: ready ? base.concat(feed.blocks) : []

    // Component for one of the page's own blocks; null = draw it as a feed block.
    property var componentFor: (block, index) => null
    // Shelf treatment for one of the page's own shelves.
    property var variantFor: (block, index) => ""

    model: ListModel { id: slots }
    function syncSlots(): void {
        while (slots.count > blocks.length) slots.remove(slots.count - 1);
        while (slots.count < blocks.length) slots.append({ slot: slots.count });
        tryRestore();
        Qt.callLater(checkMore);
    }
    onBlocksChanged: syncSlots()

    clip: true
    boundsBehavior: Flickable.DragOverBounds   // pulling at the top refreshes
    cacheBuffer: height / 2
    ScrollBar.vertical: MusicScrollBar {
        topPadding: root.topInset
        bottomPadding: root.bottomInset
    }
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }

    // ── Pull to refresh: drag the page down at the top and let go ────────────
    readonly property bool canPull: ready && !MusicStore.homeRefreshing && !MusicStore.onlineLoadInFlight
    readonly property real pull: canPull && dragging ? Math.min(1, Math.max(0, -verticalOvershoot) / MusicStyle.pullDistance) : 0
    property bool armed: false
    onPullChanged: if (dragging) armed = pull >= 1
    onDraggingChanged: {
        if (dragging) return;
        const go = armed;
        armed = false;
        if (go) MusicStore.refreshHome();
    }
    MaterialLoadingIndicator {
        parent: root.overlay
        z: 6
        readonly property bool working: MusicStore.homeRefreshing
        readonly property real reveal: working ? 1 : root.pull
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.topInset + MusicStyle.gap - (1 - reveal) * (height + MusicStyle.gap)
        opacity: Math.min(1, reveal * 2)
        visible: opacity > 0
        loading: working
        pullProgress: root.pull / 2
        implicitSize: MusicStyle.pullIndicator
        color: root.armed || working ? MusicStyle.colPrimary : MusicStyle.colFloatingPrimaryContainer
        shapeColor: root.armed || working ? MusicStyle.colOnPrimary : MusicStyle.colOnPrimaryContainer
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        // While held it follows the hand; only the way back is animated.
        Behavior on y {
            enabled: MusicStyle.animate && !root.dragging
            NumberAnimation {
                duration: MusicStyle.motion.duration
                easing.type: MusicStyle.motion.type
                easing.bezierCurve: MusicStyle.motion.bezierCurve
            }
        }
        Behavior on opacity {
            enabled: MusicStyle.animate && !root.dragging
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
    }

    // ── Endless loading ──────────────────────────────────────────────────────
    function checkMore(): void {
        if (ready && blocks.length && !feed.loading && !feed.failed && !feed.ended
                && contentY + height * (1 + MusicStyle.feedAhead) >= originY + contentHeight)
            feed.more();
    }
    onContentYChanged: checkMore()
    // The real home replaces the saved one only while the user is still at the top.
    readonly property bool away: contentY - originY > MusicStyle.gapHuge
    onAwayChanged: MusicStore.homeScrolled = away
    onContentHeightChanged: Qt.callLater(checkMore)
    onHeightChanged: Qt.callLater(checkMore)
    Connections {
        target: root.feed
        function onLoadingChanged() { if (!root.feed.loading) Qt.callLater(root.checkMore); }
    }
    Connections {
        target: MusicStore
        function onTastePendingChanged() { Qt.callLater(root.checkMore); }
        function onHomeStaleChanged() { Qt.callLater(root.checkMore); }
    }

    // ── Scroll: kept as block + offset, heights far down the list are only estimates ──
    property var restore: null
    property var captureFn: () => {
        if (root.restore) return root.restore;
        const y = root.contentY - root.originY;
        let index = root.indexAt(1, root.contentY + 1);
        if (index < 0) index = root.indexAt(1, root.contentY + root.spacing + 2);
        const item = index >= 0 ? root.itemAtIndex(index) : null;
        return { scrollY: Math.max(0, y), index: index, offset: item ? root.contentY - item.y : 0 };
    }
    function tryRestore(): void {
        if (!restore || !slots.count) return;
        const at = restore;
        if (at.index > 0 && at.index >= slots.count) return;
        restore = null;
        Qt.callLater(() => {
            scrollHandler.stop();
            if (at.index > 0) {
                root.positionViewAtIndex(at.index, ListView.Beginning);
                root.contentY += at.offset || 0;
            } else root.contentY = root.originY + (at.scrollY || 0);
        });
    }
    function scrollToTop(): void {
        scrollHandler.stop();
        positionViewAtBeginning();
    }
    Component.onCompleted: {
        MusicNav.captureViewFn = captureFn;
        const view = MusicNav.current?.view;
        if (view?.scrollY > 0) restore = view;
        syncSlots();
    }
    // Destruction can land after the next page registered: only clear our own.
    Component.onDestruction: {
        if (MusicNav.captureViewFn === captureFn) MusicNav.captureViewFn = null;
        if (away) MusicStore.homeScrolled = false;
    }

    delegate: Loader {
        id: cell
        required property int index
        property var block: null
        // Same content = same block: a longer feed must not touch the ones already drawn, nor a
        // refreshed home the sections that did not change.
        function refresh(): void {
            const next = root.blocks[index] ?? null;
            if (next === block || same(next, block)) return;
            block = next;
        }
        function same(a, b): bool {
            if (!a || !b) return false;
            const keys = Object.keys(a);
            return keys.length === Object.keys(b).length && keys.every(k => a[k] === b[k]);
        }
        readonly property var own: block && index < root.base.length ? root.componentFor(block, index) : null
        width: root.width
        Component.onCompleted: refresh()
        onIndexChanged: refresh()
        Connections {
            target: root
            function onBlocksChanged() { cell.refresh(); }
        }
        sourceComponent: !block ? null : own ?? feedBlock
        onLoaded: item.block = Qt.binding(() => cell.block)

        Component {
            id: feedBlock
            HomeFeedBlock {
                look: root.look
                narrow: root.narrow
                variant: cell.index < root.base.length ? root.variantFor(cell.block, cell.index) : ""
                topPadding: Math.max(0, MusicStyle.sectionTop - root.spacing)
            }
        }
    }

    footer: Item {
        width: root.width
        height: root.ready && root.blocks.length ? MusicStyle.statusRowHeight + MusicStyle.gapHuge * 2 : 0
        visible: height > 0
        Loader {
            anchors.centerIn: parent
            active: parent.visible && root.feed.loading
            sourceComponent: MaterialLoadingIndicator {
                loading: true
                implicitSize: MusicStyle.listFooterSpinner
                color: "transparent"
                shapeColor: MusicStyle.colPrimary
            }
        }
        MusicStatusRow {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.feed.failed
            text: Translation.tr("Could not load more")
            onRetry: root.feed.retry()
        }
        MusicButton {
            anchors.centerIn: parent
            visible: root.feed.ended && !root.feed.loading && !root.feed.failed
            kind: "tonal"
            symbol: "refresh"
            label: Translation.tr("Refresh recommendations")
            onClicked: {
                root.scrollToTop();
                MusicStore.reload(MusicStore.homeFilter, true);
            }
        }
    }

    // Outside the content: stays put while the page scrolls.
    MusicButton {
        parent: root.overlay
        z: 5
        readonly property bool shown: root.contentY - root.originY > root.height * MusicStyle.feedTopButtonAfter
        anchors.horizontalCenter: parent.horizontalCenter
        y: shown ? root.topInset + MusicStyle.gap : -height - MusicStyle.gap
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on y {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: MusicStyle.motion.duration
                easing.type: MusicStyle.motion.type
                easing.bezierCurve: MusicStyle.motion.bezierCurve
            }
        }
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        size: MusicStyle.buttonHeightSmall
        symbol: "arrow_upward"
        label: Translation.tr("Back to top")
        onClicked: root.scrollToTop()
    }
}

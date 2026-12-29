pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.music

// Base of every inner page (§9): one ListView, hero and sections in the header, rows as
// delegates, MusicListFooter in the footer. The host recreates the page per route, so
// only the current page is alive; scroll and `view` extras come back from MusicNav.
ListView {
    id: root
    readonly property var args: MusicNav.currentArgs
    readonly property var initialView: MusicNav.current?.view ?? ({})
    property real pendingY: initialView.scrollY || 0
    // Extra state a page wants back (tab, segment…); merged into the nav entry.
    property var viewExtras: ({})
    // Paged query: the next page loads when the end is less than one screen away.
    property MusicQuery pager: null

    // Lists that grow (paged songs, card grids): pages bind `listRows` and read
    // `rowData[index]` in the delegate. A new array on `model` would rebuild the view and
    // throw the scroll back to the top; this only adds or removes rows at the end.
    // Another `rowsKey` (a tab) is another list and starts over.
    property var listRows: []
    property string rowsKey: ""
    property var rowData: []
    property string _syncedKey: ""
    function _sameRow(a, b): bool {
        if (a === b) return true;
        return !!a?.items && !!b?.items && a.offset === b.offset && a.leadingNew === b.leadingNew
            && a.items.length === b.items.length && a.items.every((it, i) => it === b.items[i]);
    }
    function syncRows(): void {
        if (rowsKey !== _syncedKey) {
            _syncedKey = rowsKey;
            rowModel.clear();
            rowData = [];
        }
        const next = Array.from(listRows || []).map((row, i) => _sameRow(row, rowData[i]) ? rowData[i] : row);
        if (rowModel.count > next.length) rowModel.remove(next.length, rowModel.count - next.length);
        rowData = next;
        if (rowModel.count < next.length)
            rowModel.append(Array.from({ length: next.length - rowModel.count }, () => ({ row: 0 })));
    }
    onListRowsChanged: syncRows()
    onRowsKeyChanged: syncRows()
    ListModel { id: rowModel }
    readonly property ListModel rowsModel: rowModel
    model: rowModel

    function checkMore() {
        if (pager && pager.hasMore && !pager.loadingMore && !pager.moreError && pager.status === "ready"
                && contentY + height * 2 >= originY + contentHeight)
            pager.more();
    }
    // A header that changes height (or a new left margin) moves the origin, not the view:
    // a page resting at its top stays there.
    property bool _atTop: true
    function _keepTop(): void {
        if (!root._atTop || root.pendingY > 0 || root.moving) return;
        if (Math.abs(root.contentY - root.originY) > 0.5) root.contentY = root.originY;
    }
    onContentYChanged: {
        root._atTop = root.contentY <= root.originY + 1;
        checkMore();
    }
    onOriginYChanged: root._keepTop()
    onLeftMarginChanged: root.contentX = -root.leftMargin

    // Another layout of the same list (Mix on/off): the header fades in and the rows glide
    // from where they were. Call beginSwitch() right before the change.
    property real switchProgress: 1
    readonly property bool switching: root.switchProgress < 1
    property real _switchHeader: 0
    readonly property real rowShift: root.switching && root.headerItem
        ? (root._switchHeader - root.headerItem.height) * (1 - root.switchProgress) : 0
    function beginSwitch(): void {
        root.scrollToTop();
        if (!MusicStyle.animate) return;
        root._switchHeader = root.headerItem?.height ?? 0;
        switchAnim.restart();
    }
    NumberAnimation {
        id: switchAnim
        target: root
        property: "switchProgress"
        from: 0
        to: 1
        duration: MusicStyle.motionEnter.duration
        easing.type: MusicStyle.motionEnter.type
        easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
    }

    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    reuseItems: true
    cacheBuffer: height / 2
    spacing: MusicStyle.listRowGap
    bottomMargin: MusicStore.homeStyle === "dock" ? MusicStore.dockReserve
        : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    ScrollBar.vertical: MusicScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }

    property var captureFn: () => Object.assign({
        scrollY: root.pendingY > 0 ? root.pendingY : Math.max(0, root.contentY - root.originY)
    }, root.viewExtras)
    Component.onCompleted: {
        MusicNav.captureViewFn = captureFn;
        syncRows();
        restoreTimer.start();
    }
    // Destruction can land after the next page registered: only clear our own.
    Component.onDestruction: if (MusicNav.captureViewFn === captureFn) MusicNav.captureViewFn = null

    readonly property bool waitForLoad: (!MusicSources.online && MusicSources.loading)
        || (pager !== null && pager.status === "loading")

    // Restores once the content is tall enough, or clamps on timeout.
    function tryRestore(clampIfShort) {
        if (pendingY <= 0) return;
        const maxScroll = Math.max(0, contentHeight - height);
        if (contentHeight - height >= pendingY) {
            scrollHandler.stop();
            contentY = originY + pendingY;
            pendingY = 0;
            restoreTimer.stop();
        } else if (clampIfShort && contentHeight > 0) {
            scrollHandler.stop();
            contentY = originY + maxScroll;
            pendingY = 0;
            restoreTimer.stop();
        }
    }
    onMovementStarted: if (pendingY > 0) { pendingY = 0; restoreTimer.stop(); }
    onHeightChanged: tryRestore(false)
    onContentHeightChanged: {
        tryRestore(false);
        Qt.callLater(checkMore);
    }
    onWaitForLoadChanged: {
        if (pendingY <= 0) return;
        if (waitForLoad) restoreTimer.stop();
        else {
            tryRestore(false);
            if (pendingY > 0) {
                Qt.callLater(() => root.tryRestore(false));
                restoreTimer.restart();
            }
        }
    }
    Timer {
        id: restoreTimer
        interval: MusicStyle.restoreTimeout
        onTriggered: {
            if (root.waitForLoad) {
                restart();
                return;
            }
            root.tryRestore(true);
            root.pendingY = 0;
        }
    }

    // Rows being reordered by their handle: delegates read these.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragY: 0
    // Off before the drop: the new order arrives with the rows already in place.
    property bool dragging: false
    function dragRow(index: int, dy: real): void {
        root.dragging = true;
        root.dragFrom = index;
        root.dragTo = Math.max(0, Math.min(root.count - 1, index + Math.round(dy / MusicStyle.mixRowPitch)));
        root.dragY = Math.max(-index * MusicStyle.mixRowPitch, Math.min((root.count - 1 - index) * MusicStyle.mixRowPitch, dy));
    }
    function dropRow(): void {
        root.dragging = false;
        root.dragFrom = -1;
        root.dragTo = -1;
        root.dragY = 0;
    }

    function scrollToTop() {
        scrollHandler.stop();
        positionViewAtBeginning();
    }
}

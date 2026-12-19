pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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

    function checkMore() {
        if (pager && pager.hasMore && !pager.loadingMore && !pager.moreError && pager.status === "ready"
                && contentY + height * 2 >= originY + contentHeight)
            pager.more();
    }
    onContentYChanged: checkMore()

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    reuseItems: true
    cacheBuffer: height / 2
    spacing: MusicStyle.rowGap
    bottomMargin: MusicStore.homeStyle === "dock" ? MusicStyle.contentBottomDock
        : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    ScrollBar.vertical: ScrollBar {}

    property var captureFn: () => Object.assign({ scrollY: root.contentY - root.originY }, root.viewExtras)
    Component.onCompleted: {
        MusicNav.captureViewFn = captureFn;
        restoreTimer.start();
    }
    // Destruction can land after the next page registered: only clear our own.
    Component.onDestruction: if (MusicNav.captureViewFn === captureFn) MusicNav.captureViewFn = null

    // Restores once the content is tall enough, or gives up after a moment.
    function tryRestore() {
        if (pendingY <= 0) return;
        if (contentHeight - height >= pendingY) {
            contentY = originY + pendingY;
            pendingY = 0;
        }
    }
    onContentHeightChanged: {
        tryRestore();
        Qt.callLater(checkMore);
    }
    Timer {
        id: restoreTimer
        interval: MusicStyle.restoreTimeout
        onTriggered: root.pendingY = 0
    }

    function scrollToTop() { positionViewAtBeginning(); }
}

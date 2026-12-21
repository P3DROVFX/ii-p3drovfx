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
    property bool sleepMenuOpen: false
    readonly property int current: MusicPlayer.currentIndex
    readonly property int windowHeadCount: Array.isArray(MusicPlayer.windowHead) ? MusicPlayer.windowHead.length : 0
    readonly property int windowTailCount: Array.isArray(MusicPlayer.windowTail) ? MusicPlayer.windowTail.length : 0
    readonly property int totalCount: Math.max(list.count + root.windowHeadCount + root.windowTailCount, Number(MusicPlayer.queueTotalCount || 0))
    readonly property int globalCurrent: root.current >= 0 ? root.windowHeadCount + root.current : -1
    readonly property int iconOnlyPadX: Math.max(0, Math.round((MusicStyle.buttonHeightSmall - MusicStyle.iconSmall) / 2))
    readonly property real fullControlsWidth: MusicStyle.buttonHeightSmall * 2 + MusicStyle.gapSmall * 3
        + (MusicStyle.buttonPadSmall * 2 + MusicStyle.iconSmall + MusicStyle.buttonGap + Math.ceil(sleepLabelMetrics.advanceWidth))
        + (MusicStyle.buttonPadSmall * 2 + MusicStyle.iconSmall + MusicStyle.buttonGap + Math.ceil(saveLabelMetrics.advanceWidth))
    readonly property bool compactControls: width < root.fullControlsWidth
    readonly property bool autoplayAvailable: MusicPlayer.autoplayAvailable
    readonly property string repeatMode: MusicPlayer.repeatMode || "off"
    readonly property bool repeatActive: root.repeatMode !== "off"
    readonly property bool shuffled: !!MusicPlayer.shuffled
    readonly property int sleepMinutesLeft: Math.max(0, Number(MusicStore.sleepMinutesLeft || 0))
    readonly property string repeatLabel: repeatMode === "one" ? Translation.tr("Repeat one song")
        : repeatMode === "all" ? Translation.tr("Repeat queue")
        : Translation.tr("Repeat off")
    readonly property string shuffleLabel: shuffled
        ? Translation.tr("Shuffle on · restore original order")
        : Translation.tr("Shuffle queue")
    readonly property string sleepLabel: sleepMinutesLeft > 0
        ? Translation.tr("Sleep timer · %1 min left").arg(sleepMinutesLeft)
        : Translation.tr("Sleep timer")
    readonly property var sleepOptions: [0, 15, 30, 45, 60]
    readonly property int sectionHeaderHeight: Math.round(MusicStyle.textCaptionSize + MusicStyle.gap + 2)

    // Single pass over the current queue for section headers, counts and recommendation dedup.
    readonly property var queueMeta: {
        void MusicPlayer.queueVersion;
        void root.current;
        void root.windowHeadCount;
        void root.windowTailCount;
        void MusicPlayer.queueHasMore;
        const queuedIds = ({});
        const curVid = MusicPlayer.current?.videoId || "";
        if (curVid) queuedIds[curVid] = true;
        if (Array.isArray(MusicPlayer.windowHead)) {
            for (let i = 0; i < MusicPlayer.windowHead.length; i++) {
                const v = MusicPlayer.windowHead[i]?.videoId || "";
                if (v) queuedIds[v] = true;
            }
        }
        if (Array.isArray(MusicPlayer.windowTail)) {
            for (let i = 0; i < MusicPlayer.windowTail.length; i++) {
                const v = MusicPlayer.windowTail[i]?.videoId || "";
                if (v) queuedIds[v] = true;
            }
        }
        let chosenNextCount = 0;
        let queueRecCount = 0;
        let firstChosenNextIndex = -1;
        let firstRecIndex = -1;
        const q = MusicPlayer.queue;
        const n = q ? q.count : 0;
        for (let i = 0; i < n; i++) {
            const row = q.get(i);
            const v = row?.videoId || "";
            if (v) queuedIds[v] = true;
            if (i > root.current) {
                if (MusicPlayer.isRecommendation(i)) {
                    queueRecCount++;
                    if (firstRecIndex < 0) firstRecIndex = i;
                } else {
                    chosenNextCount++;
                    if (firstChosenNextIndex < 0) firstChosenNextIndex = i;
                }
            }
        }
        const historyCount = root.current > 0 ? root.current + root.windowHeadCount : 0;
        const headers = ({});
        const headerIndices = [];
        if (root.current > 0) {
            headers[0] = {
                kind: "history",
                label: Translation.tr("History"),
                count: String(historyCount)
            };
            headerIndices.push(0);
        }
        if (root.current >= 0) {
            headers[root.current] = {
                kind: "current",
                label: Translation.tr("Now playing"),
                count: ""
            };
            headerIndices.push(root.current);
        }
        if (firstChosenNextIndex >= 0) {
            const more = MusicPlayer.queueHasMore || root.windowTailCount > 0;
            const totalNext = chosenNextCount + root.windowTailCount;
            headers[firstChosenNextIndex] = {
                kind: "upNext",
                label: Translation.tr("Up next"),
                count: more ? (totalNext + "+") : String(totalNext)
            };
            headerIndices.push(firstChosenNextIndex);
        }
        if (firstRecIndex >= 0) {
            headers[firstRecIndex] = {
                kind: "autoplay",
                label: Translation.tr("Autoplay suggestions"),
                count: String(queueRecCount)
            };
            headerIndices.push(firstRecIndex);
        }
        headerIndices.sort((a, b) => a - b);
        return {
            historyCount: historyCount,
            chosenNextCount: chosenNextCount,
            queueRecCount: queueRecCount,
            firstChosenNextIndex: firstChosenNextIndex,
            firstRecIndex: firstRecIndex,
            headers: headers,
            headerIndices: headerIndices,
            queuedIds: queuedIds
        };
    }

    // Real recommendations block (footer): fetched only when panel is open and queue tail is reached.
    readonly property string seedVideoId: MusicPlayer.current?.videoId || ""
    readonly property string playingSourceKind: MusicSources.sourceKindOf(root.seedVideoId)
    readonly property bool isSourceTrack: root.playingSourceKind !== "online"
    readonly property bool isServerTrack: root.playingSourceKind.startsWith("jf-")
    readonly property bool seedServerOffline: root.isServerTrack
        && Boolean(MusicSources.serverById(root.playingSourceKind)?.offline)
    readonly property bool queueTailComplete: !MusicPlayer.queueHasMore && root.windowTailCount === 0
    readonly property bool privacyReady: Boolean(MusicStore.sessionPrivacyReady)
    readonly property bool isPrivate: Boolean(MusicStore.sessionPrivate)
    readonly property bool panelActive: root.visible
        && MusicPlayer.windowVisible
        && Boolean(MusicStore.nowPlayingOpen)
        && MusicStore.nowPlayingTab === "queue"
    readonly property bool recLoading: MusicPlayer.queueRecLoading && MusicPlayer.queueRecQueueSerial === MusicPlayer.queueSerial
    readonly property string recError: MusicPlayer.queueRecQueueSerial === MusicPlayer.queueSerial ? MusicPlayer.queueRecError : ""
    readonly property bool recLoadedForQueue: MusicPlayer.queueRecLoaded && MusicPlayer.queueRecQueueSerial === MusicPlayer.queueSerial
    readonly property var rawRecommendations: MusicPlayer.queueRecQueueSerial === MusicPlayer.queueSerial ? MusicPlayer.queueRecRaw : []

    readonly property var recommendations: {
        const src = Array.isArray(root.rawRecommendations) ? root.rawRecommendations : [];
        const queued = root.queueMeta.queuedIds;
        const seen = ({});
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const item = src[i];
            const vid = String(item?.videoId || "");
            if (!vid || queued[vid] || seen[vid]) continue;
            seen[vid] = true;
            out.push(item);
            if (out.length >= 10) break;
        }
        return out;
    }

    readonly property bool footerInView: list.height > 0
        && root.panelActive
        && root.queueTailComplete
        && list.count > 0
        && (list.contentHeight <= list.height
            || (list.contentY + list.height >= list.queueContentEnd() - 24))

    function maybeFetchRecommendations(force: bool): void {
        if (!root.panelActive || !root.privacyReady || root.isPrivate
                || !root.seedVideoId || list.count === 0
                || !root.queueTailComplete || root.seedServerOffline)
            return;
        if (!force && !root.footerInView)
            return;
        const exhausted = root.recLoadedForQueue
            && root.rawRecommendations.length > 0
            && root.recommendations.length === 0;
        if (!force && root.recLoadedForQueue && !exhausted)
            return;
        MusicPlayer.fetchQueueRecommendations(force, root.seedVideoId, root.isSourceTrack, root.playingSourceKind, exhausted);
    }

    onRecommendationsChanged: {
        if (root.recommendations.length === 0
                && root.rawRecommendations.length > 0
                && root.recLoadedForQueue
                && !root.recLoading) {
            Qt.callLater(() => root.maybeFetchRecommendations(false));
        }
    }
    onSeedServerOfflineChanged: {
        if (root.seedServerOffline) {
            MusicPlayer.cancelQueueRecommendationsRequest();
        } else {
            Qt.callLater(() => root.maybeFetchRecommendations(false));
        }
    }
    onQueueTailCompleteChanged: if (root.queueTailComplete) Qt.callLater(() => root.maybeFetchRecommendations(false))
    onIsPrivateChanged: {
        if (!root.isPrivate)
            Qt.callLater(() => root.maybeFetchRecommendations(false));
    }
    onPrivacyReadyChanged: if (root.privacyReady) Qt.callLater(() => root.maybeFetchRecommendations(false))
    onPanelActiveChanged: if (root.panelActive) Qt.callLater(() => root.maybeFetchRecommendations(false))
    onFooterInViewChanged: if (root.footerInView) Qt.callLater(() => root.maybeFetchRecommendations(false))
    Connections {
        target: MusicPlayer
        function onQueueSerialChanged() {
            Qt.callLater(() => root.maybeFetchRecommendations(false));
        }
    }

    TextMetrics {
        id: sleepLabelMetrics
        font.family: MusicStyle.fontMain
        font.pixelSize: MusicStyle.textLabelSize
        font.weight: Font.DemiBold
        text: root.sleepMinutesLeft > 0
            ? Translation.tr("%1m").arg(root.sleepMinutesLeft)
            : Translation.tr("Timer")
    }
    TextMetrics {
        id: saveLabelMetrics
        font.family: MusicStyle.fontMain
        font.pixelSize: MusicStyle.textLabelSize
        font.weight: Font.DemiBold
        text: Translation.tr("Save")
    }

    // Follows playback unless the list was scrolled by hand.
    onCurrentChanged: if (list.follow) Qt.callLater(list.recenter, true)
    Keys.onEscapePressed: event => {
        if (root.sleepMenuOpen) {
            root.sleepMenuOpen = false;
            event.accepted = true;
        }
    }

    // Autoplay, queue controls and the position line stay put; only the songs scroll.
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
            opacity: root.autoplayAvailable ? 1 : MusicStyle.disabledOpacity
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
                        text: !root.autoplayAvailable
                            ? Translation.tr("Unavailable for the end of this queue")
                            : root.repeatActive
                                ? root.repeatLabel
                                : MusicPlayer.autoplay
                                    ? Translation.tr("On · related songs continue after the queue")
                                    : Translation.tr("Off · the queue stops at the end")
                        elide: Text.ElideRight
                        color: MusicStyle.sc(root.scheme, "colSubtext")
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                StyledSwitch {
                    id: autoplaySwitch
                    enabled: root.autoplayAvailable
                    checked: root.autoplayAvailable && MusicPlayer.autoplay
                    onClicked: if (root.autoplayAvailable) MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
                }
                // The shell switch keeps the shell's colours unless a scheme (album art) is on.
                Binding { target: autoplaySwitch; property: "activeColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colPrimary") }
                Binding { target: autoplaySwitch; property: "inactiveColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colSurfaceHighest") }
                Binding { target: autoplaySwitch; property: "activeThumbColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colOnPrimary") }
                Binding { target: autoplaySwitch; property: "inactiveThumbColor"; when: !!root.scheme || !!MusicStyle.dynamic; value: MusicStyle.sc(root.scheme, "colSubtext") }
            }
        }
        Flow {
            id: queueControls
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            spacing: MusicStyle.gapSmall
            MusicIconButton {
                scheme: root.scheme
                symbol: "shuffle"
                label: root.shuffleLabel
                kind: "tonal"
                pressedState: root.shuffled
                size: MusicStyle.buttonHeightSmall
                iconPx: MusicStyle.iconSmall
                isEnabled: root.totalCount > 1
                Accessible.checkable: true
                Accessible.checked: root.shuffled
                onClicked: MusicPlayer.toggleShuffle()
            }
            MusicIconButton {
                scheme: root.scheme
                symbol: root.repeatMode === "one" ? "repeat_one" : "repeat"
                label: root.repeatLabel
                kind: "tonal"
                pressedState: root.repeatMode !== "off"
                size: MusicStyle.buttonHeightSmall
                iconPx: MusicStyle.iconSmall
                Accessible.checkable: true
                Accessible.checked: root.repeatMode !== "off"
                onClicked: MusicPlayer.cycleRepeat()
            }
            MusicButton {
                id: sleepBtn
                readonly property bool lit: root.sleepMinutesLeft > 0 || root.sleepMenuOpen
                kind: lit ? "filled" : "tonal"
                size: MusicStyle.buttonHeightSmall
                padX: root.compactControls
                    ? (root.sleepMinutesLeft > 0 ? MusicStyle.gap : root.iconOnlyPadX)
                    : MusicStyle.buttonPadSmall
                symbol: "bedtime"
                label: root.sleepMinutesLeft > 0
                    ? Translation.tr("%1m").arg(root.sleepMinutesLeft)
                    : (root.compactControls ? "" : Translation.tr("Timer"))
                tooltip: root.sleepLabel
                colBackground: MusicStyle.sc(root.scheme, lit ? "colPrimary" : "colSecondaryContainer")
                colBackgroundHover: MusicStyle.sc(root.scheme, lit ? "colPrimaryHover" : "colSecondaryContainerHover")
                colBackgroundActive: MusicStyle.sc(root.scheme, lit ? "colPrimaryActive" : "colSecondaryContainerActive")
                colRipple: colBackgroundActive
                customContentColor: MusicStyle.sc(root.scheme, lit ? "colOnPrimary" : "colOnSecondaryContainer")
                Accessible.checkable: true
                Accessible.checked: root.sleepMenuOpen
                onClicked: root.sleepMenuOpen = !root.sleepMenuOpen
            }
            MusicButton {
                id: saveQueueBtn
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                padX: root.compactControls ? root.iconOnlyPadX : MusicStyle.buttonPadSmall
                symbol: "playlist_add"
                label: root.compactControls ? "" : Translation.tr("Save")
                tooltip: Translation.tr("Save queue as playlist")
                isEnabled: list.count > 0
                colBackground: MusicStyle.sc(root.scheme, "colSecondaryContainer")
                colBackgroundHover: MusicStyle.sc(root.scheme, "colSecondaryContainerHover")
                colBackgroundActive: MusicStyle.sc(root.scheme, "colSecondaryContainerActive")
                colRipple: colBackgroundActive
                customContentColor: MusicStyle.sc(root.scheme, "colOnSecondaryContainer")
                onClicked: MusicStore.openSheet("saveQueue", {})
            }
        }
        Flow {
            id: sleepRow
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            visible: root.sleepMenuOpen
            spacing: MusicStyle.gapSmall
            Repeater {
                model: root.sleepOptions
                MusicChip {
                    required property int modelData
                    scheme: root.scheme
                    exclusiveRole: true
                    label: modelData === 0 ? Translation.tr("Off") : Translation.tr("%1m").arg(modelData)
                    selected: (modelData === 0 && root.sleepMinutesLeft <= 0)
                        || (modelData > 0 && root.sleepMinutesLeft === modelData)
                    onClicked: {
                        MusicStore.setSleepTimer(modelData);
                        root.sleepMenuOpen = false;
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            visible: list.count > 0
            spacing: MusicStyle.gapSmall
            MusicText {
                text: root.queueMeta.chosenNextCount > 0
                    ? Translation.tr("Up next · %1").arg(
                        (MusicPlayer.queueHasMore || root.windowTailCount > 0)
                            ? ((root.queueMeta.chosenNextCount + root.windowTailCount) + "+")
                            : String(root.queueMeta.chosenNextCount + root.windowTailCount))
                    : Translation.tr("Queue")
                color: MusicStyle.sc(root.scheme, "colSubtext")
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            Item { Layout.fillWidth: true }
            MusicText {
                readonly property string totalLabel: MusicPlayer.queueHasMore ? (root.totalCount + "+") : String(root.totalCount)
                text: root.globalCurrent >= 0
                    ? Translation.tr("%1 of %2").arg(root.globalCurrent + 1).arg(totalLabel)
                    : Translation.tr("%1 songs").arg(totalLabel)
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
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
            model: MusicPlayer.queue
            reuseItems: true
            ScrollBar.vertical: ScrollBar {}
            TouchpadScrollHandler {
                id: scrollHandler
                flickable: list
                forceEnabled: true
                bounce: MusicStyle.scrollBounce
                scrollAllowed: list.dragFrom < 0
                onScrolled: {
                    followAnim.stop();
                    list.follow = false;
                }
            }

            // Exact item geometry accounting for variable-height section headers (at most 4).
            function headerCountBefore(index: int): int {
                const idxs = root.queueMeta.headerIndices;
                let c = 0;
                for (let i = 0; i < idxs.length; i++) {
                    if (idxs[i] < index) c++;
                    else break;
                }
                return c;
            }
            function itemTopY(index: int): real {
                const clamped = Math.max(0, Math.min(index, list.count));
                return list.originY + clamped * list.pitch + list.headerCountBefore(clamped) * root.sectionHeaderHeight;
            }
            function rowTopY(index: int): real {
                const h = root.queueMeta.headers[index] ? root.sectionHeaderHeight : 0;
                return list.itemTopY(index) + h;
            }
            function queueContentEnd(): real {
                const footerH = list.footerItem ? list.footerItem.height : 0;
                return list.originY + Math.max(0, list.contentHeight - footerH);
            }
            function indexAtContentY(y: real): int {
                if (list.count <= 0) return -1;
                if (y <= list.itemTopY(0)) return 0;
                if (y >= list.queueContentEnd()) return list.count - 1;
                const hit = list.indexAt(list.width * 0.5, y);
                if (hit >= 0 && hit < list.count) return hit;
                for (let i = 0; i < list.count; i++) {
                    const nextTop = list.itemTopY(i + 1);
                    if (y < nextTop) return i;
                }
                return list.count - 1;
            }

            // Where contentY should rest so the current row sits `contextRows` below the top.
            function followTarget(): real {
                if (root.current < 0 || list.count === 0) return list.originY;
                const anchorIdx = Math.max(0, root.current - list.contextRows);
                const to = anchorIdx === 0 ? list.originY : list.itemTopY(anchorIdx);
                const maxY = list.originY + Math.max(0, list.contentHeight - list.height);
                return Math.max(list.originY, Math.min(to, maxY));
            }
            function recenter(animated: bool): void {
                if (list.count === 0 || list.height <= 0) return;
                scrollHandler.stop();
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
            function checkMore(): void {
                if (MusicPlayer.queueHasMore && !MusicPlayer.queueLoadingMore && !MusicPlayer.queueMoreError
                        && list.height > 0 && list.contentY + list.height * 2 >= list.queueContentEnd()) {
                    MusicPlayer.loadMoreQueue();
                }
            }
            onContentYChanged: {
                list.checkMore();
                if (root.footerInView) root.maybeFetchRecommendations(false);
            }
            onContentHeightChanged: {
                if (list.follow) Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
                if (root.footerInView) Qt.callLater(() => root.maybeFetchRecommendations(false));
            }
            onHeightChanged: {
                if (list.follow) Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
                if (root.footerInView) Qt.callLater(() => root.maybeFetchRecommendations(false));
            }
            Component.onCompleted: {
                Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
                Qt.callLater(() => root.maybeFetchRecommendations(false));
            }
            Connections {
                target: MusicPlayer
                function onQueueHasMoreChanged() { Qt.callLater(list.checkMore); }
            }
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
            property int pendingFocusIndex: -1
            readonly property real pitch: MusicStyle.trackRowHeight + list.spacing
            function restoreFocus(): void {
                if (list.pendingFocusIndex < 0) return;
                const idx = Math.max(0, Math.min(list.count - 1, list.pendingFocusIndex));
                list.pendingFocusIndex = -1;
                if (list.count === 0) return;
                list.positionViewAtIndex(idx, ListView.Contain);
                const it = list.itemAtIndex(idx);
                if (it) it.focusRow();
            }
            function updateDrag(): void {
                list.dragDy = list.pointerY + list.contentY - list.pressContentY;
                const hit = list.indexAtContentY(list.pointerY + list.contentY);
                if (hit >= 0 && hit < list.count)
                    list.dragTo = hit;
            }
            function beginDrag(index: int, viewportY: real): void {
                scrollHandler.stop();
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
                const oldRowY = list.rowTopY(from) + list.dragDy;
                list.settling = true;
                list.dragFrom = -1;
                list.dragTo = -1;
                list.dragDy = 0;
                list.pressedIndex = -1;
                if (to !== from) MusicPlayer.queueMove(from, to);
                const residual = oldRowY - list.rowTopY(to);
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
                    const max = list.originY + Math.max(0, Math.min(list.queueContentEnd(), list.contentHeight) - list.height);
                    list.contentY = Math.max(list.originY, Math.min(max, list.contentY + (up ? -1 : 1) * MusicStyle.queueAutoScrollStep));
                    list.updateDrag();
                }
            }

            delegate: Item {
                id: slot
                required property int index
                required property var model
                readonly property bool played: slot.index < root.current
                readonly property bool isCurrent: slot.index === root.current
                readonly property bool isRec: {
                    void MusicPlayer.queueVersion;
                    return MusicPlayer.isRecommendation(slot.index);
                }
                readonly property var secHeader: root.queueMeta.headers[slot.index] || null
                readonly property bool hasHeader: slot.secHeader !== null
                readonly property real headerOffset: slot.hasHeader ? root.sectionHeaderHeight : 0
                readonly property bool sectionFirst: slot.index === 0 || slot.hasHeader
                readonly property bool sectionLast: slot.index === list.count - 1 || Boolean(root.queueMeta.headers[slot.index + 1])
                readonly property bool lifted: list.dragFrom === slot.index
                // Rows between the origin and the drop slot step one row towards the origin.
                readonly property real shift: list.dragFrom < 0 || slot.lifted ? 0
                    : (slot.index > list.dragFrom && slot.index <= list.dragTo) ? -list.pitch
                    : (slot.index < list.dragFrom && slot.index >= list.dragTo) ? list.pitch : 0
                property real settle: 0
                function focusRow(): void { row.forceActiveFocus(); }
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
                height: slot.headerOffset + row.height
                z: slot.lifted ? 2 : 0
                RowLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: slot.index === 0 ? 0 : Math.round(MusicStyle.gapSmall / 2)
                    anchors.leftMargin: MusicStyle.gap
                    anchors.rightMargin: MusicStyle.gap
                    height: slot.headerOffset - (slot.index === 0 ? 0 : Math.round(MusicStyle.gapSmall / 2))
                    visible: slot.hasHeader
                    spacing: MusicStyle.gapSmall
                    MusicIcon {
                        visible: slot.secHeader?.kind === "current" || slot.secHeader?.kind === "autoplay"
                        symbol: slot.secHeader?.kind === "current" ? "graphic_eq" : "auto_awesome"
                        size: MusicStyle.textCaptionSize + 2
                        color: MusicStyle.sc(root.scheme, "colPrimary")
                    }
                    MusicText {
                        text: slot.secHeader?.label || ""
                        color: slot.secHeader?.kind === "current"
                            ? MusicStyle.sc(root.scheme, "colPrimary")
                            : MusicStyle.sc(root.scheme, "colSubtext")
                        font.pixelSize: MusicStyle.textCaptionSize
                        font.weight: MusicStyle.textCaptionWeight
                        font.letterSpacing: MusicStyle.textCaptionTracking
                        font.capitalization: Font.AllUppercase
                    }
                    Item { Layout.fillWidth: true }
                    MusicText {
                        visible: Boolean(slot.secHeader?.count)
                        text: slot.secHeader?.count || ""
                        color: MusicStyle.sc(root.scheme, "colSubtext")
                        font.pixelSize: MusicStyle.textCaptionSize
                        font.weight: MusicStyle.textCaptionWeight
                        font.features: MusicStyle.tabular
                    }
                }
                NowPlayingQueueRow {
                    scheme: root.scheme
                    id: row
                    y: slot.headerOffset
                    width: parent.width
                    item: slot.model
                    itemIndex: slot.index
                    count: list.count
                    current: slot.isCurrent
                    played: slot.played
                    recommendation: slot.isRec
                    first: slot.sectionFirst
                    last: slot.sectionLast
                    prevActive: list.dragFrom < 0 && !slot.sectionFirst && (slot.index - 1 === root.current || slot.index - 1 === list.pressedIndex)
                    nextActive: list.dragFrom < 0 && !slot.sectionLast && (slot.index + 1 === root.current || slot.index + 1 === list.pressedIndex)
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
                    // History stays readable and comes back to full strength on hover or focus.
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
                            const nextFocus = Math.min(slot.index, Math.max(0, list.count - 2));
                            list.pendingFocusIndex = nextFocus;
                            MusicPlayer.queueRemove(slot.index);
                            Qt.callLater(list.restoreFocus);
                            event.accepted = true;
                        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Up && slot.index > 0) {
                            list.pendingFocusIndex = slot.index - 1;
                            MusicPlayer.queueMove(slot.index, slot.index - 1);
                            Qt.callLater(list.restoreFocus);
                            event.accepted = true;
                        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Down && slot.index < list.count - 1) {
                            list.pendingFocusIndex = slot.index + 1;
                            MusicPlayer.queueMove(slot.index, slot.index + 1);
                            Qt.callLater(list.restoreFocus);
                            event.accepted = true;
                        }
                    }
                }
            }

            footer: ColumnLayout {
                id: queueFooter
                width: list.width
                spacing: MusicStyle.gapSmall
                readonly property bool showLoading: MusicPlayer.queueLoadingMore
                readonly property bool showError: !showLoading && MusicPlayer.queueMoreError
                readonly property bool showEnd: !showLoading && !showError && root.queueTailComplete
                    && !root.repeatActive && list.count > 0
                    && (!MusicPlayer.autoplay || !root.autoplayAvailable)
                readonly property bool showRecs: list.count > 0 && root.seedVideoId.length > 0 && root.queueTailComplete

                Item {
                    Layout.fillWidth: true
                    visible: queueFooter.showLoading || queueFooter.showError || queueFooter.showEnd || MusicPlayer.queueHasMore
                    implicitHeight: queueFooter.showLoading || queueFooter.showError ? MusicStyle.statusRowHeight + MusicStyle.gap
                        : queueFooter.showEnd ? endNote.implicitHeight
                        : MusicPlayer.queueHasMore ? MusicStyle.statusRowHeight : 0

                    RowLayout {
                        anchors.centerIn: parent
                        visible: queueFooter.showLoading
                        spacing: MusicStyle.gap
                        MaterialLoadingIndicator {
                            loading: queueFooter.showLoading
                            implicitSize: MusicStyle.listFooterSpinner
                            color: "transparent"
                            shapeColor: MusicStyle.sc(root.scheme, "colPrimary")
                        }
                        MusicText {
                            text: Translation.tr("Loading more")
                            color: MusicStyle.sc(root.scheme, "colSubtext")
                            font.pixelSize: MusicStyle.textBodySize
                        }
                    }
                    MusicStatusRow {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        visible: queueFooter.showError
                        symbol: "error"
                        text: Translation.tr("Could not load more")
                        actionLabel: Translation.tr("Try again")
                        onRetry: MusicPlayer.loadMoreQueue()
                    }
                    MusicEndNote {
                        id: endNote
                        anchors.left: parent.left
                        anchors.right: parent.right
                        visible: queueFooter.showEnd
                        symbol: "playlist_play"
                        text: root.autoplayAvailable && !root.repeatActive
                            ? Translation.tr("End of the queue · turn on autoplay to continue")
                            : Translation.tr("End of the queue")
                    }
                }

                // Separate block of REAL recommendations at the end of the queue.
                ColumnLayout {
                    id: recsBlock
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapSmall
                    Layout.bottomMargin: MusicStyle.gap
                    visible: queueFooter.showRecs
                    spacing: MusicStyle.rowGap

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: MusicStyle.gap
                        Layout.rightMargin: MusicStyle.gap
                        Layout.bottomMargin: MusicStyle.gapTiny
                        spacing: MusicStyle.gapSmall
                        MusicIcon {
                            symbol: "auto_awesome"
                            size: MusicStyle.iconSmall
                            color: MusicStyle.sc(root.scheme, "colPrimary")
                        }
                        MusicText {
                            text: Translation.tr("Recommendations")
                            color: MusicStyle.sc(root.scheme, "colOnSurface")
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: MusicStyle.textCaptionWeight
                            font.letterSpacing: MusicStyle.textCaptionTracking
                            font.capitalization: Font.AllUppercase
                        }
                        MusicText {
                            visible: root.recommendations.length > 0
                            text: String(root.recommendations.length)
                            color: MusicStyle.sc(root.scheme, "colSubtext")
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: MusicStyle.textCaptionWeight
                            font.features: MusicStyle.tabular
                        }
                        Item { Layout.fillWidth: true }
                        MusicIconButton {
                            visible: !root.isPrivate && !root.seedServerOffline && !root.recLoading && root.recLoadedForQueue
                            symbol: "refresh"
                            label: Translation.tr("Refresh recommendations")
                            kind: "text-neutral"
                            size: MusicStyle.iconButtonSmall
                            iconPx: MusicStyle.iconSmall
                            onClicked: root.maybeFetchRecommendations(true)
                        }
                    }

                    MusicEndNote {
                        Layout.fillWidth: true
                        visible: root.isPrivate
                        symbol: "visibility_off"
                        text: Translation.tr("Suggestions paused in private mode")
                    }

                    MusicEndNote {
                        Layout.fillWidth: true
                        visible: !root.isPrivate && root.seedServerOffline
                        symbol: "cloud_off"
                        text: Translation.tr("Server is offline · suggestions unavailable")
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: MusicStyle.gapSmall
                        Layout.bottomMargin: MusicStyle.gapSmall
                        visible: !root.isPrivate && !root.seedServerOffline && root.recLoading
                        spacing: MusicStyle.gap
                        MaterialLoadingIndicator {
                            loading: root.recLoading && !root.isPrivate && !root.seedServerOffline
                            implicitSize: MusicStyle.listFooterSpinner
                            color: "transparent"
                            shapeColor: MusicStyle.sc(root.scheme, "colPrimary")
                        }
                        MusicText {
                            text: Translation.tr("Loading suggestions")
                            color: MusicStyle.sc(root.scheme, "colSubtext")
                            font.pixelSize: MusicStyle.textBodySize
                        }
                    }

                    MusicStatusRow {
                        Layout.fillWidth: true
                        visible: !root.isPrivate && !root.seedServerOffline && !root.recLoading && root.recError.length > 0
                        symbol: "error"
                        text: root.recError
                        actionLabel: Translation.tr("Try again")
                        onRetry: root.maybeFetchRecommendations(true)
                    }

                    MusicEndNote {
                        Layout.fillWidth: true
                        visible: !root.isPrivate && !root.seedServerOffline && !root.recLoading && root.recError.length === 0
                            && root.recLoadedForQueue && root.recommendations.length === 0
                        symbol: "explore"
                        text: root.rawRecommendations.length > 0
                            ? Translation.tr("All suggestions are already in the queue")
                            : root.isSourceTrack
                                ? Translation.tr("No similar songs available")
                                : Translation.tr("No suggestions available")
                    }

                    Repeater {
                        model: root.isPrivate || root.seedServerOffline ? [] : root.recommendations
                        delegate: Rectangle {
                            id: recRow
                            required property var modelData
                            required property int index
                            readonly property bool firstRec: recRow.index === 0
                            readonly property bool lastRec: recRow.index === root.recommendations.length - 1
                            readonly property bool unavailable: recRow.modelData?.available === false
                            readonly property real durationMs: Number(recRow.modelData?.durationMs || Number(recRow.modelData?.duration || 0) * 1000) || 0
                            Layout.fillWidth: true
                            implicitHeight: MusicStyle.trackRowHeight
                            topLeftRadius: recRow.firstRec ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: recRow.lastRec ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                            bottomRightRadius: bottomLeftRadius
                            color: MusicStyle.sc(root.scheme, "colLayer1")
                            border.width: 0
                            Accessible.role: Accessible.ListItem
                            Accessible.name: {
                                const parts = [];
                                if (recRow.modelData?.title) parts.push(recRow.modelData.title);
                                const artist = MusicStore.subtitle(recRow.modelData) || "";
                                if (artist) parts.push(artist);
                                if (recRow.unavailable) parts.push(Translation.tr("Unavailable"));
                                else parts.push(Translation.tr("Recommendation"));
                                return parts.join(", ");
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: (MusicStyle.trackRowHeight - MusicStyle.trackCover) / 2
                                anchors.rightMargin: MusicStyle.trackRowPadRight
                                spacing: MusicStyle.gap
                                MusicCover {
                                    size: MusicStyle.trackCover
                                    radius: MusicStyle.radiusSmall
                                    url: recRow.modelData?.thumbnail || recRow.modelData?.coverUrl || ""
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: recRow.modelData?.title || ""
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: recRow.unavailable
                                            ? MusicStyle.sc(root.scheme, "colSubtext")
                                            : MusicStyle.sc(root.scheme, "colOnSurface")
                                        font.pixelSize: MusicStyle.textLabelSize
                                        font.weight: MusicStyle.textLabelWeight
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: recRow.unavailable
                                            ? Translation.tr("Unavailable")
                                            : (MusicStore.subtitle(recRow.modelData) || Translation.tr("Unknown artist"))
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: MusicStyle.sc(root.scheme, "colSubtext")
                                        font.pixelSize: MusicStyle.textSmallSize
                                        font.weight: MusicStyle.textSmallWeight
                                    }
                                }
                                MusicIcon {
                                    visible: recRow.unavailable
                                    symbol: "block"
                                    size: MusicStyle.iconSmall
                                    color: MusicStyle.sc(root.scheme, "colSubtext")
                                }
                                MusicText {
                                    visible: recRow.durationMs > 0 && !recRow.unavailable
                                    Layout.preferredWidth: MusicStyle.trackDurationWidth
                                    text: MusicStyle.formatTime(recRow.durationMs)
                                    horizontalAlignment: Text.AlignRight
                                    color: MusicStyle.sc(root.scheme, "colSubtext")
                                    font.pixelSize: MusicStyle.textSmallSize
                                    font.weight: MusicStyle.textLabelWeight
                                    font.features: MusicStyle.tabular
                                }
                                MusicIconButton {
                                    symbol: "add"
                                    label: recRow.unavailable
                                        ? Translation.tr("Unavailable")
                                        : Translation.tr("Add %1 to queue").arg(recRow.modelData?.title || Translation.tr("song"))
                                    kind: "tonal"
                                    size: MusicStyle.iconButtonSmall
                                    iconPx: MusicStyle.iconNormal
                                    isEnabled: !recRow.unavailable
                                    onClicked: MusicPlayer.enqueue(recRow.modelData, false)
                                }
                            }
                        }
                    }
                }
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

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
    property bool showModes: true     // shuffle and repeat, when the player beside does not show them
    readonly property int windowHeadCount: Array.isArray(MusicPlayer.windowHead) ? MusicPlayer.windowHead.length : 0
    readonly property int windowTailCount: Array.isArray(MusicPlayer.windowTail) ? MusicPlayer.windowTail.length : 0
    readonly property int totalCount: Math.max(list.count + root.windowHeadCount + root.windowTailCount, Number(MusicPlayer.queueTotalCount || 0))
    readonly property int globalCurrent: root.current >= 0 ? root.windowHeadCount + root.current : -1
    readonly property int iconOnlyPadX: Math.max(0, Math.round((MusicStyle.buttonHeightSmall - MusicStyle.iconSmall) / 2))
    readonly property real fullControlsWidth: (root.showModes ? MusicStyle.buttonHeightSmall * 2 + MusicStyle.gapSmall * 2 : 0) + MusicStyle.gapSmall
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
    readonly property string sleepLabel: MusicStore.sleepText
    readonly property var sleepOptions: [0, -1, 15, 30, 45, 60]
    readonly property int sectionHeaderHeight: Math.round(MusicStyle.textCaptionSize + MusicStyle.gap + 2)

    // Single pass over the current queue for section headers, counts and recommendation dedup.
    readonly property var queueMeta: {
        void MusicPlayer.queueVersion;
        void root.current;
        void root.windowHeadCount;
        void root.windowTailCount;
        void MusicPlayer.queueHasMore;
        const recUids = MusicPlayer.recommendationUids || ({});
        const queuedIds = ({});
        const curVid = MusicPlayer.current?.videoId || "";
        if (curVid) queuedIds[curVid] = true;
        let manualHeadCount = 0;
        if (Array.isArray(MusicPlayer.windowHead)) {
            for (let i = 0; i < MusicPlayer.windowHead.length; i++) {
                const row = MusicPlayer.windowHead[i];
                const v = row?.videoId || "";
                if (v) queuedIds[v] = true;
                const uid = row?.uid || "";
                if (!(uid && recUids[uid])) manualHeadCount++;
            }
        }
        let manualTailCount = 0;
        if (Array.isArray(MusicPlayer.windowTail)) {
            for (let i = 0; i < MusicPlayer.windowTail.length; i++) {
                const row = MusicPlayer.windowTail[i];
                const v = row?.videoId || "";
                if (v) queuedIds[v] = true;
                const uid = row?.uid || "";
                if (!(uid && recUids[uid])) manualTailCount++;
            }
        }
        let chosenNextCount = 0;
        let queueRecCount = 0;
        let firstChosenNextIndex = -1;
        let firstRecIndex = -1;
        let manualInQueue = 0;
        let manualCurrent = -1;
        let currentIsRecommendation = false;
        const q = MusicPlayer.queue;
        const n = q ? q.count : 0;
        for (let i = 0; i < n; i++) {
            const row = q.get(i);
            const v = row?.videoId || "";
            if (v) queuedIds[v] = true;
            const uid = row?.uid || "";
            const isRec = Boolean(uid && recUids[uid]);
            if (!isRec) {
                if (i === root.current) manualCurrent = manualHeadCount + manualInQueue;
                manualInQueue++;
            } else if (i === root.current) {
                currentIsRecommendation = true;
            }
            if (i > root.current) {
                if (isRec) {
                    queueRecCount++;
                    if (firstRecIndex < 0) firstRecIndex = i;
                } else {
                    chosenNextCount++;
                    if (firstChosenNextIndex < 0) firstChosenNextIndex = i;
                }
            }
        }
        const manualTotalCount = manualHeadCount + manualInQueue + manualTailCount;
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
            manualCurrent: manualCurrent,
            manualTotalCount: manualTotalCount,
            currentIsRecommendation: currentIsRecommendation,
            headers: headers,
            headerIndices: headerIndices,
            queuedIds: queuedIds
        };
    }

    readonly property bool queueTailComplete: !MusicPlayer.queueHasMore && root.windowTailCount === 0
    readonly property bool privacyReady: Boolean(MusicStore.sessionPrivacyReady)
    readonly property bool isPrivate: Boolean(MusicStore.sessionPrivate)
    readonly property bool panelActive: root.visible
        && MusicPlayer.windowVisible
        && Boolean(MusicStore.nowPlayingOpen)
        && MusicStore.nowPlayingTab === "queue"
    // The same recommendations as the other styles (NowPlayingMore).
    readonly property NowPlayingSuggestions suggested: NowPlayingSuggestions {
        active: root.panelActive
        nearEnd: root.footerInView
    }
    readonly property var recommendations: root.suggested.items
    readonly property QtObject look: QtObject {
        readonly property bool big: false
        readonly property bool narrow: true
        readonly property int rowHeight: MusicStyle.trackRowHeight
        readonly property int pitch: rowHeight + MusicStyle.rowGap
        readonly property int coverSize: MusicStyle.trackCover
        readonly property int coverRadius: MusicStyle.radiusSmall
        readonly property int titleSize: MusicStyle.textLabelSize
        readonly property real outer: MusicStyle.trackGroupRadius
        readonly property color ink: MusicStyle.sc(root.scheme, "colOnSurface")
        readonly property color sub: MusicStyle.sc(root.scheme, "colSubtext")
        readonly property color rowColor: MusicStyle.sc(root.scheme, "colLayer2")
        readonly property color rowHover: MusicStyle.sc(root.scheme, "colLayer2Hover")
        readonly property color rowActive: MusicStyle.sc(root.scheme, "colLayer2Active")
        readonly property color nowBg: MusicStyle.sc(root.scheme, "colSecondaryContainer")
        readonly property color nowInk: MusicStyle.sc(root.scheme, "colOnSecondaryContainer")
    }

    readonly property bool footerInView: list.height > 0
        && root.panelActive
        && root.queueTailComplete
        && list.count > 0
        && (list.contentHeight <= list.height
            || (list.contentY + list.height >= list.queueContentEnd() - 24))

    function playRecommendationAt(index: int): bool {
        if (root.isPrivate || index < 0 || index >= root.recommendations.length) return false;
        list.follow = true;
        root.suggested.play(index);
        Qt.callLater(list.recenter, true);
        return true;
    }
    function maybeFetchRecommendations(force: bool): void {
        if (!root.panelActive || !root.privacyReady || root.isPrivate || !root.queueTailComplete || list.count === 0) return;
        root.suggested.load(force);
    }

    TextMetrics {
        id: sleepLabelMetrics
        font.family: MusicStyle.fontMain
        font.pixelSize: MusicStyle.textLabelSize
        font.weight: Font.DemiBold
        text: MusicStore.sleepActive
            ? MusicStore.sleepShort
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
                visible: root.showModes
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
                visible: root.showModes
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
                readonly property bool lit: MusicStore.sleepActive || root.sleepMenuOpen
                kind: lit ? "filled" : "tonal"
                size: MusicStyle.buttonHeightSmall
                padX: root.compactControls
                    ? (MusicStore.sleepActive ? MusicStyle.gap : root.iconOnlyPadX)
                    : MusicStyle.buttonPadSmall
                symbol: "bedtime"
                label: MusicStore.sleepActive
                    ? MusicStore.sleepShort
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
            MusicButton {
                id: queueMixBtn
                readonly property bool lit: MusicMix.playback.active
                kind: lit ? "filled" : "tonal"
                size: MusicStyle.buttonHeightSmall
                padX: root.compactControls ? root.iconOnlyPadX : MusicStyle.buttonPadSmall
                symbol: "join_inner"
                label: root.compactControls ? "" : Translation.tr("Mix")
                tooltip: !MusicMix.available
                    ? (MusicMix.dependencyMessage.length > 0 ? MusicMix.dependencyMessage : Translation.tr("Mixer unavailable: missing optional dependencies"))
                    : (lit
                        ? Translation.tr("Turn off Mix mode in the queue")
                        : Translation.tr("Turn on DJ transitions in the queue"))
                isEnabled: list.count > 1 && (lit || MusicMix.available)
                colBackground: MusicStyle.sc(root.scheme, lit ? "colTertiaryContainer" : "colSecondaryContainer")
                colBackgroundHover: MusicStyle.sc(root.scheme, lit ? "colTertiaryContainer" : "colSecondaryContainerHover")
                colBackgroundActive: MusicStyle.sc(root.scheme, lit ? "colTertiaryContainer" : "colSecondaryContainerActive")
                colRipple: colBackgroundActive
                customContentColor: MusicStyle.sc(root.scheme, lit ? "colOnTertiaryContainer" : "colOnSecondaryContainer")
                onClicked: MusicPlayer.toggleQueueMix()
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
                    label: modelData === 0 ? Translation.tr("Off") : modelData < 0 ? Translation.tr("End of track") : Translation.tr("%1m").arg(modelData)
                    selected: (modelData === 0 && !MusicStore.sleepActive)
                        || (modelData < 0 && MusicStore.sleepAtTrackEnd)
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
                text: root.queueMeta.currentIsRecommendation
                    ? Translation.tr("Recommendations")
                    : root.queueMeta.chosenNextCount > 0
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
                visible: !root.queueMeta.currentIsRecommendation
                readonly property string totalLabel: MusicPlayer.queueHasMore
                    ? (root.queueMeta.manualTotalCount + "+")
                    : String(root.queueMeta.manualTotalCount)
                text: root.queueMeta.manualCurrent >= 0
                    ? Translation.tr("%1 of %2").arg(root.queueMeta.manualCurrent + 1).arg(totalLabel)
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
            ScrollBar.vertical: MusicScrollBar {}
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
            }
            onContentHeightChanged: {
                if (list.follow) Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
            }
            onHeightChanged: {
                if (list.follow) Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
            }
            Component.onCompleted: {
                Qt.callLater(list.recenter, false);
                Qt.callLater(list.checkMore);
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
                height: slot.headerOffset + row.height + (queueMixPill.active ? queueMixPill.height : 0)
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
                Loader {
                    id: queueMixPill
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: row.bottom
                    active: MusicMix.playback.active && !slot.played && slot.index < list.count - 1 && list.dragFrom < 0
                    visible: active
                    height: active ? 34 : 0
                    sourceComponent: NowPlayingMixTransitionRow {
                        scheme: root.scheme
                        primaryPage: false
                        playlistId: MusicMix.playback.activePlaylistId || "queue"
                        fromTrack: MusicPlayer.queue.get(slot.index)
                        toTrack: MusicPlayer.queue.get(slot.index + 1)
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

                NowPlayingMore {
                    Layout.fillWidth: true
                    Layout.bottomMargin: MusicStyle.gap
                    view: root.look
                    suggestions: root.suggested
                    onChosen: { list.follow = true; Qt.callLater(list.recenter, true); }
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

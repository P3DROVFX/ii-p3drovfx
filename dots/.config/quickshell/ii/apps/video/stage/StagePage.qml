pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.video
import "../../modules/common/video/VideoShortcuts.js" as Shortcuts
import qs.modules.common.widgets
import qs.services
import qs.video
import qs.video.sheets

Item {
    id: root

    property var window: null
    readonly property var playback: session // for the window, which receives the chosen files
    property bool pipForceHover: false

    readonly property bool isPip: Boolean(VideoStore.pip)
    readonly property bool sheetOpen: !root.isPip && VideoStore.sheet !== ""
    readonly property bool isFullscreen: Boolean(VideoStore.fullscreen)
    readonly property bool floatOverOnly: root.width < 900
    readonly property bool pushSheet: root.sheetOpen && !root.isFullscreen && !root.floatOverOnly
    // The window's own sheet (Open URL) stands in the same place and gets the same room.
    property bool guestSheetOpen: false
    property real guestSheetProgress: 0
    readonly property real sideProgress: Math.max(root.sheetProgress, root.guestSheetProgress)
    readonly property bool narrowSheetChrome: (root.sheetOpen || root.guestSheetOpen) && !root.floatOverOnly
    readonly property real sheetTargetWidth: Math.max(320, Math.min(380, Math.round(root.width * 0.28)))
    readonly property real edgeMargin: root.width < 720 ? 12 : 16
    readonly property real settledStageWidth: root.narrowSheetChrome ? (root.width - root.sheetTargetWidth - root.edgeMargin) : root.width

    // One animated progress for the side sheet (0 = closed, 1 = open)
    property real sheetProgress: root.sheetOpen ? 1.0 : 0.0
    Behavior on sheetProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationDefault
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveDefault
        }
    }

    // One animated progress for chrome reveal/hide (0 = hidden, 1 = shown)
    property bool _pointerActive: true
    property bool _menuOpen: false
    property bool _isDropActive: false
    property bool _dropEnqueue: false
    property bool _dropSub: false
    property bool _chromeHover: topHover.hovered || dockHover.hovered
    readonly property var _activeFocusItem: root.Window.window
        ? root.Window.window.activeFocusItem
        : (root.window && root.window.activeFocusItem ? root.window.activeFocusItem : null)
    readonly property bool _keepChrome: Boolean(!VideoStore.opt("hideControls")
        || !session.isPlaying
        || session.isPaused
        || session.isEnded
        || session.isError
        || root.sheetOpen
        || root._menuOpen
        || root._chromeHover
        || root._isDropActive
        || root._controlFocused)
    // A control of this page reached with Tab; focus anywhere outside the page does not count.
    readonly property bool _controlFocused: {
        let it = root._activeFocusItem;
        if (!it || it === root)
            return false;
        while (it && it !== root)
            it = it.parent;
        return it === root;
    }
    readonly property bool chromeWanted: !root.isPip && (root._keepChrome || root._pointerActive)
    readonly property bool dockShownTarget: !root.isPip && root.chromeWanted && !(root.floatOverOnly && (root.sheetOpen || root.guestSheetOpen))
    property real chrome: root.chromeWanted ? 1.0 : 0.0
    Behavior on chrome {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveFast
        }
    }

    readonly property bool _isFav: {
        const _ = VideoStore.historyRev;
        return session.currentPath ? VideoStore.isFavorite(session.currentPath) : false;
    }

    on_KeepChromeChanged: {
        if (!root._keepChrome && session.isPlaying)
            hideTimer.restart();
        else
            hideTimer.stop();
    }

    onSheetOpenChanged: {
        if (!root.sheetOpen) {
            root.forceActiveFocus();
            Qt.callLater(() => root.forceActiveFocus());
        }
    }

    on_MenuOpenChanged: {
        if (!root._menuOpen) {
            root.forceActiveFocus();
            Qt.callLater(() => root.forceActiveFocus());
        }
    }

    focus: true
    Keys.onPressed: event => {
        // Ignore shortcuts when a text input has focus
        const fi = root._activeFocusItem;
        if (fi && (fi instanceof TextInput || fi instanceof TextEdit))
            return;
        if (root._menuOpen) {
            if (event.key === Qt.Key_Escape) {
                root._menuOpen = false;
                root.forceActiveFocus();
                event.accepted = true;
            }
            return;
        }
        const act = Shortcuts.actionFor(event);
        if (act && session.handleAction(act)) {
            root._wakeChrome();
            event.accepted = true;
        }
    }

    function _wakeChrome(): void {
        root._pointerActive = true;
        if (session.isPlaying && !root._keepChrome)
            hideTimer.restart();
        else
            hideTimer.stop();
    }

    function _isSubPath(p: string): bool {
        const low = String(p || "").toLowerCase();
        return low.endsWith(".srt") || low.endsWith(".ass") || low.endsWith(".ssa")
            || low.endsWith(".vtt") || low.endsWith(".sub") || low.endsWith(".idx");
    }

    function _toLocalPath(u: var): string {
        const s = String(u || "");
        if (s.indexOf("file://") === 0) {
            try {
                return decodeURIComponent(s.slice(7));
            } catch (e) {
                return s.slice(7);
            }
        }
        return s;
    }

    // Black stage background
    Rectangle {
        anchors.fill: parent
        color: VideoStyle.colLetterbox
    }

    StageSession {
        id: session
        player: videoPlayer
        osd: osdPill
        window: root.window
        chromeVisible: root.chrome > 0.01 && !root.isPip
        pipActive: root.isPip
        dockShown: root.dockShownTarget
        dockCoveredPx: root.dockShownTarget ? (dock.implicitHeight + root.edgeMargin) : 0
        menuOpen: root._menuOpen
        sheetOpen: root.sheetOpen
        onCloseMenuRequested: {
            root._menuOpen = false;
            root.forceActiveFocus();
        }
    }

    // Video area: shrinks when a side sheet pushes in window mode (>= 900 px, non-fullscreen)
    Item {
        id: stageArea
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: root.isFullscreen || root.isPip || root.floatOverOnly
            ? root.width
            : (root.width - Math.round(root.sideProgress * (root.sheetTargetWidth + root.edgeMargin)))
        clip: true

        VideoPlayer {
            id: videoPlayer
            anchors.fill: parent
            preferredBackend: String(VideoStore.opt("backend") || "auto")
            active: true
        }

        // Pointer interaction layer over the video (no blur, scrim, or gradient)
        MouseArea {
            id: stagePointer
            anchors.fill: parent
            visible: !root.isPip
            enabled: !root.isPip
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: (!root.isPip && !root.chromeWanted && !root._menuOpen) ? Qt.BlankCursor : Qt.ArrowCursor

            property real lastPanX: 0
            property real lastPanY: 0
            property bool panning: false

            onPositionChanged: mouse => {
                root._wakeChrome();
                if (panning && session.engine && session.engine.zoom > 0.01) {
                    const dx = (mouse.x - lastPanX) / Math.max(1, width);
                    const dy = (mouse.y - lastPanY) / Math.max(1, height);
                    lastPanX = mouse.x;
                    lastPanY = mouse.y;
                    session.engine.panX = Math.max(-1, Math.min(1, session.engine.panX - dx * 2));
                    session.engine.panY = Math.max(-1, Math.min(1, session.engine.panY - dy * 2));
                }
            }

            onPressed: mouse => {
                root._wakeChrome();
                root.forceActiveFocus();
                if (mouse.button === Qt.RightButton) {
                    clickDelay.stop();
                    contextMenu.anchorX = mouse.x;
                    contextMenu.anchorY = mouse.y;
                    root._menuOpen = true;
                    return;
                }
                if (mouse.button === Qt.MiddleButton) {
                    panning = true;
                    lastPanX = mouse.x;
                    lastPanY = mouse.y;
                }
            }

            onReleased: mouse => {
                if (mouse.button === Qt.MiddleButton)
                    panning = false;
            }

            onClicked: mouse => {
                if (mouse.button !== Qt.LeftButton)
                    return;
                if (root._menuOpen) {
                    root._menuOpen = false;
                    return;
                }
                if (VideoStore.opt("clickPauses"))
                    clickDelay.restart();
            }

            onDoubleClicked: mouse => {
                if (mouse.button !== Qt.LeftButton)
                    return;
                clickDelay.stop();
                session.toggleFullscreen();
            }

            onWheel: wheel => {
                root._wakeChrome();
                const horiz = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y);
                const shift = (wheel.modifiers & Qt.ShiftModifier) !== 0;
                if (horiz || shift) {
                    const d = horiz ? wheel.angleDelta.x : wheel.angleDelta.y;
                    const step = Number(VideoStore.opt("seekShort") || 5);
                    session.seekBy(d > 0 ? step : -step);
                } else if (VideoStore.opt("wheelVolume")) {
                    session.adjustVolume(wheel.angleDelta.y > 0 ? 5 : -5);
                }
                wheel.accepted = true;
            }
        }

        // Drag and drop: videos (left=play, right=enqueue) or subtitles
        DropArea {
            anchors.fill: parent
            enabled: !root.isPip
            onEntered: drag => {
                if (!drag.hasUrls || drag.urls.length === 0)
                    return;
                root._isDropActive = true;
                const first = root._toLocalPath(drag.urls[0]);
                root._dropSub = root._isSubPath(first);
                root._dropEnqueue = drag.x > width * 0.65;
                drag.acceptProposedAction();
            }
            onPositionChanged: drag => {
                root._dropEnqueue = drag.x > width * 0.65;
            }
            onExited: {
                root._isDropActive = false;
                root._dropSub = false;
                root._dropEnqueue = false;
            }
            onDropped: drop => {
                root._isDropActive = false;
                if (!drop.hasUrls || drop.urls.length === 0)
                    return;
                const paths = [];
                for (let i = 0; i < drop.urls.length; i++)
                    paths.push(root._toLocalPath(drop.urls[i]));
                if (paths.length === 1 && root._isSubPath(paths[0])) {
                    session.loadSubtitleFile(paths[0]);
                } else {
                    const enqueue = drop.x > width * 0.65;
                    VideoStore.open(paths, { enqueue: enqueue, play: !enqueue });
                }
                drop.acceptProposedAction();
            }
        }

        // Picture-in-Picture overlay
        StagePip {
            id: stagePip
            anchors.fill: parent
            visible: root.isPip
            z: 40
            session: session
            window: root.window
            forceHover: root.pipForceHover
            onCloseRequested: session.handleAction("close")
        }
    }

    // Chrome area: stays left of the sheet in both window push and fullscreen modes
    Item {
        id: chromeArea
        visible: !root.isPip
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: root.isPip || root.floatOverOnly
            ? root.width
            : (root.width - Math.round(root.sideProgress * (root.sheetTargetWidth + root.edgeMargin)))
        z: 20

        // Floating OSD pill (always above video, below menu)
        VideoOsd {
            id: osdPill
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: root.edgeMargin + 68
            z: 25
        }

        // Top chrome bar (hidden while floating sheet is open below 900 px)
        Item {
            id: topWrap
            visible: !root.isPip && root.chrome > 0.01 && !(root.floatOverOnly && (root.sheetOpen || root.guestSheetOpen))
            opacity: root.chrome
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.edgeMargin
            anchors.rightMargin: root.edgeMargin
            anchors.topMargin: root.edgeMargin
            transform: Translate {
                y: Math.round((1 - root.chrome) * -16)
            }
            height: topBar.implicitHeight
            z: 20

            HoverHandler { id: topHover }

            StageTopBar {
                id: topBar
                anchors.fill: parent
                session: session
                layoutWidth: root.settledStageWidth - root.edgeMargin * 2
                isFavorite: root._isFav
                onBackRequested: session.handleAction("back")
                onCloseRequested: session.handleAction("close")
                onMenuRequested: (gx, gy) => {
                    const local = stageArea.mapFromItem(null, gx, gy);
                    contextMenu.anchorX = local.x - 180;
                    contextMenu.anchorY = local.y;
                    root._menuOpen = true;
                }
            }
        }

        // Bottom dock (hidden while floating sheet is open below 900 px)
        Item {
            id: dockWrap
            visible: !root.isPip && root.chrome > 0.01 && !(root.floatOverOnly && (root.sheetOpen || root.guestSheetOpen))
            opacity: root.chrome
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.edgeMargin
            transform: Translate {
                y: Math.round((1 - root.chrome) * 16)
            }
            width: Math.min(1320, chromeArea.width - root.edgeMargin * 2)
            height: dock.implicitHeight
            z: 20

            HoverHandler { id: dockHover }

            StageDock {
                id: dock
                anchors.fill: parent
                session: session
                layoutWidth: Math.min(1320, root.settledStageWidth - root.edgeMargin * 2)
            }
        }

        // Loading / error / resume prompt / up-next / drop overlays
        StageOverlays {
            anchors.fill: parent
            z: 21
            session: session
            dropActive: root._isDropActive
            dropEnqueueSide: root._dropEnqueue
            dropIsSubtitle: root._dropSub
            topClearance: root.edgeMargin + 68 + 66
            bottomClearance: root.chrome > 0.5 && !(root.floatOverOnly && (root.sheetOpen || root.guestSheetOpen)) ? (dock.implicitHeight + root.edgeMargin + 14) : 28
            onBackRequested: session.handleAction("back")
        }
    }

    // Side sheet host (pushes in window mode >= 900 px, floats in fullscreen and < 900 px)
    SheetHost {
        id: sheetHost
        visible: !root.isPip && root.sheetProgress > 0.01
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.topMargin: root.edgeMargin
        anchors.bottomMargin: root.edgeMargin
        anchors.rightMargin: root.edgeMargin
        width: root.width < 520
            ? (root.width - root.edgeMargin * 2)
            : Math.min(root.sheetTargetWidth, root.width - root.edgeMargin * 2)
        transform: Translate {
            x: Math.round((1 - root.sheetProgress) * (sheetHost.width + root.edgeMargin))
        }
        z: 35
        open: root.sheetOpen
        contentActive: root.sheetProgress > 0.01
        sheetName: VideoStore.sheet
        session: session
        onCloseRequested: {
            VideoStore.sheet = "";
            root.forceActiveFocus();
        }
        onTabSelected: name => { VideoStore.sheet = name; }
    }

    // Custom M3E context / more menu
    StageMenu {
        id: contextMenu
        open: root._menuOpen
        session: session
        onCloseRequested: {
            root._menuOpen = false;
            root.forceActiveFocus();
        }
    }

    Timer {
        id: hideTimer
        interval: Math.max(500, Number(VideoStore.opt("hideDelay") || 2500))
        repeat: false
        onTriggered: {
            if (!root._keepChrome)
                root._pointerActive = false;
        }
    }

    // Delay single click so double click toggles fullscreen without pausing
    Timer {
        id: clickDelay
        interval: Qt.styleHints.mouseDoubleClickInterval || 280
        repeat: false
        onTriggered: session.togglePlay()
    }
}

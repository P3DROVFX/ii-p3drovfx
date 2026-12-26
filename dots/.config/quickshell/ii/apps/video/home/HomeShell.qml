pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

FocusScope {
    id: root

    property var hostWindow: null

    readonly property bool compact: root.width < 700
    readonly property bool canExpandRail: root.width >= 1100
    readonly property bool railExpanded: root.canExpandRail && Boolean(VideoStore.opt("railOpen"))
    readonly property string activePage: {
        const p = VideoStore.page || "home";
        return (p === "library" || p === "playlists" || p === "settings") ? p : "home";
    }
    readonly property real pageGap: 12
    // Room a side sheet takes beside the page, and where it may stand.
    property real sheetInset: 0
    readonly property real sheetTop: topBar.height
    readonly property real sheetBottom: root.pageGap + (root.compact ? bottomBar.height + root.pageGap : 0)

    // The page in memory. Never bound to activePage: it changes only when the old one has faded out.
    property string _shownPage: ""
    property real _pageDir: 1
    property real _pageOpacity: 1.0
    property real _pageShiftY: 0.0
    property bool _transitioning: false

    // Toast keeps last payload alive while fading/sliding out.
    property var _toastData: null
    property bool _toastVisible: false
    property bool _toastAlive: false

    function _pageOrder(p: string): int {
        if (p === "library") return 1;
        if (p === "playlists") return 2;
        if (p === "settings") return 3;
        return 0;
    }

    function _pageUrl(p: string): string {
        if (p === "library") return Qt.resolvedUrl("LibraryPage.qml");
        if (p === "playlists") return Qt.resolvedUrl("PlaylistsPage.qml");
        if (p === "settings") return Qt.resolvedUrl("SettingsPage.qml");
        return Qt.resolvedUrl("HomePage.qml");
    }

    function _focusCurrentPage(): void {
        if (pageLoader.item && typeof pageLoader.item.forceActiveFocus === "function")
            pageLoader.item.forceActiveFocus();
        else
            pageLoader.forceActiveFocus();
    }

    function _startPageTransition(nextPage: string): void {
        if (nextPage === root._shownPage && !root._transitioning) {
            return;
        }
        if (!root._shownPage)
            return;
        const dir = root._pageOrder(nextPage) >= root._pageOrder(root._shownPage) ? 1 : -1;
        root._pageDir = dir;

        if (VideoStyle.reducedMotion) {
            pageTransition.stop();
            pageEnterAnim.stop();
            root._transitioning = false;
            root._shownPage = nextPage;
            root._pageOpacity = 1.0;
            root._pageShiftY = 0.0;
            Qt.callLater(root._focusCurrentPage);
            return;
        }

        // If already exiting/entering, redirect to the latest chosen page without jumping.
        if (root._transitioning) {
            if (pageEnterAnim.running) {
                pageEnterAnim.stop();
                pageTransition.restart();
            }
            return;
        }

        root._transitioning = true;
        pageEnterAnim.stop();
        pageTransition.restart();
    }

    onActivePageChanged: root._startPageTransition(root.activePage)

    SequentialAnimation {
        id: pageTransition

        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_pageOpacity"
                to: 0.0
                duration: Math.max(1, Math.round(VideoStyle.durationExit / 2))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                target: root
                property: "_pageShiftY"
                to: -root._pageDir * Math.round(VideoStyle.pageShift * 0.5)
                duration: Math.max(1, Math.round(VideoStyle.durationExit / 2))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }

        ScriptAction {
            script: {
                root._shownPage = root.activePage;
                root._pageShiftY = root._pageDir * VideoStyle.pageShift;
                root._pageOpacity = 0.0;
                Qt.callLater(function () {
                    root._focusCurrentPage();
                    pageEnterAnim.restart();
                });
            }
        }
    }

    ParallelAnimation {
        id: pageEnterAnim

        NumberAnimation {
            target: root
            property: "_pageOpacity"
            to: 1.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        NumberAnimation {
            target: root
            property: "_pageShiftY"
            to: 0.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        onFinished: {
            root._transitioning = false;
            if (root._shownPage !== root.activePage)
                root._startPageTransition(root.activePage);
            else
                root._focusCurrentPage();
        }
    }

    Connections {
        target: VideoStore
        function onCurrentToastChanged() {
            const t = VideoStore.currentToast;
            if (t !== null) {
                toastExitTimer.stop();
                root._toastData = t;
                if (!root._toastAlive) {
                    root._toastAlive = true;
                    if (VideoStyle.reducedMotion) {
                        root._toastVisible = true;
                    } else {
                        root._toastVisible = false;
                        Qt.callLater(function () { root._toastVisible = true; });
                    }
                } else {
                    root._toastVisible = true;
                }
            } else {
                root._toastVisible = false;
                if (VideoStyle.reducedMotion) {
                    toastExitTimer.stop();
                    root._toastAlive = false;
                    root._toastData = null;
                } else if (root._toastAlive) {
                    toastExitTimer.restart();
                }
            }
        }
    }

    Timer {
        id: toastExitTimer
        interval: Math.max(1, VideoStyle.durationExit)
        repeat: false
        onTriggered: {
            if (VideoStore.currentToast === null) {
                root._toastAlive = false;
                root._toastData = null;
            }
        }
    }

    focus: true

    Component.onCompleted: {
        root._shownPage = root.activePage;
        VideoLibrary.enter();
        if (VideoStore.currentToast !== null) {
            root._toastData = VideoStore.currentToast;
            root._toastAlive = true;
            root._toastVisible = true;
        }
    }

    Component.onDestruction: {
        pageTransition.stop();
        pageEnterAnim.stop();
        toastExitTimer.stop();
        VideoLibrary.leave();
    }

    function openFile(): void {
        if (root.hostWindow && typeof root.hostWindow.pickFile === "function")
            root.hostWindow.pickFile();
    }

    function addFolder(): void {
        if (root.hostWindow && typeof root.hostWindow.pickFolder === "function")
            root.hostWindow.pickFolder();
    }

    function openUrl(): void {
        if (root.hostWindow && typeof root.hostWindow.openUrlSheet === "function")
            root.hostWindow.openUrlSheet();
    }

    function importPlaylist(): void {
        if (root.hostWindow && typeof root.hostWindow.pickPlaylistFile === "function")
            root.hostWindow.pickPlaylistFile();
    }

    function closeWindow(): void {
        if (root.hostWindow && typeof root.hostWindow.close === "function")
            root.hostWindow.close();
    }

    Rectangle {
        anchors.fill: parent
        color: VideoStyle.colBackground
    }

    HomeTopBar {
        id: topBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 64
        compact: root.compact
        railOpen: root.railExpanded
        onToggleRailRequested: VideoStore.set("railOpen", !VideoStore.opt("railOpen"))
        onOpenFileRequested: root.openFile()
        onAddFolderRequested: root.addFolder()
        onOpenUrlRequested: root.openUrl()
        onCloseRequested: root.closeWindow()
    }

    HomeRail {
        id: rail
        visible: !root.compact
        anchors.top: topBar.bottom
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.pageGap
        anchors.bottomMargin: root.pageGap
        expanded: root.railExpanded
        currentPage: root.activePage
        onPageSelected: id => VideoStore.page = id
    }

    // Page slab
    Rectangle {
        id: pageSlab
        anchors.top: topBar.bottom
        anchors.left: root.compact ? parent.left : rail.right
        anchors.right: parent.right
        anchors.bottom: root.compact ? bottomBar.top : parent.bottom
        anchors.leftMargin: root.pageGap
        anchors.rightMargin: root.pageGap + root.sheetInset
        anchors.bottomMargin: root.pageGap
        radius: Appearance.rounding.windowRounding ?? VideoStyle.radiusVeryLarge
        color: Appearance.colors.colLayer1
        clip: true

        Loader {
            id: pageLoader
            anchors.fill: parent
            focus: true
            asynchronous: false
            source: root._shownPage ? root._pageUrl(root._shownPage) : ""
            opacity: root._pageOpacity
            transform: Translate {
                y: root._pageShiftY
            }
            onLoaded: {
                if (item && "shell" in item)
                    item.shell = root;
                Qt.callLater(root._focusCurrentPage);
            }
        }
    }

    HomeBottomBar {
        id: bottomBar
        visible: root.compact
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.pageGap
        anchors.rightMargin: root.pageGap
        anchors.bottomMargin: root.pageGap
        height: 68
        currentPage: root.activePage
        onPageSelected: id => VideoStore.page = id
    }

    // Transient toast banner at the bottom center.
    Loader {
        active: root._toastAlive
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: root.compact ? bottomBar.top : parent.bottom
        anchors.bottomMargin: 20
        z: 20
        sourceComponent: Rectangle {
            readonly property var toast: root._toastData
            height: 44
            width: Math.min(root.width - 48, toastRow.implicitWidth + 28)
            radius: VideoStyle.pill(height)
            color: VideoStyle.colPill
            opacity: root._toastVisible ? 1.0 : 0.0
            transform: Translate {
                y: root._toastVisible ? 0 : 18
                Behavior on y {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: root._toastVisible ? VideoStyle.durationEnter : VideoStyle.durationExit
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root._toastVisible ? VideoStyle.curveEnter : VideoStyle.curveExit
                    }
                }
            }
            Behavior on opacity {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: root._toastVisible ? VideoStyle.durationFast : VideoStyle.durationExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root._toastVisible ? VideoStyle.curveFast : VideoStyle.curveExit
                }
            }

            RowLayout {
                id: toastRow
                anchors.centerIn: parent
                spacing: 10

                MaterialSymbol {
                    visible: Boolean(toast && toast.icon)
                    text: toast ? toast.icon : ""
                    iconSize: 18
                    color: VideoStyle.colText
                }

                StyledText {
                    text: toast ? toast.text : ""
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colText
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: Boolean(toast && toast.actionLabel)
                    implicitHeight: 28
                    implicitWidth: actionLbl.implicitWidth + 16
                    radius: VideoStyle.pill(height)
                    color: VideoStyle.colPrimary

                    StyledText {
                        id: actionLbl
                        anchors.centerIn: parent
                        text: toast ? toast.actionLabel : ""
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colOnPrimary
                    }

                    TapHandler {
                        onTapped: VideoStore.triggerToastAction()
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
    }
}

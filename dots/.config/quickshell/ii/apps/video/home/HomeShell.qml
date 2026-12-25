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

    focus: true

    Component.onCompleted: {
        VideoLibrary.enter();
    }

    Component.onDestruction: {
        VideoLibrary.leave();
    }

    function openFile(): void {
        if (root.hostWindow && typeof root.hostWindow.pickFile === "function")
            root.hostWindow.pickFile();
    }

    function openFolder(addToLibrary: bool): void {
        if (root.hostWindow && typeof root.hostWindow.pickFolder === "function")
            root.hostWindow.pickFolder(Boolean(addToLibrary));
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
        onOpenFolderRequested: root.openFolder(false)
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
        anchors.rightMargin: root.pageGap
        anchors.bottomMargin: root.pageGap
        radius: Appearance.rounding.windowRounding ?? VideoStyle.radiusVeryLarge
        color: Appearance.colors.colLayer1
        clip: true

        Loader {
            id: pageLoader
            anchors.fill: parent
            focus: true
            asynchronous: false
            source: {
                if (root.activePage === "library") return Qt.resolvedUrl("LibraryPage.qml");
                if (root.activePage === "playlists") return Qt.resolvedUrl("PlaylistsPage.qml");
                if (root.activePage === "settings") return Qt.resolvedUrl("SettingsPage.qml");
                return Qt.resolvedUrl("HomePage.qml");
            }
            onLoaded: {
                if (item && "shell" in item)
                    item.shell = root;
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
        active: VideoStore.currentToast !== null
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: root.compact ? bottomBar.top : parent.bottom
        anchors.bottomMargin: 20
        z: 20
        sourceComponent: Rectangle {
            readonly property var toast: VideoStore.currentToast
            height: 44
            width: Math.min(root.width - 48, toastRow.implicitWidth + 28)
            radius: VideoStyle.pill(height)
            color: VideoStyle.colPill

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

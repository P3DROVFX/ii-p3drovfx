pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Popup {
    id: root

    property var targetItem: null
    property bool confirmTrash: false
    property int _openOrigin: Item.TopLeft
    property int _openSeq: 0

    padding: 8
    implicitWidth: 256
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    transformOrigin: root._openOrigin

    function openFor(itemData: var, gx: real, gy: real): void {
        if (!itemData || !itemData.path)
            return;
        root.targetItem = itemData;
        root.confirmTrash = false;
        const hostW = root.parent ? root.parent.width : 1200;
        const hostH = root.parent ? root.parent.height : 800;
        const w = root.implicitWidth;
        const estH = 380;
        let ox = gx;
        let oy = gy;
        let fromRight = false;
        let fromBottom = false;
        if (gx + w > hostW - 8) {
            ox = gx - w;
            fromRight = true;
        }
        if (gy + estH > hostH - 8 && gy - estH >= 8) {
            oy = gy - estH;
            fromBottom = true;
        }
        root.x = Math.max(8, Math.min(ox, hostW - w - 8));
        root.y = Math.max(8, Math.min(oy, hostH - Math.min(estH, hostH - 16) - 8));
        if (fromRight && fromBottom)
            root._openOrigin = Item.BottomRight;
        else if (fromRight)
            root._openOrigin = Item.TopRight;
        else if (fromBottom)
            root._openOrigin = Item.BottomLeft;
        else
            root._openOrigin = Item.TopLeft;
        root._openSeq = root._openSeq + 1;
        if (root.opened)
            root.close();
        root.open();
    }

    onOpened: {
        // Re-clamp y once real implicitHeight is known.
        const hostH = root.parent ? root.parent.height : 800;
        if (root.y + root.height > hostH - 8)
            root.y = Math.max(8, hostH - root.height - 8);
    }

    enter: Transition {
        enabled: !VideoStyle.reducedMotion
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: VideoStyle.durationEnter
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
            NumberAnimation {
                property: "scale"
                from: 0.86
                to: 1.0
                duration: VideoStyle.durationEnter
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
        }
    }

    exit: Transition {
        enabled: !VideoStyle.reducedMotion
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                to: 0.0
                duration: VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                property: "scale"
                to: 0.94
                duration: VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }
    }

    background: Rectangle {
        id: bgRect
        radius: VideoStyle.radiusLarge
        color: Appearance.m3colors.m3surfaceContainerHigh
        clip: true
    }

    contentItem: Item {
        id: bodyWrap
        implicitWidth: 240
        width: 240
        implicitHeight: root.confirmTrash ? confirmBox.implicitHeight : rowsCol.implicitHeight
        height: implicitHeight
        clip: true

        Behavior on implicitHeight {
            enabled: root.opened && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationDefault
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveDefault
            }
        }

        ColumnLayout {
            id: rowsCol
            width: bodyWrap.width
            spacing: 2
            opacity: root.confirmTrash ? 0.0 : 1.0
            visible: opacity > 0.01
            enabled: !root.confirmTrash

            Behavior on opacity {
                enabled: root.opened && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }

            readonly property string p: root.targetItem ? String(root.targetItem.path || "") : ""
            readonly property bool isFav: {
                const _ = VideoStore.historyRev;
                return p ? VideoStore.isFavorite(p) : false;
            }
            readonly property bool isWatched: {
                const _ = VideoStore.historyRev;
                return (p && typeof VideoStore.isWatched === "function") ? VideoStore.isWatched(p) : false;
            }
            readonly property bool isMissing: Boolean(root.targetItem && root.targetItem.missing)
            readonly property bool canReveal: !isMissing && !VideoStore.isUrl(p)
            readonly property real outerR: VideoStyle.roundingScale === 0 ? 0 : Math.max(8, VideoStyle.radiusLarge - 6)
            readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6

            component MenuRow: AbstractButton {
                id: rowBtn
                property string iconName: ""
                property string label: ""
                property bool danger: false
                property bool firstRow: false
                property bool lastRow: false
                property int staggerIndex: 0
                property real _enterX: 0
                property real _enterOpacity: 1

                Layout.fillWidth: true
                Layout.preferredHeight: 38
                hoverEnabled: true
                opacity: _enterOpacity

                transform: Translate {
                    x: rowBtn._enterX
                }

                SequentialAnimation {
                    id: staggerAnim
                    PauseAnimation { duration: Math.max(0, rowBtn.staggerIndex * 15) }
                    ParallelAnimation {
                        NumberAnimation {
                            target: rowBtn
                            property: "_enterX"
                            from: 8
                            to: 0
                            duration: VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                        NumberAnimation {
                            target: rowBtn
                            property: "_enterOpacity"
                            from: 0
                            to: 1
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
                }

                function _restartStagger(): void {
                    staggerAnim.stop();
                    if (VideoStyle.reducedMotion || !rowBtn.visible) {
                        rowBtn._enterX = 0;
                        rowBtn._enterOpacity = 1;
                        return;
                    }
                    rowBtn._enterX = 8;
                    rowBtn._enterOpacity = 0;
                    staggerAnim.start();
                }

                Connections {
                    target: root
                    function on_OpenSeqChanged() {
                        if (root.visible || root.opened)
                            rowBtn._restartStagger();
                    }
                    function onAboutToShow() {
                        rowBtn._restartStagger();
                    }
                }

                background: Rectangle {
                    topLeftRadius: rowBtn.firstRow ? rowsCol.outerR : rowsCol.innerR
                    topRightRadius: rowBtn.firstRow ? rowsCol.outerR : rowsCol.innerR
                    bottomLeftRadius: rowBtn.lastRow ? rowsCol.outerR : rowsCol.innerR
                    bottomRightRadius: rowBtn.lastRow ? rowsCol.outerR : rowsCol.innerR
                    color: {
                        if (rowBtn.danger)
                            return rowBtn.hovered ? VideoStyle.colErrorContainer : "transparent";
                        return rowBtn.hovered ? VideoStyle.colFieldHover : "transparent";
                    }

                    Behavior on color {
                        enabled: !VideoStyle.reducedMotion
                        ColorAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
                }

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    MaterialSymbol {
                        text: rowBtn.iconName
                        iconSize: 18
                        fill: rowBtn.hovered ? 1 : 0
                        color: rowBtn.danger && rowBtn.hovered ? VideoStyle.colOnErrorContainer
                            : rowBtn.danger ? VideoStyle.colError
                            : VideoStyle.colText
                        transform: Translate {
                            x: rowBtn.hovered ? 2 : 0
                            Behavior on x {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveFast
                                }
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: rowBtn.label
                        font.family: VideoStyle.family
                        font.pixelSize: 13
                        font.variableAxes: VideoStyle.axesText
                        color: rowBtn.danger && rowBtn.hovered ? VideoStyle.colOnErrorContainer
                            : rowBtn.danger ? VideoStyle.colError
                            : VideoStyle.colText
                        elide: Text.ElideRight
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }

            MenuRow {
                visible: !rowsCol.isMissing
                firstRow: true
                staggerIndex: 0
                iconName: "play_arrow"
                label: Translation.tr("Play")
                onClicked: {
                    VideoStore.open([root.targetItem], { play: true });
                    root.close();
                }
            }
            MenuRow {
                visible: !rowsCol.isMissing
                staggerIndex: 1
                iconName: "playlist_play"
                label: Translation.tr("Play next")
                onClicked: {
                    VideoQueue.insertNext(root.targetItem);
                    VideoStore.toast(Translation.tr("Added to play next"), "playlist_play", "", null);
                    root.close();
                }
            }
            MenuRow {
                visible: !rowsCol.isMissing
                staggerIndex: 2
                iconName: "queue"
                label: Translation.tr("Add to queue")
                onClicked: {
                    VideoStore.open([root.targetItem], { enqueue: true, play: false });
                    VideoStore.toast(Translation.tr("Added to queue"), "queue", "", null);
                    root.close();
                }
            }
            MenuRow {
                firstRow: rowsCol.isMissing
                staggerIndex: 3
                iconName: rowsCol.isFav ? "heart_broken" : "favorite"
                label: rowsCol.isFav ? Translation.tr("Remove from favourites") : Translation.tr("Add to favourites")
                onClicked: {
                    VideoStore.toggleFavorite(rowsCol.p);
                    root.close();
                }
            }
            MenuRow {
                visible: !rowsCol.isMissing
                staggerIndex: 4
                iconName: rowsCol.isWatched ? "visibility_off" : "check_circle"
                label: rowsCol.isWatched ? Translation.tr("Mark as unwatched") : Translation.tr("Mark as watched")
                onClicked: {
                    if (typeof VideoStore.setWatched === "function")
                        VideoStore.setWatched(rowsCol.p, !rowsCol.isWatched);
                    root.close();
                }
            }
            MenuRow {
                visible: rowsCol.canReveal
                staggerIndex: 5
                iconName: "folder_open"
                label: Translation.tr("Show in file manager")
                onClicked: {
                    actionProc.command = ["python3", VideoStore.libraryScriptPath, "reveal", "--path", rowsCol.p];
                    actionProc.running = true;
                    root.close();
                }
            }
            MenuRow {
                staggerIndex: 6
                iconName: "content_copy"
                label: Translation.tr("Copy path")
                onClicked: {
                    Quickshell.clipboardText = rowsCol.p;
                    VideoStore.toast(Translation.tr("Path copied"), "content_copy", "", null);
                    root.close();
                }
            }
            MenuRow {
                lastRow: !rowsCol.canReveal
                staggerIndex: 7
                iconName: "history"
                label: rowsCol.isMissing ? Translation.tr("Forget") : Translation.tr("Remove from history")
                onClicked: {
                    VideoStore.forget(rowsCol.p);
                    root.close();
                }
            }
            MenuRow {
                visible: rowsCol.canReveal
                lastRow: true
                staggerIndex: 8
                iconName: "delete"
                label: Translation.tr("Move to trash")
                danger: true
                onClicked: root.confirmTrash = true
            }
        }

        // In-place confirmation for moving to trash
        ColumnLayout {
            id: confirmBox
            width: bodyWrap.width
            anchors.verticalCenter: parent.verticalCenter
            opacity: root.confirmTrash ? 1.0 : 0.0
            visible: opacity > 0.01
            enabled: root.confirmTrash
            spacing: 10

            Behavior on opacity {
                enabled: root.opened && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Layout.topMargin: 6
                wrapMode: Text.Wrap
                text: Translation.tr("Move this file to the trash?")
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Layout.bottomMargin: 6
                spacing: 6

                AbstractButton {
                    id: cancelTrashBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    hoverEnabled: true
                    onClicked: root.confirmTrash = false
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: cancelTrashBtn.hovered ? VideoStyle.colFieldHover : VideoStyle.colField
                        Behavior on color {
                            enabled: !VideoStyle.reducedMotion
                            ColorAnimation { duration: VideoStyle.durationFast }
                        }
                    }
                    contentItem: StyledText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Cancel")
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colText
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }

                AbstractButton {
                    id: confirmTrashBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    hoverEnabled: true
                    onClicked: {
                        const target = rowsCol.p;
                        trashProc.targetPath = target;
                        trashProc.command = ["python3", VideoStore.libraryScriptPath, "trash", "--path", target];
                        trashProc.running = true;
                        root.close();
                    }
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: confirmTrashBtn.hovered ? VideoStyle.colError : VideoStyle.colErrorContainer
                        Behavior on color {
                            enabled: !VideoStyle.reducedMotion
                            ColorAnimation { duration: VideoStyle.durationFast }
                        }
                    }
                    contentItem: StyledText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Trash")
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesStrong
                        color: confirmTrashBtn.hovered ? VideoStyle.colOnError : VideoStyle.colOnErrorContainer
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
    }

    Process {
        id: actionProc
    }

    Process {
        id: trashProc
        property string targetPath: ""
        onExited: code => {
            if (code === 0) {
                VideoStore.forget(targetPath);
                VideoLibrary.scan(true);
                VideoStore.toast(Translation.tr("Moved to trash"), "delete", "", null);
            } else {
                VideoStore.toast(Translation.tr("Could not move to trash"), "error", "", null);
            }
            targetPath = "";
        }
    }
}

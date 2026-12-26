pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property var session: null
    property bool savingPlaylist: false
    property int dragFromIndex: -1

    readonly property bool isShuffle: Boolean(VideoStore.opt("shuffle"))
    readonly property bool isLoopQueue: Boolean(VideoStore.opt("loopQueue"))
    readonly property real totalDur: VideoQueue.totalDuration
    readonly property bool hasUnknownDur: {
        const _ = VideoQueue.rev;
        for (let i = 0; i < VideoQueue.items.length; i++) {
            if (Number(VideoQueue.items[i]?.dur ?? 0) <= 0)
                return true;
        }
        return false;
    }
    readonly property int itemCount: {
        const _ = VideoQueue.rev;
        return VideoQueue.items.length;
    }

    function _localPath(u: var): string {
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

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header action row
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "add"
                kind: "tonal"
                tooltipText: Translation.tr("Add files")
                onClicked: {
                    if (root.session?.window?.pickQueueFiles)
                        root.session.window.pickQueueFiles();
                }
            }

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "create_new_folder"
                kind: "tonal"
                tooltipText: Translation.tr("Add folder")
                onClicked: {
                    if (root.session?.window?.pickQueueFolder)
                        root.session.window.pickQueueFolder();
                }
            }

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "shuffle"
                checked: root.isShuffle
                tooltipText: Translation.tr("Shuffle")
                onClicked: VideoStore.set("shuffle", !root.isShuffle)
            }

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "repeat"
                checked: root.isLoopQueue
                tooltipText: Translation.tr("Loop queue")
                onClicked: VideoStore.set("loopQueue", !root.isLoopQueue)
            }

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "playlist_add"
                checked: root.savingPlaylist
                enabled: root.itemCount > 0
                tooltipText: Translation.tr("Save as playlist")
                onClicked: {
                    root.savingPlaylist = !root.savingPlaylist;
                    if (root.savingPlaylist)
                        playlistInput.forceActiveFocus();
                }
            }

            Item { Layout.fillWidth: true }

            VideoIconButton {
                size: 36
                iconSize: 18
                iconName: "delete_sweep"
                enabled: root.itemCount > 0
                tooltipText: Translation.tr("Clear queue")
                onClicked: VideoQueue.clear()
            }
        }

        // Inline save-as-playlist input row
        Rectangle {
            visible: opacity > 0.01
            opacity: root.savingPlaylist ? 1.0 : 0.0
            Layout.fillWidth: true
            Layout.preferredHeight: root.savingPlaylist ? 44 : 0
            clip: true
            radius: VideoStyle.radiusSmall
            color: VideoStyle.colField

            Behavior on opacity {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
            Behavior on Layout.preferredHeight {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationDefault
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveDefault
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 6
                spacing: 6

                TextInput {
                    id: playlistInput
                    Layout.fillWidth: true
                    color: VideoStyle.colText
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    selectByMouse: true
                    clip: true
                    onAccepted: saveBtn.clicked()

                    StyledText {
                        visible: !playlistInput.text
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Playlist name…")
                        font.family: VideoStyle.family
                        font.pixelSize: 13
                        color: VideoStyle.colSubtext
                    }
                }

                VideoIconButton {
                    id: saveBtn
                    size: 32
                    iconSize: 18
                    iconName: "check"
                    kind: "filled"
                    enabled: playlistInput.text.trim().length > 0
                    tooltipText: Translation.tr("Save")
                    onClicked: {
                        const name = playlistInput.text.trim();
                        if (name && VideoQueue.savePlaylist(name, VideoQueue.items)) {
                            VideoStore.toast(Translation.tr("Playlist saved"), "playlist_add_check", "", null);
                            playlistInput.text = "";
                            root.savingPlaylist = false;
                        }
                    }
                }
            }
        }

        // Queue list with rounded clip and drop area
        ClippingRectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "transparent"
            radius: VideoStyle.roundingScale === 0 ? 0 : Math.min(VideoStyle.radiusSmall, 14)

            ListView {
                id: queueList
                anchors.fill: parent
                spacing: 4
                bottomMargin: 8
                reuseItems: true
                model: {
                    const _ = VideoQueue.rev;
                    return VideoQueue.items;
                }

                add: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            from: 0; to: 1
                            duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                        NumberAnimation {
                            property: "scale"
                            from: 0.96; to: 1
                            duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationSmall
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveSmall
                        }
                    }
                }
                remove: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            to: 0
                            duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationExit
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveExit
                        }
                        NumberAnimation {
                            property: "scale"
                            to: 0.96
                            duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationExit
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveExit
                        }
                    }
                }
                move: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                displaced: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: VideoStyle.reducedMotion ? 0 : VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }

                delegate: Rectangle {
                    id: rowCard
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === VideoQueue.index
                    readonly property string itemPath: String(modelData?.path ?? "")
                    readonly property real itemDur: Number(modelData?.dur ?? 0)
                    readonly property string thumbPath: {
                        const _ = VideoLibrary.metaRev !== undefined ? VideoLibrary.metaRev : 0;
                        return (typeof VideoLibrary.thumb === "function" && itemPath)
                            ? String(VideoLibrary.thumb(itemPath) || "")
                            : "";
                    }

                    function _wantThumb(): void {
                        if (rowCard.itemPath && !rowCard.thumbPath && typeof VideoLibrary.requestThumb === "function")
                            VideoLibrary.requestThumb(rowCard.itemPath);
                    }
                    function _dropThumb(): void {
                        if (rowCard.itemPath && typeof VideoLibrary.cancelThumb === "function")
                            VideoLibrary.cancelThumb(rowCard.itemPath);
                    }

                    Component.onCompleted: rowCard._wantThumb()
                    Component.onDestruction: rowCard._dropThumb()
                    onItemPathChanged: rowCard._wantThumb()
                    ListView.onReused: rowCard._wantThumb()
                    ListView.onPooled: rowCard._dropThumb()

                    width: queueList.width
                    height: 58
                    radius: VideoStyle.radiusSmall
                    color: rowCard.isCurrent
                        ? VideoStyle.colSecondaryContainer
                        : (rowHover.hovered ? VideoStyle.colFieldHover : VideoStyle.colField)

                    Behavior on color {
                        enabled: !VideoStyle.reducedMotion
                        ColorAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }

                    HoverHandler { id: rowHover }

                    MouseArea {
                        anchors.fill: parent
                        anchors.leftMargin: 28
                        anchors.rightMargin: 36
                        cursorShape: Qt.PointingHandCursor
                        onClicked: VideoStore.switchToQueueItem(rowCard.index)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 6
                        spacing: 8

                        // Drag handle for reordering
                        Item {
                            Layout.preferredWidth: 22
                            Layout.fillHeight: true

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: rowCard.isCurrent ? "graphic_eq" : "drag_indicator"
                                iconSize: 18
                                color: rowCard.isCurrent ? VideoStyle.colOnSecondaryContainer : VideoStyle.colSubtext
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.SizeVerCursor
                                onPressed: root.dragFromIndex = rowCard.index
                                onReleased: mouse => {
                                    if (root.dragFromIndex < 0)
                                        return;
                                    const posInList = mapToItem(queueList, mouse.x, mouse.y);
                                    const target = queueList.indexAt(posInList.x, posInList.y);
                                    if (target >= 0 && target !== root.dragFromIndex)
                                        VideoQueue.move(root.dragFromIndex, target);
                                    root.dragFromIndex = -1;
                                }
                                onCanceled: root.dragFromIndex = -1
                            }
                        }

                        // Thumbnail (bounded sourceSize for low RAM)
                        Rectangle {
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 38
                            radius: VideoStyle.roundingScale === 0 ? 0 : 8
                            color: rowCard.isCurrent ? VideoStyle.colPrimary : VideoStyle.colPill
                            clip: true

                            MaterialSymbol {
                                visible: thumbImg.status !== Image.Ready
                                anchors.centerIn: parent
                                text: "movie"
                                iconSize: 18
                                color: rowCard.isCurrent ? VideoStyle.colOnPrimary : VideoStyle.colSubtext
                            }

                            Image {
                                id: thumbImg
                                anchors.fill: parent
                                source: rowCard.thumbPath ? ("file://" + rowCard.thumbPath) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                sourceSize.width: 128
                                sourceSize.height: 76
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: String(rowCard.modelData?.title || "")
                                font.family: VideoStyle.family
                                font.pixelSize: 13
                                font.variableAxes: rowCard.isCurrent ? VideoStyle.axesStrong : VideoStyle.axesText
                                color: rowCard.isCurrent ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
                            }

                            StyledText {
                                visible: rowCard.itemDur > 0
                                text: VideoStyle.formatTime(rowCard.itemDur, rowCard.itemDur >= 3600)
                                font.family: VideoStyle.family
                                font.pixelSize: 11
                                font.variableAxes: VideoStyle.axesDigits
                                color: rowCard.isCurrent ? VideoStyle.colOnSecondaryContainer : VideoStyle.colSubtext
                                opacity: 0.85
                            }
                        }

                        VideoIconButton {
                            size: 28
                            iconSize: 16
                            iconName: "close"
                            visible: rowHover.hovered || rowCard.isCurrent
                            tooltipText: Translation.tr("Remove")
                            onClicked: VideoQueue.remove(rowCard.index)
                        }
                    }
                }
            }

            // Empty state
            Column {
                visible: opacity > 0.01
                opacity: root.itemCount === 0 ? 1.0 : 0.0
                anchors.centerIn: parent
                spacing: 8

                Behavior on opacity {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }

                MaterialShape {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: 48
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: VideoStyle.colField

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "queue_music"
                        iconSize: 22
                        color: VideoStyle.colSubtext
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Translation.tr("Queue is empty")
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    color: VideoStyle.colSubtext
                }
            }

            DropArea {
                anchors.fill: parent
                onDropped: drop => {
                    if (!drop.hasUrls || drop.urls.length === 0)
                        return;
                    const paths = [];
                    for (let i = 0; i < drop.urls.length; i++)
                        paths.push(root._localPath(drop.urls[i]));
                    VideoStore.open(paths, { enqueue: true, play: false });
                    drop.acceptProposedAction();
                }
            }
        }

        // Footer: total count and duration
        Rectangle {
            Layout.fillWidth: true
            height: 36
            radius: VideoStyle.radiusSmall
            color: VideoStyle.colField

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12

                StyledText {
                    text: Translation.tr("%1 items").arg(root.itemCount)
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colSubtext
                }

                Item { Layout.fillWidth: true }

                StyledText {
                    visible: root.totalDur > 0
                    text: VideoStyle.formatTime(root.totalDur, root.totalDur >= 3600) + (root.hasUnknownDur ? "+" : "")
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesDigits
                    color: VideoStyle.colText
                }
            }
        }
    }
}

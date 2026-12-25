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

    padding: 8
    implicitWidth: 256
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    function openFor(itemData: var, gx: real, gy: real): void {
        if (!itemData || !itemData.path)
            return;
        root.targetItem = itemData;
        root.confirmTrash = false;
        const hostW = root.parent ? root.parent.width : 1200;
        const hostH = root.parent ? root.parent.height : 800;
        root.x = Math.max(8, Math.min(gx, hostW - root.implicitWidth - 8));
        root.y = Math.max(8, Math.min(gy, hostH - root.implicitHeight - 8));
        root.open();
    }

    background: Rectangle {
        radius: VideoStyle.radiusLarge
        color: Appearance.m3colors.m3surfaceContainerHigh
    }

    contentItem: ColumnLayout {
        id: col
        implicitWidth: 240
        width: 240
        spacing: 2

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

        component MenuRow: AbstractButton {
            id: rowBtn
            property string iconName: ""
            property string label: ""
            property bool danger: false

            Layout.fillWidth: true
            Layout.preferredHeight: 38
            hoverEnabled: true

            background: Rectangle {
                radius: VideoStyle.radiusSmall
                color: {
                    if (rowBtn.danger)
                        return rowBtn.hovered ? VideoStyle.colErrorContainer : "transparent";
                    return rowBtn.hovered ? VideoStyle.colFieldHover : "transparent";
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
                    color: rowBtn.danger && rowBtn.hovered ? VideoStyle.colOnErrorContainer
                        : rowBtn.danger ? VideoStyle.colError
                        : VideoStyle.colText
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
            visible: !col.isMissing && !root.confirmTrash
            iconName: "play_arrow"
            label: Translation.tr("Play")
            onClicked: {
                VideoStore.open([root.targetItem], { play: true });
                root.close();
            }
        }
        MenuRow {
            visible: !col.isMissing && !root.confirmTrash
            iconName: "playlist_play"
            label: Translation.tr("Play next")
            onClicked: {
                VideoQueue.insertNext(root.targetItem);
                VideoStore.toast(Translation.tr("Added to play next"), "playlist_play", "", null);
                root.close();
            }
        }
        MenuRow {
            visible: !col.isMissing && !root.confirmTrash
            iconName: "queue"
            label: Translation.tr("Add to queue")
            onClicked: {
                VideoStore.open([root.targetItem], { enqueue: true, play: false });
                VideoStore.toast(Translation.tr("Added to queue"), "queue", "", null);
                root.close();
            }
        }
        MenuRow {
            visible: !root.confirmTrash
            iconName: col.isFav ? "heart_broken" : "favorite"
            label: col.isFav ? Translation.tr("Remove from favourites") : Translation.tr("Add to favourites")
            onClicked: {
                VideoStore.toggleFavorite(col.p);
                root.close();
            }
        }
        MenuRow {
            visible: !col.isMissing && !root.confirmTrash
            iconName: col.isWatched ? "visibility_off" : "check_circle"
            label: col.isWatched ? Translation.tr("Mark as unwatched") : Translation.tr("Mark as watched")
            onClicked: {
                if (typeof VideoStore.setWatched === "function")
                    VideoStore.setWatched(col.p, !col.isWatched);
                root.close();
            }
        }
        MenuRow {
            visible: !col.isMissing && !VideoStore.isUrl(col.p) && !root.confirmTrash
            iconName: "folder_open"
            label: Translation.tr("Show in file manager")
            onClicked: {
                actionProc.command = ["python3", VideoStore.libraryScriptPath, "reveal", "--path", col.p];
                actionProc.running = true;
                root.close();
            }
        }
        MenuRow {
            visible: !root.confirmTrash
            iconName: "content_copy"
            label: Translation.tr("Copy path")
            onClicked: {
                Quickshell.clipboardText = col.p;
                VideoStore.toast(Translation.tr("Path copied"), "content_copy", "", null);
                root.close();
            }
        }
        MenuRow {
            visible: !root.confirmTrash
            iconName: "history"
            label: col.isMissing ? Translation.tr("Forget") : Translation.tr("Remove from history")
            onClicked: {
                VideoStore.forget(col.p);
                root.close();
            }
        }
        MenuRow {
            visible: !col.isMissing && !VideoStore.isUrl(col.p) && !root.confirmTrash
            iconName: "delete"
            label: Translation.tr("Move to trash")
            danger: true
            onClicked: root.confirmTrash = true
        }

        // In-place confirmation for moving to trash
        ColumnLayout {
            visible: root.confirmTrash
            Layout.fillWidth: true
            Layout.margins: 6
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: Translation.tr("Move this file to the trash?")
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                AbstractButton {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    hoverEnabled: true
                    onClicked: root.confirmTrash = false
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: VideoStyle.colField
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
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    hoverEnabled: true
                    onClicked: {
                        const target = col.p;
                        trashProc.targetPath = target;
                        trashProc.command = ["python3", VideoStore.libraryScriptPath, "trash", "--path", target];
                        trashProc.running = true;
                        root.close();
                    }
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: VideoStyle.colErrorContainer
                    }
                    contentItem: StyledText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Trash")
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colOnErrorContainer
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

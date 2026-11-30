pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Virtualized ListView row matching Expressive File Manager's FileTile.tsx:ListRow.
 */
Item {
    id: root

    property var item: ({})
    property bool selected: false
    property bool cut: false
    property bool dropOver: false
    property bool renaming: false
    property bool starred: false
    property string subText: ""
    property string customIcon: ""
    property string customHue: ""
    property Item dragSurface: null
    property bool dragEnabled: true
    property int tileSize: 146

    signal clicked(var mouse)
    signal doubleClicked()
    signal contextMenuRequested(real globalX, real globalY)
    signal renameCommitted(string newName)
    signal renameCancelled()
    signal dragStarted(real winX, real winY, bool copyMode)
    signal dragMoved(real winX, real winY, bool copyMode)
    signal dragDropped(real winX, real winY, bool copyMode)
    signal dragCancelled()

    readonly property bool isDir: !!(root.item?.isDir || root.item?.kind === "folder")
    readonly property bool isHidden: !!(root.item?.hidden || String(root.item?.name ?? "").startsWith("."))
    readonly property var hue: FileManagerStyle.hueTokens((root.isDir && root.customHue.length > 0) ? root.customHue : Fmt.hueForItem(root.item))
    readonly property bool isMedia: !isDir && (String(root.item?.kind ?? "") === "image" || String(root.item?.kind ?? "") === "video")
    readonly property string cachedThumb: {
        void FileManagerService.thumbRev;
        return isMedia ? FileManagerService.thumbFor(root.item?.path ?? "") : "";
    }
    readonly property string mediaSource: cachedThumb.length > 0
        ? ("file://" + cachedThumb)
        : (String(root.item?.kind ?? "") === "image" ? ("file://" + String(root.item?.path ?? "")) : "")
    readonly property int childCount: Number(root.item?.childCount ?? 0)

    readonly property real sizeT: Math.max(0, Math.min(1, (root.tileSize - 88) / 152.0))
    readonly property int thumbDim: Math.round(28 + sizeT * 46)
    readonly property int thumbBucket: thumbDim <= 40 ? 64 : (thumbDim <= 64 ? 128 : 192)
    readonly property bool compactWidth: root.width > 0 && root.width < 540
    readonly property bool tightWidth: root.width > 0 && root.width < 380

    implicitHeight: Math.round(38 + sizeT * 50)
    opacity: root.cut ? 0.45 : 1.0

    HoverHandler {
        id: rowHover
    }

    Item {
        anchors.fill: parent
        anchors.topMargin: 1
        anchors.bottomMargin: 1

        // Separate hover & selection layers (zero flicker on click)
        Rectangle {
            anchors.fill: parent
            radius: Math.min(24, Math.round(root.implicitHeight * 0.42))
            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
            opacity: (!root.selected && !root.dropOver && rowHover.hovered) ? 1.0 : 0.0
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Math.min(24, Math.round(root.implicitHeight * 0.42))
            color: root.dropOver ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colSecondaryContainer
            opacity: (root.selected || root.dropOver) ? 1.0 : 0.0
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            preventStealing: true

            property real pressX: 0
            property real pressY: 0
            property bool dragging: false
            property bool justDragged: false

            onPressed: mouse => {
                justDragged = false;
                dragging = false;
                if (mouse.button === Qt.LeftButton && !root.renaming) {
                    pressX = mouse.x;
                    pressY = mouse.y;
                }
            }
            onPositionChanged: mouse => {
                if (!(mouse.buttons & Qt.LeftButton) || !root.dragEnabled || root.renaming || !root.dragSurface)
                    return;
                const copyMod = (mouse.modifiers & Qt.ControlModifier) !== 0;
                if (!dragging) {
                    if (Math.abs(mouse.x - pressX) > 6 || Math.abs(mouse.y - pressY) > 6) {
                        dragging = true;
                        const pt = mapToItem(root.dragSurface, mouse.x, mouse.y);
                        root.dragStarted(pt.x, pt.y, copyMod);
                    }
                } else {
                    const pt = mapToItem(root.dragSurface, mouse.x, mouse.y);
                    root.dragMoved(pt.x, pt.y, copyMod);
                }
            }
            onReleased: mouse => {
                if (dragging) {
                    dragging = false;
                    justDragged = true;
                    const pt = mapToItem(root.dragSurface, mouse.x, mouse.y);
                    root.dragDropped(pt.x, pt.y, (mouse.modifiers & Qt.ControlModifier) !== 0);
                }
            }
            onCanceled: {
                if (dragging) {
                    dragging = false;
                    justDragged = true;
                    root.dragCancelled();
                }
            }
            onClicked: mouse => {
                if (justDragged) {
                    justDragged = false;
                    return;
                }
                if (mouse.button === Qt.RightButton) {
                    const pt = mapToGlobal(mouse.x, mouse.y);
                    root.contextMenuRequested(pt.x, pt.y);
                } else {
                    root.clicked(mouse);
                }
            }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton && !justDragged)
                    root.doubleClicked();
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 18
            spacing: 12

            // Name column (icon/thumb + label + star)
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ClippingRectangle {
                    implicitWidth: root.thumbDim
                    implicitHeight: root.thumbDim
                    radius: root.selected ? Math.round(root.thumbDim / 2) : Math.round(8 + root.sizeT * 8)
                    color: root.mediaSource.length > 0 ? FileManagerStyle.colSurfaceHigh : root.hue.container

                    Behavior on radius {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                    }

                    Image {
                        anchors.fill: parent
                        visible: root.mediaSource.length > 0
                        source: root.mediaSource
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        autoTransform: true
                        smooth: true
                        mipmap: true
                        sourceSize: Qt.size(root.thumbBucket, root.thumbBucket)
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: root.mediaSource.length === 0
                        text: (root.isDir && root.customIcon.length > 0) ? root.customIcon : Fmt.iconForItem(root.item)
                        iconSize: Math.round(16 + root.sizeT * 14)
                        fill: 1
                        color: root.hue.onContainer
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: root.isHidden
                        color: Qt.alpha(FileManagerStyle.colSurfaceLow, 0.45)
                    }
                }

                Loader {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 340
                    active: root.renaming
                    visible: active
                    sourceComponent: Rectangle {
                        implicitHeight: 30
                        radius: 10
                        color: FileManagerStyle.colSurface

                        TextInput {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            text: String(root.item?.name ?? "")
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            clip: true

                            Component.onCompleted: {
                                forceActiveFocus();
                                const dot = text.lastIndexOf(".");
                                if (!root.isDir && dot > 0)
                                    select(0, dot);
                                else
                                    selectAll();
                            }
                            onAccepted: root.renameCommitted(text)
                            Keys.onEscapePressed: root.renameCancelled()
                            onActiveFocusChanged: if (!activeFocus) root.renameCommitted(text)
                        }
                    }
                }

                ColumnLayout {
                    visible: !root.renaming
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: String(root.item?.name ?? "")
                        font.pixelSize: Math.round(12 + root.sizeT * 3)
                        font.weight: root.selected ? Font.Bold : Font.Medium
                        color: root.selected
                            ? FileManagerStyle.colOnSecondaryContainer
                            : (root.isHidden ? FileManagerStyle.colSubtext : FileManagerStyle.colOnSurface)
                    }

                    StyledText {
                        visible: root.implicitHeight >= 56
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.subText.length > 0
                            ? root.subText
                            : (root.isDir
                                ? `${root.childCount} ${root.childCount === 1 ? Translation.tr("item") : Translation.tr("items")}`
                                : Fmt.kindInfo(root.item?.kind).label)
                        font.pixelSize: 11
                        color: root.selected ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.72) : FileManagerStyle.colSubtext
                    }
                }

                MaterialSymbol {
                    visible: root.starred
                    text: "star"
                    iconSize: 16
                    fill: 1
                    color: FileManagerStyle.colAmber
                }
            }

            // Modified column (150px)
            StyledText {
                visible: !root.tightWidth
                Layout.preferredWidth: root.compactWidth ? 105 : 150
                elide: Text.ElideRight
                text: root.subText.length > 0 ? root.subText : Fmt.fmtAgo(root.item?.mtime ?? 0)
                font.pixelSize: Math.round(12 + root.sizeT * 1.5)
                font.variableAxes: FileManagerStyle.axesCondensed
                color: root.selected ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.8) : FileManagerStyle.colSubtext
            }

            // Type column (140px, hidden on compact widths)
            StyledText {
                visible: !root.compactWidth
                Layout.preferredWidth: 140
                elide: Text.ElideRight
                text: root.isDir ? Translation.tr("Folder") : Fmt.kindInfo(root.item?.kind).label
                font.pixelSize: Math.round(12 + root.sizeT * 1.5)
                color: root.selected ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.8) : FileManagerStyle.colSubtext
            }

            // Size column (90px, right-aligned)
            StyledText {
                Layout.preferredWidth: 90
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                text: root.isDir
                    ? `${root.childCount} ${root.childCount === 1 ? "item" : "items"}`
                    : Fmt.fmtSize(root.item?.size ?? 0)
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.variableAxes: FileManagerStyle.axesCondensed
                color: root.selected ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
            }
        }
    }
}

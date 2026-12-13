pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Virtualized GridView delegate matching Expressive File Manager's FileTile.tsx:Tile.
 *
 * Memory rules enforced:
 *  - Zero Canvas / MaterialShape per idle delegate (checkmark badge uses a Loader
 *    only when hovered || selected).
 *  - Quantized Image.sourceSize buckets passed into FileThumb.
 */
Item {
    id: root

    property var item: ({})
    property real tileSize: 146
    property bool selected: false
    property bool cut: false
    property bool dropOver: false
    property bool renaming: false
    property bool starred: false
    property string subText: ""
    property string customIcon: ""
    property string customHue: ""
    property string repoBranch: ""
    property bool fromPhone: false
    property var tags: []
    property int itemIndex: 0
    property Item dragSurface: null
    property bool dragEnabled: true

    signal clicked(var mouse)
    signal doubleClicked()
    signal contextMenuRequested(real globalX, real globalY)
    signal renameCommitted(string newName)
    signal renameCancelled()
    signal renameInputActivated(var input)
    signal dragPrepared(bool copyMode)
    signal dragStarted(bool copyMode)

    readonly property bool isDir: !!(root.item?.isDir || root.item?.kind === "folder")
    readonly property bool isHidden: !!(root.item?.hidden || String(root.item?.name ?? "").startsWith("."))
    readonly property bool compact: root.tileSize < 110
    readonly property int thumbBucket: Fmt.quantizedThumbSize(root.tileSize)
    readonly property bool onImage: !isDir && (String(root.item?.kind ?? "") === "image" || String(root.item?.kind ?? "") === "video")
    readonly property int childCount: Number(root.item?.childCount ?? 0)
    readonly property string extText: String(root.item?.ext ?? "")
    readonly property bool shellTranslucent: Appearance.shellTransparent

    property bool _entered: FileManagerStyle.reducedMotion
    property bool _animateEntry: false
    property bool _pooled: false

    GridView.onPooled: {
        riseTimer.stop();
        root._pooled = true;
    }
    GridView.onReused: {
        root._pooled = false;
        root._entered = true;
    }

    Component.onCompleted: {
        // Every tile that fits the view rises, not a fixed number of them: the
        // column count follows the window and tile size. Decided once, so a
        // resize cannot put the veil back.
        const view = root.GridView.view;
        const onScreen = view ? Math.floor(view.width / view.cellWidth) * Math.ceil(view.height / view.cellHeight) : 0;
        if (root._entered || root.itemIndex >= onScreen) {
            root._entered = true;
            return;
        }
        // Long grids share the same total stagger instead of dragging on.
        riseTimer.interval = Math.max(1, root.itemIndex * Math.min(18, 432 / onScreen));
        root._animateEntry = true;
        riseTimer.start();
    }

    Timer {
        id: riseTimer
        repeat: false
        onTriggered: root._entered = true
    }

    HoverHandler {
        id: tileHover
    }

    Item {
        id: bg
        anchors.fill: parent
        anchors.margins: 6
        transform: Translate {
            y: root._entered ? 0 : 16
            Behavior on y {
                enabled: root._animateEntry
                NumberAnimation {
                    duration: 420
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                }
            }
        }

        // Solid surface veil fades out over the whole tile during rise entrance so
        // multi-layer FolderArt never exhibits X-ray see-through (zero FBO cost).
        Rectangle {
            anchors.fill: parent
            radius: bg.tileRadius
            color: FileManagerStyle.colSurfaceLow
            opacity: root._entered ? 0.0 : 1.0
            visible: opacity > 0.01
            z: 60

            Behavior on opacity {
                enabled: root._animateEntry
                NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
            }
        }

        readonly property real tileRadius: Math.round(24 * Appearance.rounding.scale)

        // Separate hover & selection layers prevent RGB/alpha mid-frame flicker on click
        Rectangle {
            anchors.fill: parent
            radius: bg.tileRadius
            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
            opacity: (!root.selected && !root.dropOver && tileHover.hovered) ? 1.0 : 0.0
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: bg.tileRadius
            color: root.dropOver ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colSecondaryContainer
            opacity: (root.selected || root.dropOver) ? 1.0 : 0.0
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
        }

        MouseArea {
            id: tileMouse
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
                    if (root.dragEnabled)
                        root.dragPrepared((mouse.modifiers & Qt.ControlModifier) !== 0);
                }
            }
            onPositionChanged: mouse => {
                if (!(mouse.buttons & Qt.LeftButton) || dragging || !root.dragEnabled || root.renaming)
                    return;
                if (Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY) >= 8) {
                    dragging = true;
                    justDragged = true;
                    root.dragStarted((mouse.modifiers & Qt.ControlModifier) !== 0);
                    dragging = false;
                }
            }
            onReleased: mouse => {
                dragging = false;
            }
            onCanceled: {
                dragging = false;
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

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4

            // Square art / thumbnail box (single Loader: never mounts FolderArt and FileThumb together)
            Item {
                id: artBox
                Layout.fillWidth: true
                Layout.preferredHeight: width

                Loader {
                    id: artLoader
                    anchors.fill: parent
                    active: !root._pooled && !!root.item && String(root.item.path ?? "").length > 0
                    sourceComponent: root.isDir ? folderArtComp : fileThumbComp
                }

                Component {
                    id: folderArtComp
                    Item {
                        FolderArt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: FileManagerStyle.simpleIcons ? 0 : Math.round(parent.height * 0.04)
                            width: Math.round(parent.width * (FileManagerStyle.simpleIcons ? 0.90 : 0.88))
                            height: FileManagerStyle.simpleIcons ? width : Math.round(width / 1.25)
                            item: root.item
                            customIcon: root.customIcon
                            customHue: root.customHue
                            hovered: tileHover.hovered
                            dropOver: root.dropOver
                            dimmed: root.isHidden || root.cut
                        }
                    }
                }

                Component {
                    id: fileThumbComp
                    Item {
                        FileThumb {
                            anchors.fill: parent
                            anchors.margins: Math.round(parent.width * 0.05)
                            item: root.item
                            thumbBucket: root.thumbBucket
                            dimmed: root.isHidden || root.cut
                            radius: Math.round(root.tileSize * (root.selected ? 0.24 : 0.13) * Appearance.rounding.scale)

                            Behavior on radius {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }

                // Corner pill TL: file extension (solid when shell is solid, translucent when shell transparency is on)
                Rectangle {
                    visible: !root.isDir && !root.compact && root.extText.length > 0 && !root.selected
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.margins: 8
                    implicitHeight: 22
                    implicitWidth: extLbl.implicitWidth + 14
                    radius: 11
                    color: root.shellTranslucent
                        ? (root.onImage ? Qt.rgba(0, 0, 0, 0.50) : Qt.alpha(FileManagerStyle.colSurface, 0.72))
                        : FileManagerStyle.colSurfaceHighest

                    Text {
                        id: extLbl
                        anchors.centerIn: parent
                        renderType: Text.QtRendering
                        text: root.extText
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: (root.shellTranslucent && root.onImage) ? "#ffffff" : FileManagerStyle.colOnSurface
                    }
                }

                // Corner pill BR: file size
                Rectangle {
                    visible: !root.isDir && !root.compact
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 8
                    implicitHeight: 22
                    implicitWidth: szLbl.implicitWidth + 14
                    radius: 11
                    color: root.shellTranslucent
                        ? (root.onImage ? Qt.rgba(0, 0, 0, 0.50) : Qt.alpha(FileManagerStyle.colSurface, 0.72))
                        : FileManagerStyle.colSurfaceHighest

                    Text {
                        id: szLbl
                        anchors.centerIn: parent
                        renderType: Text.QtRendering
                        text: Fmt.fmtSize(root.item?.size ?? 0, 0)
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: (root.shellTranslucent && root.onImage) ? "#ffffff" : FileManagerStyle.colOnSurface
                    }
                }

                // Folder child count pill
                Rectangle {
                    visible: root.isDir && !root.compact && root.childCount > 0
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: Math.round(parent.width * 0.10)
                    anchors.bottomMargin: Math.round(parent.height * 0.16)
                    implicitHeight: 22
                    implicitWidth: Math.max(22, cntLbl.implicitWidth + 12)
                    radius: 11
                    color: FileManagerStyle.colSurface

                    Text {
                        id: cntLbl
                        anchors.centerIn: parent
                        renderType: Text.QtRendering
                        text: String(root.childCount)
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                }

                // Starred badge
                Rectangle {
                    visible: root.starred
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.rightMargin: root.isDir ? Math.round(parent.width * 0.08) : 8
                    anchors.topMargin: root.isDir ? Math.round(parent.height * 0.16) : 8
                    width: 24
                    height: 24
                    radius: 12
                    color: FileManagerStyle.colAmberContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "star"
                        iconSize: 15
                        fill: 1
                        color: FileManagerStyle.colAmber
                    }
                }

                // Git repository branch pill badge on folder tiles (FileTile.tsx:274-279)
                Rectangle {
                    visible: root.isDir && root.repoBranch.length > 0 && !root.compact
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Math.round(parent.width * 0.10)
                    anchors.bottomMargin: Math.round(parent.height * 0.16)
                    implicitHeight: 22
                    implicitWidth: Math.min(parent.width * 0.62, gitRow.implicitWidth + 10)
                    radius: 11
                    color: FileManagerStyle.colSecondaryContainer

                    Row {
                        id: gitRow
                        anchors.centerIn: parent
                        spacing: 2

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "commit"
                            iconSize: 14
                            fill: 1
                            color: FileManagerStyle.colOnSecondaryContainer
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            renderType: Text.QtRendering
                            text: root.repoBranch
                            elide: Text.ElideRight
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }
                }

                // Smartphone origin badge (FileTile.tsx:280-284)
                Rectangle {
                    visible: root.fromPhone && !root.compact && !(root.isDir && root.repoBranch.length > 0)
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: root.isDir ? Math.round(parent.width * 0.10) : 8
                    anchors.bottomMargin: root.isDir ? Math.round(parent.height * 0.16) : 8
                    width: 24
                    height: 24
                    radius: 12
                    color: FileManagerStyle.colTertiary

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "smartphone"
                        iconSize: 14
                        fill: 1
                        color: FileManagerStyle.colOnTertiary
                    }
                }

                // Up to 3 colored tag dots with contrast halo on tagged file tiles (FileTile.tsx:285-291)
                Row {
                    visible: !root.isDir && !root.compact && Array.isArray(root.tags) && root.tags.length > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 10
                    anchors.rightMargin: root.starred ? 38 : 10
                    spacing: 3

                    Repeater {
                        model: (!root.isDir && Array.isArray(root.tags)) ? root.tags.slice(0, 3) : []
                        delegate: Rectangle {
                            required property var modelData
                            width: 10
                            height: 10
                            radius: 5
                            color: Qt.rgba(0, 0, 0, 0.32)

                            Rectangle {
                                anchors.centerIn: parent
                                width: 7
                                height: 7
                                radius: 3.5
                                color: FileManagerStyle.tagColor(String(modelData))
                            }
                        }
                    }
                }

                // Selection checkmark badge (smooth fade + scale in/out, lazy-loaded -> 0 idle Canvas cost)
                Item {
                    id: checkHost
                    readonly property bool shown: root.selected || tileHover.hovered
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: root.isDir ? Math.round(parent.width * 0.06) : 4
                    anchors.topMargin: root.isDir ? Math.round(parent.height * 0.12) : 4
                    width: 28
                    height: 28
                    z: 5
                    opacity: shown ? 1.0 : 0.0
                    scale: shown ? 1.0 : 0.72
                    transformOrigin: Item.Center

                    Behavior on opacity {
                        enabled: !FileManagerStyle.reducedMotion
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        enabled: !FileManagerStyle.reducedMotion
                        NumberAnimation {
                            duration: 280
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                        }
                    }

                    Loader {
                        anchors.fill: parent
                        active: checkHost.shown || checkHost.opacity > 0.01

                        sourceComponent: MaterialShapeWrappedMaterialSymbol {
                            shape: root.selected ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                            text: "check"
                            iconSize: 16
                            padding: 6
                            color: root.selected ? FileManagerStyle.colPrimary : Qt.rgba(0, 0, 0, 0.42)
                            colSymbol: root.selected ? FileManagerStyle.colOnPrimary : Qt.rgba(1, 1, 1, 0.85)
                        }
                    }
                }
            }

            // Filename or inline RenameInput. Focus is deferred until the freshly
            // created delegate is laid out, so typing works immediately after
            // "New file"/"New folder" without an extra click.
            Loader {
                id: renameLoader
                Layout.fillWidth: true
                active: root.renaming
                visible: active
                sourceComponent: Rectangle {
                    id: renameBox
                    width: renameLoader.width
                    implicitHeight: 28
                    radius: 10
                    color: FileManagerStyle.colSurface

                    property bool focusedOnce: false

                    function focusAndSelect(): void {
                        renameEdit.forceActiveFocus();
                        if (!renameEdit.activeFocus)
                            return;
                        focusedOnce = true;
                        const dot = renameEdit.text.lastIndexOf(".");
                        if (!root.isDir && dot > 0)
                            renameEdit.select(0, dot);
                        else
                            renameEdit.selectAll();
                    }

                    // One retry covers delegates created in the same frame as a reload.
                    Timer {
                        id: focusRetry
                        interval: 40
                        repeat: false
                        onTriggered: renameBox.focusAndSelect()
                    }

                    TextInput {
                        id: renameEdit
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignHCenter
                        text: String(root.item?.name ?? "")
                        color: FileManagerStyle.colOnSurface
                        selectionColor: FileManagerStyle.colPrimaryContainer
                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        clip: true

                        Component.onCompleted: Qt.callLater(function() {
                            root.renameInputActivated(renameEdit);
                            renameBox.focusAndSelect();
                            if (!renameBox.focusedOnce)
                                focusRetry.restart();
                        })
                        onAccepted: root.renameCommitted(text)
                        Keys.onEscapePressed: root.renameCancelled()
                        onActiveFocusChanged: {
                            if (activeFocus)
                                focusRetry.stop();
                            else if (renameBox.focusedOnce && root.renaming)
                                root.renameCommitted(text);
                        }
                    }
                }
            }

            Connections {
                target: root
                function onRenamingChanged() {
                    if (root.renaming)
                        Qt.callLater(function() {
                            if (renameLoader.item)
                                renameLoader.item.focusAndSelect();
                        });
                }
            }

            Text {
                visible: !root.renaming
                Layout.fillWidth: true
                renderType: Text.QtRendering
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                maximumLineCount: 2
                wrapMode: Text.WrapAnywhere
                elide: Text.ElideRight
                text: String(root.item?.name ?? "")
                font.family: FileManagerStyle.fontMain
                font.pixelSize: root.compact ? 12 : 13
                font.weight: root.selected ? Font.Bold : Font.Medium
                color: root.selected
                    ? FileManagerStyle.colOnSecondaryContainer
                    : (root.isHidden ? FileManagerStyle.colSubtext : FileManagerStyle.colOnSurface)
            }

            Text {
                visible: !root.compact && !root.renaming
                Layout.fillWidth: true
                renderType: Text.QtRendering
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.subText.length > 0
                    ? root.subText
                    : (root.isDir
                        ? (root.childCount >= 0 ? `${root.childCount} ${root.childCount === 1 ? "item" : "items"}` : Translation.tr("Folder"))
                        : Fmt.fmtAgo(root.item?.mtime ?? 0))
                font.family: FileManagerStyle.fontMain
                font.pixelSize: 11
                color: root.selected
                    ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.78)
                    : FileManagerStyle.colSubtext
            }
        }
    }
}

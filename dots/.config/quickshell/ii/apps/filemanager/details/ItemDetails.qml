pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Single-item contextual details view matching Details.tsx:ItemDetails,
 * plus the Custom Folder Icon & Hue Picker and lazy QtMultimedia video playback.
 */
ColumnLayout {
    id: root

    required property var store
    required property var item
    property bool wide: false
    property bool inTrash: false

    signal toggleWide()
    signal trashMutated()

    readonly property bool isDir: !!(root.item?.isDir || root.item?.kind === "folder")
    readonly property string itemPath: String(root.item?.path ?? "")
    readonly property string itemKind: String(root.item?.kind ?? (isDir ? "folder" : "text"))
    readonly property bool isImage: !isDir && itemKind === "image"
    readonly property bool isVideo: !isDir && itemKind === "video"
    readonly property var customApp: root.isDir ? (root.store?.folderIcons?.[root.itemPath] ?? null) : null
    readonly property string effectiveHue: root.customApp?.hue || Fmt.hueForItem(root.item)
    readonly property string effectiveIcon: root.customApp?.icon || Fmt.iconForItem(root.item)
    readonly property var hueObj: FileManagerStyle.hueTokens(root.effectiveHue)
    readonly property bool isStarred: root.store ? root.store.isStarred(root.itemPath) : false
    readonly property var itemTags: {
        void root.store?.fileTags;
        return root.store ? root.store.tagsFor(root.itemPath) : [];
    }

    property var asyncMeta: ({})
    property var folderChildren: []
    property bool folderListLoaded: false
    property real folderSubdirBytes: -1
    readonly property real folderDirectFileBytes: {
        let sum = 0;
        const list = root.folderChildren ?? [];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (it && !(it.isDir || it.kind === "folder"))
                sum += Number(it.size ?? 0);
        }
        return sum;
    }
    readonly property real folderTotalBytes: (root.folderListLoaded || root.folderSubdirBytes >= 0)
        ? (root.folderDirectFileBytes + Math.max(0, root.folderSubdirBytes))
        : -1
    property bool videoPlaying: false
    property bool showIconPicker: false
    property bool showTagPicker: false
    property int _metaToken: 0

    readonly property real displaySize: root.isDir
        ? (root.folderTotalBytes >= 0 ? root.folderTotalBytes : Number(root.item?.size ?? 0))
        : Number(root.item?.size ?? 0)

    readonly property var presetTags: ["Work", "Important", "Personal", "Archive", "Review", "Media"]
    readonly property var hueChoices: ["primary", "secondary", "tertiary", "blue", "amber", "rose", "violet"]

    function loadDetailsData(): void {
        const p = root.itemPath;
        root.asyncMeta = ({});
        root.folderChildren = [];
        root.folderListLoaded = false;
        root.folderSubdirBytes = -1;
        root.videoPlaying = false;
        if (!p)
            return;
        const tok = ++root._metaToken;
        FileManagerService.loadMeta(p, res => {
            if (tok !== root._metaToken)
                return;
            if (res && res.ok)
                root.asyncMeta = res;
        });
        if (root.isDir && !root.inTrash) {
            FileManagerService.listDir(p, root.store?.showHidden ?? false, res => {
                if (tok !== root._metaToken)
                    return;
                if (res && res.ok && Array.isArray(res.items))
                    root.folderChildren = res.items;
                root.folderListLoaded = true;
            });
            FileManagerService.loadDu(p, 500, res => {
                if (tok !== root._metaToken)
                    return;
                if (res && res.ok && Array.isArray(res.items)) {
                    let sum = 0;
                    for (let i = 0; i < res.items.length; i++)
                        sum += Number(res.items[i]?.size ?? 0);
                    root.folderSubdirBytes = sum;
                } else {
                    root.folderSubdirBytes = 0;
                }
            });
        }
    }

    onItemPathChanged: root.loadDetailsData()
    Component.onCompleted: root.loadDetailsData()

    function metaIconFor(k: string): string {
        const map = {
            Dimensions: "aspect_ratio",
            Camera: "photo_camera",
            Duration: "timer",
            Resolution: "hd",
            Pages: "auto_stories",
            Artist: "artist",
            ISO: "iso",
            Aperture: "camera",
            Permissions: "lock",
            Owner: "person"
        };
        return map[k] || "info";
    }

    readonly property var driveRoot: {
        const list = FileManagerService.roots ?? [];
        const m = FileManagerService.rootMountOf(root.itemPath);
        for (let i = 0; i < list.length; i++) {
            if (list[i].mount === m)
                return list[i];
        }
        return null;
    }

    readonly property var infoRowsModel: {
        const rows = [];
        const sz = root.isDir
            ? `${root.folderTotalBytes >= 0 ? Fmt.fmtSize(root.folderTotalBytes) : "…"} · ${Number(root.item?.childCount ?? root.folderChildren.length)} ${Translation.tr("items")}`
            : Fmt.fmtSize(root.item?.size ?? 0);
        rows.push({ icon: "straighten", label: Translation.tr("Size"), value: sz });
        rows.push({
            icon: "edit_calendar",
            label: Translation.tr("Modified"),
            value: `${Fmt.fmtDate(root.item?.mtime ?? 0)} · ${Fmt.fmtAgo(root.item?.mtime ?? 0)}`
        });
        const sl = root.itemPath.lastIndexOf("/");
        const par = sl <= 0 ? "/" : root.itemPath.slice(0, sl);
        rows.push({ icon: "location_on", label: Translation.tr("Location"), value: par, condensed: true });
        rows.push({
            icon: root.driveRoot?.icon ?? "hard_drive_2",
            label: Translation.tr("Drive"),
            value: root.inTrash
                ? Translation.tr("Trash")
                : (root.driveRoot ? `${root.driveRoot.label} · ${root.driveRoot.fs}` : "/")
        });
        const meta = root.asyncMeta?.meta ?? {};
        for (const k in meta) {
            if (meta[k])
                rows.push({ icon: root.metaIconFor(k), label: k, value: String(meta[k]) });
        }
        if (root.asyncMeta?.owner)
            rows.push({ icon: "person", label: Translation.tr("Owner"), value: String(root.asyncMeta.owner) });
        if (root.asyncMeta?.mode)
            rows.push({ icon: "lock", label: Translation.tr("Permissions"), value: String(root.asyncMeta.mode), condensed: true });
        return rows;
    }

    Layout.fillWidth: true
    spacing: 0

    // ── Preview Hero ────────────────────────────────────────────────────
    // 1. Folder preview
    Rectangle {
        visible: root.isDir
        Layout.fillWidth: true
        implicitHeight: 204
        radius: 28
        color: Qt.tint(FileManagerStyle.colSurfaceHigh, Qt.alpha(root.hueObj.container, 0.45))

        FolderArt {
            anchors.centerIn: parent
            width: 170
            height: 136
            item: root.item
            customIcon: root.customApp?.icon ?? ""
            customHue: root.customApp?.hue ?? ""
        }
    }

    // 2. Image / Video preview
    ClippingRectangle {
        id: mediaPreview
        visible: root.isImage || root.isVideo
        Layout.fillWidth: true
        implicitHeight: root.wide ? 380 : 230
        radius: 28
        color: FileManagerStyle.colSurfaceHighest

        Behavior on implicitHeight {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
        }

        readonly property string thumbSrc: {
            void FileManagerService.thumbRev;
            const t = FileManagerService.thumbFor(root.itemPath);
            if (t.length > 0) return "file://" + t;
            return root.isImage ? ("file://" + root.itemPath) : "";
        }

        // Gallery-style dual-layer preview: fixed-size base image stays visible with
        // zero re-decode flicker while the 960px hi-res overlay fades in on Enlarge.
        Image {
            id: basePreviewImg
            anchors.fill: parent
            visible: !root.videoPlaying
            source: root.isImage ? ("file://" + root.itemPath) : mediaPreview.thumbSrc
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            autoTransform: true
            smooth: true
            mipmap: true
            sourceSize: Qt.size(512, 512)
        }

        Image {
            id: hiResPreviewImg
            anchors.fill: parent
            visible: root.isImage && !root.videoPlaying && (root.wide || opacity > 0.01)
            source: (root.isImage && root.wide && !root.videoPlaying) ? ("file://" + root.itemPath) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            autoTransform: true
            smooth: true
            sourceSize: Qt.size(960, 960)
            opacity: (root.wide && status === Image.Ready) ? 1.0 : 0.0

            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
        }

        // Lazy QtMultimedia video player (0 RAM until Play is clicked!)
        Loader {
            anchors.fill: parent
            active: root.isVideo && root.videoPlaying
            source: Qt.resolvedUrl("./LazyVideoPreview.qml")
            onLoaded: {
                if (item) {
                    item.sourceUrl = "file://" + root.itemPath;
                    item.playing = Qt.binding(() => root.videoPlaying);
                }
            }
        }

        // Click to zoom image
        MouseArea {
            anchors.fill: parent
            enabled: root.isImage
            cursorShape: root.isImage ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.toggleWide()
        }

        // Video play/pause morphing Cookie9Sided <-> Square button
        RippleButton {
            visible: root.isVideo
            anchors.centerIn: parent
            implicitWidth: 72
            implicitHeight: 72
            buttonRadius: 36
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: "transparent"
            onClicked: root.videoPlaying = !root.videoPlaying

            contentItem: MaterialShapeWrappedMaterialSymbol {
                anchors.centerIn: parent
                shape: root.videoPlaying ? MaterialShape.Shape.Square : MaterialShape.Shape.Cookie9Sided
                text: root.videoPlaying ? "pause" : "play_arrow"
                iconSize: 34
                padding: 19
                color: FileManagerStyle.colPrimary
                colSymbol: FileManagerStyle.colOnPrimary
            }
        }

        // Image zoom badge
        Rectangle {
            visible: root.isImage
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            implicitHeight: 28
            implicitWidth: zoomRow.implicitWidth + 18
            radius: 14
            color: Qt.rgba(0, 0, 0, 0.54)

            Row {
                id: zoomRow
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wide ? "zoom_out" : "zoom_in"
                    iconSize: 15
                    color: "#ffffff"
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wide ? Translation.tr("Shrink") : Translation.tr("Enlarge")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: "#ffffff"
                }
            }
        }
    }

    // 3. Other file kinds (Thumb hero)
    Item {
        visible: !root.isDir && !root.isImage && !root.isVideo
        Layout.fillWidth: true
        implicitHeight: 210

        FileThumb {
            anchors.fill: parent
            item: root.item
            thumbBucket: 320
            radius: 28
        }
    }

    // ── Title + Type Pill + Size ────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 16
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            text: String(root.item?.name ?? "")
            font.family: FileManagerStyle.fontTitle
            font.pixelSize: 23
            font.variableAxes: FileManagerStyle.axesDisplay
            color: FileManagerStyle.colOnSurface
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitHeight: 28
                implicitWidth: typePillRow.implicitWidth + 20
                radius: 14
                color: root.hueObj.container

                Row {
                    id: typePillRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.effectiveIcon
                        iconSize: 15
                        fill: 1
                        color: root.hueObj.onContainer
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isDir ? Translation.tr("Folder") : Translation.tr(Fmt.kindInfo(root.itemKind).label)
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: root.hueObj.onContainer
                    }
                }
            }

            StyledText {
                text: (root.isDir && root.folderTotalBytes < 0) ? "…" : Fmt.fmtSize(root.displaySize)
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.variableAxes: FileManagerStyle.axesCondensed
                color: FileManagerStyle.colSubtext
            }

            Item { Layout.fillWidth: true }

            // Customize folder icon toggle button (folders only)
            RippleButton {
                visible: root.isDir && !root.inTrash
                implicitHeight: 28
                implicitWidth: custRow.implicitWidth + 18
                buttonRadius: 14
                padding: 0
                toggled: root.showIconPicker
                colBackground: FileManagerStyle.colSurfaceHighest
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                colBackgroundToggled: FileManagerStyle.colPrimaryContainer
                onClicked: root.showIconPicker = !root.showIconPicker

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        id: custRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "palette"
                            iconSize: 14
                            color: root.showIconPicker ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Icon")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: root.showIconPicker ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }
            }
        }
    }

    // ── Custom Folder Icon & Hue Picker (persisted in filemanager.json) ─
    Rectangle {
        visible: root.isDir && root.showIconPicker && !root.inTrash
        Layout.fillWidth: true
        Layout.topMargin: 12
        implicitHeight: pickerCol.implicitHeight + 24
        radius: 22
        color: FileManagerStyle.colSurfaceHighest

        ColumnLayout {
            id: pickerCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Folder appearance")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnSurface
                }
                RippleButton {
                    visible: root.customApp !== null
                    implicitHeight: 24
                    implicitWidth: rstLbl.implicitWidth + 14
                    buttonRadius: 12
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: root.store.resetFolderAppearance(root.itemPath)

                    contentItem: Item {
                        anchors.fill: parent
                        StyledText {
                            id: rstLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Reset")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colPrimary
                        }
                    }
                }
            }

            // 7 harmonized hue swatches
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.hueChoices
                    delegate: RippleButton {
                        id: hueSw
                        required property string modelData
                        readonly property var hTok: FileManagerStyle.hueTokens(modelData)
                        readonly property bool active: root.effectiveHue === modelData
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        padding: 0
                        colBackground: hTok.accent
                        colBackgroundHover: hTok.accent
                        onClicked: root.store.setFolderAppearance(root.itemPath, root.effectiveIcon, modelData)

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            visible: hueSw.active
                            text: "check"
                            iconSize: 16
                            color: hueSw.hTok.onContainer
                        }
                    }
                }
            }

            // 28 prototype folder icon presets
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                    model: Fmt.FOLDER_ICON_PRESETS
                    delegate: RippleButton {
                        id: icBtn
                        required property var modelData
                        readonly property bool active: root.effectiveIcon === modelData.icon
                        Layout.fillWidth: true
                        implicitHeight: 34
                        buttonRadius: active ? 10 : 17
                        padding: 0
                        toggled: active
                        colBackground: Qt.alpha(FileManagerStyle.colOnSurface, 0.05)
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.12)
                        colBackgroundToggled: root.hueObj.container
                        onClicked: root.store.setFolderAppearance(root.itemPath, modelData.icon, root.customApp ? root.effectiveHue : modelData.hue)

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: icBtn.modelData.icon
                            iconSize: 18
                            fill: 1
                            color: icBtn.active ? root.hueObj.onContainer : FileManagerStyle.colOnSurfaceVariant
                        }

                        StyledToolTip { text: icBtn.modelData.label }
                    }
                }
            }
        }
    }

    // ── 4-Button Quick Actions Grid ─────────────────────────────────────
    GridLayout {
        Layout.fillWidth: true
        Layout.topMargin: 16
        columns: 4
        columnSpacing: 6

        Repeater {
            model: root.inTrash
                ? [
                    { icon: "restore_from_trash", label: Translation.tr("Restore"), accent: false, run: () => {
                        if (!root.item?.trashName) return;
                        FileManagerService.restoreTrash([root.item.trashName], res => {
                            if (res && res.ok) {
                                root.store.setSel([], "");
                                FileManagerService.directoryMutated("trash");
                                root.trashMutated();
                                root.store.showToast(Translation.tr("Restored"), "restore_from_trash", "", null);
                            }
                        });
                    }},
                    { icon: "content_copy", label: Translation.tr("Copy"), accent: false, run: () => root.store.setClip([root.itemPath], "copy") },
                    { icon: "info", label: Translation.tr("Origin"), accent: false, run: () => root.store.showToast(String(root.item?.origDir ?? "—"), "info", "", null) },
                    { icon: "delete_forever", label: Translation.tr("Delete"), accent: false, run: () => {
                        if (!root.item?.trashName) return;
                        FileManagerService.deleteTrash([root.item.trashName], res => {
                            if (res && res.ok) {
                                root.store.setSel([], "");
                                FileManagerService.directoryMutated("trash");
                                root.trashMutated();
                                root.store.showToast(Translation.tr("Permanently deleted"), "delete_forever", "", null);
                            }
                        });
                    }}
                ]
                : [
                    { icon: root.isDir ? "folder_open" : "open_in_new", label: Translation.tr("Open"), accent: false, run: () => {
                        if (root.isDir) root.store.navigate(root.itemPath);
                        else FileManagerService.openWithDefault(root.itemPath);
                    }},
                    { icon: "content_copy", label: Translation.tr("Copy"), accent: false, run: () => root.store.setClip([root.itemPath], "copy") },
                    { icon: "star", label: root.isStarred ? Translation.tr("Starred") : Translation.tr("Star"), accent: root.isStarred, run: () => root.store.toggleStar([root.itemPath]) },
                    { icon: "delete", label: Translation.tr("Trash"), accent: false, run: () => {
                        FileManagerService.trashItems([root.itemPath], res => {
                            if (res && res.ok) {
                                root.store.recordTrash([root.itemPath]);
                                root.store.setSel([], "");
                                const sl = root.itemPath.lastIndexOf("/");
                                FileManagerService.directoryMutated(sl <= 0 ? "/" : root.itemPath.slice(0, sl));
                                FileManagerService.directoryMutated("trash");
                                root.trashMutated();
                                root.store.showToast(Translation.tr("Moved to trash"), "delete", Translation.tr("Undo"), () => root.store.undo());
                            }
                        });
                    }}
                ]

            delegate: RippleButton {
                id: qaBtn
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 62
                buttonRadius: 18
                padding: 0
                colBackground: modelData.accent ? FileManagerStyle.colAmberContainer : FileManagerStyle.colSurfaceHighest
                colBackgroundHover: modelData.accent ? FileManagerStyle.colAmberContainer : FileManagerStyle.colLayer2Hover
                scale: qaBtn.down ? 0.95 : (qaBtn.hovered ? 1.03 : 1.0)
                onClicked: modelData.run()

                Behavior on scale {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                }

                contentItem: Item {
                    anchors.fill: parent
                    Column {
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: qaBtn.modelData.icon
                            iconSize: 22
                            fill: 1
                            color: qaBtn.modelData.accent ? FileManagerStyle.colOnAmberContainer : FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: qaBtn.modelData.label
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: qaBtn.modelData.accent ? FileManagerStyle.colOnAmberContainer : FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }
    }

    // ── Information Rows ────────────────────────────────────────────────
    DetailsSectionTitle { title: Translation.tr("Information") }
    DetailsInfoRows { rows: root.infoRowsModel }

    // ── Folder Composition ──────────────────────────────────────────────
    DetailsSectionTitle {
        visible: root.isDir && root.folderChildren.length > 0
        title: Translation.tr("Composition")
    }
    DetailsComposition {
        visible: root.isDir && root.folderChildren.length > 0
        items: root.folderChildren
    }

    // ── Interactive Tags ────────────────────────────────────────────────
    DetailsSectionTitle {
        title: Translation.tr("Tags")
        trailing: String(root.itemTags.length)
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: root.itemTags
            delegate: M3EChip {
                required property string modelData
                label: modelData
                symbol: "close"
                selected: true
                onClicked: root.store.removeTag(root.itemPath, modelData)
            }
        }

        M3EChip {
            label: Translation.tr("Add")
            symbol: "add"
            selected: root.showTagPicker
            onClicked: root.showTagPicker = !root.showTagPicker
        }
    }

    // Inline tag picker
    Flow {
        visible: root.showTagPicker
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 6

        Repeater {
            model: root.presetTags
            delegate: M3EChip {
                required property string modelData
                label: modelData
                symbol: "sell"
                selected: root.itemTags.indexOf(modelData) >= 0
                onClicked: {
                    if (root.itemTags.indexOf(modelData) >= 0)
                        root.store.removeTag(root.itemPath, modelData);
                    else
                        root.store.addTag(root.itemPath, modelData);
                }
            }
        }
    }
}

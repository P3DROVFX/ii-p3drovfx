pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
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
    property bool checksumLoading: false
    property string sha256Hash: ""
    property string md5Hash: ""
    property string verifyInput: ""
    readonly property bool isIsoFile: !root.isDir && root.itemPath.toLowerCase().endsWith(".iso")
    readonly property bool isArchiveFile: !root.isDir && root.itemKind === "archive"
    readonly property int currentModeBits: Number(root.asyncMeta?.modeBits ?? -1)
    readonly property bool canChmod: root.asyncMeta?.canChmod === true && !root.inTrash
    readonly property bool isSymlink: root.asyncMeta?.isSymlink === true
    readonly property bool hashMatches: {
        const v = String(root.verifyInput ?? "").trim().toLowerCase();
        if (!v) return false;
        return (root.sha256Hash && v === root.sha256Hash.toLowerCase())
            || (root.md5Hash && v === root.md5Hash.toLowerCase());
    }

    function applyChmodBits(nextBits: int): void {
        if (!root.canChmod || nextBits < 0)
            return;
        const oct = nextBits.toString(8).padStart(4, "0");
        FileManagerService.chmodPath(root.itemPath, oct, res => {
            if (res && res.ok) {
                const merged = Object.assign({}, root.asyncMeta, {
                    mode: res.mode,
                    modeStr: res.modeStr,
                    modeBits: res.modeBits,
                    isExecutable: res.isExecutable
                });
                root.asyncMeta = merged;
                root.store.showToast(`${Translation.tr("Permissions updated")}: ${res.modeStr} (${res.mode})`, "lock_open", "", null);
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to change permissions")), "error", "", null);
            }
        });
    }

    function computeHashes(): void {
        if (root.isDir || !root.itemPath || root.checksumLoading)
            return;
        root.checksumLoading = true;
        const tok = root._metaToken;
        FileManagerService.computeChecksum(root.itemPath, res => {
            if (tok !== root._metaToken)
                return;
            root.checksumLoading = false;
            if (res && res.ok) {
                root.sha256Hash = String(res.sha256 ?? "");
                root.md5Hash = String(res.md5 ?? "");
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Checksum failed")), "error", "", null);
            }
        });
    }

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
        root.checksumLoading = false;
        root.sha256Hash = "";
        root.md5Hash = "";
        root.verifyInput = "";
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
            const isUsbMtp = p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("/gvfs/gphoto2:") >= 0 || p.indexOf("/gvfs/afc:") >= 0;
            if (isUsbMtp) {
                root.folderListLoaded = true;
                root.folderSubdirBytes = 0;
            } else {
                FileManagerService.peekDir(p, root.store?.showHidden ?? false, res => {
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
            ? `${root.folderTotalBytes >= 0 ? Fmt.fmtSize(root.folderTotalBytes) : "…"} · ${Number(root.item?.childCount ?? -1) >= 0 ? Number(root.item.childCount) : root.folderChildren.length} ${Translation.tr("items")}`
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
            cache: false
            autoTransform: true
            smooth: true
            mipmap: false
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
            big: true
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

    // ── Symlink Inspector (Phase 15) ────────────────────────────────────
    DetailsSectionTitle {
        visible: root.isSymlink
        title: Translation.tr("Symbolic link")
    }
    Rectangle {
        visible: root.isSymlink
        Layout.fillWidth: true
        implicitHeight: symCol.implicitHeight + 24
        radius: 18
        color: root.asyncMeta?.symlinkBroken ? FileManagerStyle.colErrorContainer : FileManagerStyle.colSurfaceHighest

        ColumnLayout {
            id: symCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: String(root.asyncMeta?.symlinkTarget ?? "—")
                wrapMode: Text.WrapAnywhere
                font.pixelSize: 12
                font.family: Appearance.font.family.monospace
                color: root.asyncMeta?.symlinkBroken ? FileManagerStyle.colOnErrorContainer : FileManagerStyle.colOnSurface
            }

            RippleButton {
                visible: !root.asyncMeta?.symlinkBroken && String(root.asyncMeta?.symlinkResolved ?? "").length > 0
                implicitHeight: 32
                buttonRadius: 16
                colBackground: FileManagerStyle.colSecondaryContainer
                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                onClicked: {
                    const target = String(root.asyncMeta?.symlinkResolved ?? "");
                    if (target)
                        root.store.revealItem(target, true);
                }
                contentItem: Row {
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "my_location"; iconSize: 16; color: FileManagerStyle.colOnSecondaryContainer }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Reveal target"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                }
            }
        }
    }

    // ── Permissions & Executable Toggle (Phase 15) ──────────────────────
    DetailsSectionTitle {
        visible: !root.inTrash && root.currentModeBits >= 0
        title: Translation.tr("Permissions")
        trailing: String(root.asyncMeta?.modeStr ?? "") + (root.asyncMeta?.mode ? (" · " + root.asyncMeta.mode) : "")
    }
    Rectangle {
        visible: !root.inTrash && root.currentModeBits >= 0
        Layout.fillWidth: true
        implicitHeight: permCol.implicitHeight + 24
        radius: 18
        color: FileManagerStyle.colSurfaceHighest

        ColumnLayout {
            id: permCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    text: `${String(root.asyncMeta?.owner ?? "—")}:${String(root.asyncMeta?.group ?? "—")}`
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnSurfaceVariant
                }
                M3EChip {
                    label: "R"
                    selected: (root.currentModeBits & 0o400) !== 0
                    enabled: root.canChmod
                    onClicked: root.applyChmodBits(root.currentModeBits ^ 0o400)
                }
                M3EChip {
                    label: "W"
                    selected: (root.currentModeBits & 0o200) !== 0
                    enabled: root.canChmod
                    onClicked: root.applyChmodBits(root.currentModeBits ^ 0o200)
                }
                M3EChip {
                    label: "X"
                    selected: (root.currentModeBits & 0o100) !== 0
                    enabled: root.canChmod
                    onClicked: root.applyChmodBits(root.currentModeBits ^ 0o100)
                }
            }

            RowLayout {
                visible: !root.isDir
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Allow executing file as program")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: FileManagerStyle.colOnSurface
                }
                StyledSwitch {
                    checked: root.asyncMeta?.isExecutable === true
                    enabled: root.canChmod
                    onToggled: {
                        const next = checked ? (root.currentModeBits | 0o111) : (root.currentModeBits & ~0o111);
                        root.applyChmodBits(next);
                    }
                }
            }
        }
    }

    // ── ISO Mount Quick Action (Phase 15) ───────────────────────────────
    RowLayout {
        visible: root.isIsoFile
        Layout.fillWidth: true
        Layout.topMargin: 12
        spacing: 8

        RippleButton {
            visible: root.isIsoFile
            Layout.fillWidth: true
            implicitHeight: 40
            buttonRadius: 20
            colBackground: FileManagerStyle.colPrimaryContainer
            colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
            onClicked: {
                FileManagerService.mountIso(root.itemPath, res => {
                    if (res && res.ok) {
                        root.store.showToast(res.mount ? `${Translation.tr("Mounted")} → ${res.mount}` : Translation.tr("ISO attached"), "album", "", null);
                        if (res.mount)
                            root.store.navigate(res.mount);
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount ISO")), "error", "", null);
                    }
                });
            }
            contentItem: Row {
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "album"; iconSize: 18; color: FileManagerStyle.colOnPrimaryContainer }
                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Mount ISO image"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimaryContainer }
            }
        }
    }

    // ── Checksums & Integrity Verification (Phase 15) ───────────────────
    DetailsSectionTitle {
        visible: !root.isDir && !root.inTrash
        title: Translation.tr("Checksums")
    }
    Rectangle {
        visible: !root.isDir && !root.inTrash
        Layout.fillWidth: true
        implicitHeight: hashCol.implicitHeight + 24
        radius: 18
        color: FileManagerStyle.colSurfaceHighest

        ColumnLayout {
            id: hashCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            RippleButton {
                visible: !root.sha256Hash && !root.md5Hash
                Layout.fillWidth: true
                implicitHeight: 36
                buttonRadius: 18
                enabled: !root.checksumLoading
                colBackground: FileManagerStyle.colSecondaryContainer
                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                onClicked: root.computeHashes()
                contentItem: Row {
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.checksumLoading ? "hourglass_top" : "verified_user"; iconSize: 17; color: FileManagerStyle.colOnSecondaryContainer }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.checksumLoading ? Translation.tr("Computing…") : Translation.tr("Compute SHA-256 & MD5")
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSecondaryContainer
                    }
                }
            }

            ColumnLayout {
                visible: root.sha256Hash.length > 0 || root.md5Hash.length > 0
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { label: "SHA-256", val: root.sha256Hash },
                        { label: "MD5", val: root.md5Hash }
                    ]
                    delegate: RowLayout {
                        id: hRow
                        required property var modelData
                        visible: modelData.val.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText { text: hRow.modelData.label; font.pixelSize: 10; font.weight: Font.Bold; color: FileManagerStyle.colSubtext }
                            StyledText {
                                Layout.fillWidth: true
                                text: hRow.modelData.val
                                elide: Text.ElideMiddle
                                font.pixelSize: 11
                                font.family: Appearance.font.family.monospace
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        RippleButton {
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            padding: 0
                            colBackground: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.14)
                            onClicked: {
                                Quickshell.execDetached(["wl-copy", hRow.modelData.val]);
                                root.store.showToast(`${hRow.modelData.label} ${Translation.tr("copied")}`, "content_copy", "", null);
                            }
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "content_copy"; iconSize: 14; color: FileManagerStyle.colOnSurfaceVariant }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: 12
                    color: FileManagerStyle.colLayer2

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        TextInput {
                            Layout.fillWidth: true
                            text: root.verifyInput
                            onTextEdited: root.verifyInput = text
                            font.pixelSize: 11
                            font.family: Appearance.font.family.monospace
                            color: FileManagerStyle.colOnSurface
                            selectByMouse: true
                            clip: true

                            StyledText {
                                visible: !parent.text
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Paste hash to verify…")
                                font.pixelSize: 11
                                color: FileManagerStyle.colSubtext
                            }
                        }

                        Rectangle {
                            visible: root.verifyInput.trim().length > 0
                            implicitHeight: 22
                            implicitWidth: vBadgeRow.implicitWidth + 12
                            radius: 11
                            color: root.hashMatches ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colErrorContainer

                            Row {
                                id: vBadgeRow
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.hashMatches ? "check_circle" : "cancel"
                                    iconSize: 13
                                    color: root.hashMatches ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnErrorContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.hashMatches ? Translation.tr("Match") : Translation.tr("Mismatch")
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: root.hashMatches ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnErrorContainer
                                }
                            }
                        }
                    }
                }
            }
        }
    }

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

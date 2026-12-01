pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../views"

/**
 * Dynamic Smart Folder page matching Expressive File Manager's Smart.tsx.
 * Hosts the live scope + M3EConditionList rule bar above the virtualized FolderView.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    required property Item dragSurface
    property int paneIndex: 0
    property bool active: true
    property bool split: false
    property int otherIndex: -1

    signal trashMutated()

    readonly property var paneData: {
        const list = root.store?.activeTab?.panes ?? [];
        return root.paneIndex < list.length ? list[root.paneIndex] : null;
    }
    readonly property string loc: {
        const h = paneData?.history ?? [];
        const i = Math.max(0, Math.min(paneData?.idx ?? 0, h.length - 1));
        return h.length > 0 ? String(h[i] || "") : "";
    }
    readonly property var smartFolder: root.store?.findSmartFolder(root.loc) ?? null
    readonly property var hue: FileManagerStyle.hueTokens(String(smartFolder?.hue ?? "violet"))
    readonly property var folderViewItem: smartFolderView

    property bool pickingCustomFolder: false
    property string customFolderDraft: ""

    readonly property var conditionFields: ({
        name: { label: "Name", icon: "text_fields", ops: ["contains", "starts with", "ends with", "does not contain"] },
        ext: {
            label: "Format / Extension",
            icon: "code",
            ops: ["is", "is not"],
            presets: [
                "png, jpg, jpeg, webp",
                "png", "jpg", "webp", "avif", "svg",
                "pdf", "docx, doc, odt",
                "mp4, mkv, webm", "mp3, flac, wav",
                "zip, tar, 7z, rar",
                "appimage, deb, rpm, iso"
            ]
        },
        type: { label: "Type", icon: "category", ops: ["is", "is not"], choices: ["PDF", "Image", "Video", "Audio", "Document", "Archive", "Code", "Application", "Disk image", "Game ROM", "Folder"] },
        size: { label: "Size", icon: "straighten", ops: ["larger than", "smaller than"], unit: "MB" },
        age: { label: "Modified", icon: "schedule", ops: ["newer than", "older than"], unit: "days" },
        origin: { label: "Came from", icon: "smartphone", ops: ["is"], choices: ["Phone"] },
        tag: { label: "Tag", icon: "sell", ops: ["has", "does not have"], choices: ["Work", "Finance", "College", "Personal", "Travel", "Ideas"] }
    })

    function updateDropHover(winX: real, winY: real): var {
        return smartFolderView ? smartFolderView.updateDropHover(winX, winY) : null;
    }

    function clearDropHover(): void {
        if (smartFolderView)
            smartFolderView.clearDropHover();
    }

    function openScopeMenu(anchorItem: Item): void {
        if (!root.menuHost || !anchorItem || !root.smartFolder)
            return;
        const curScope = String(root.smartFolder.scope ?? "everywhere");
        const home = FileUtils.trimFileProtocol(Directories.home);
        const g0 = [
            {
                icon: "public",
                label: Translation.tr("Everywhere"),
                checked: curScope === "everywhere",
                onClick: () => {
                    root.store.patchSmartFolder(root.smartFolder.id, { scope: "everywhere" });
                    smartFolderView.reload(false);
                }
            }
        ];
        const places = [
            { label: "Downloads", icon: "download", path: FileUtils.trimFileProtocol(Directories.downloads) },
            { label: "Documents", icon: "description", path: FileUtils.trimFileProtocol(Directories.documents) },
            { label: "Pictures", icon: "image", path: FileUtils.trimFileProtocol(Directories.pictures) },
            { label: "Videos", icon: "movie", path: FileUtils.trimFileProtocol(Directories.videos) },
            { label: "Music", icon: "music_note", path: FileUtils.trimFileProtocol(Directories.music) },
            { label: "Projects", icon: "code_blocks", path: home + "/Projects" },
            { label: "Desktop", icon: "desktop_windows", path: FileUtils.trimFileProtocol(Directories.desktop) },
            { label: "Home folder", icon: "home", path: home }
        ];
        const g1 = [];
        for (let i = 0; i < places.length; i++) {
            const pl = places[i];
            g1.push({
                icon: pl.icon,
                label: Translation.tr(pl.label),
                checked: curScope === pl.path,
                onClick: () => {
                    root.store.patchSmartFolder(root.smartFolder.id, { scope: pl.path });
                    smartFolderView.reload(false);
                }
            });
        }
        const roots = FileManagerService.roots ?? [];
        const g2 = [];
        for (let i = 0; i < roots.length; i++) {
            const r = roots[i];
            if (!r || !r.mount)
                continue;
            g2.push({
                icon: String(r.icon || "hard_drive_2"),
                label: String(r.label || r.mount),
                checked: curScope === r.mount,
                onClick: () => {
                    root.store.patchSmartFolder(root.smartFolder.id, { scope: String(r.mount) });
                    smartFolderView.reload(false);
                }
            });
        }
        const g3 = [
            {
                icon: "folder_open",
                label: Translation.tr("Choose custom folder…"),
                onClick: () => {
                    root.customFolderDraft = curScope === "everywhere" ? home : curScope;
                    root.pickingCustomFolder = true;
                }
            }
        ];
        const groups = g2.length > 0 ? [g0, g1, g2, g3] : [g0, g1, g3];
        root.menuHost.openAtItem(anchorItem, groups, 240, "left");
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Missing smart folder fallback
        M3EEmptyState {
            visible: !root.smartFolder
            Layout.fillWidth: true
            Layout.fillHeight: true
            shape: MaterialShape.Shape.Pentagon
            icon: "folder_special"
            title: Translation.tr("Smart folder not found")
            subtitle: Translation.tr("This smart folder no longer exists.")
            actionLabel: Translation.tr("Go to Home")
            actionIcon: "home"
            onActionTriggered: root.store.navigate("home", root.paneIndex)
        }

        // ── Top Smart Rule Bar (Smart.tsx:18-35) ────────────────────────
        Rectangle {
            visible: !!root.smartFolder
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.topMargin: 16
            implicitHeight: ruleBarRow.implicitHeight + 20
            radius: Math.round(26 * Appearance.rounding.scale)
            color: FileManagerStyle.colSurfaceContainer

            RowLayout {
                id: ruleBarRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 10

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignTop
                    shape: MaterialShape.Shape.Pentagon
                    text: String(root.smartFolder?.icon ?? "folder_special")
                    iconSize: 18
                    padding: 9
                    color: root.hue.container
                    colSymbol: root.hue.onContainer
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 8

                    StyledText {
                        height: 36
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Files")
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }

                    // Scope dropdown pill
                    RippleButton {
                        id: scopeBtn
                        implicitHeight: 36
                        implicitWidth: Math.ceil(scopeRow.implicitWidth) + 24
                        width: implicitWidth
                        height: implicitHeight
                        buttonRadius: 18
                        padding: 0
                        colBackground: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.14)
                        onClicked: root.openScopeMenu(scopeBtn)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: scopeRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String(root.smartFolder?.scope ?? "everywhere") === "everywhere" ? "public" : "folder"
                                    iconSize: 16
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: {
                                        const sc = String(root.smartFolder?.scope ?? "everywhere");
                                        return sc === "everywhere"
                                            ? Translation.tr("everywhere")
                                            : `${Translation.tr("in")} ${root.store.locationLabel(sc)}`;
                                    }
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurface
                                }
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "arrow_drop_down"
                                    iconSize: 16
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }

                    StyledText {
                        height: 36
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("where")
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: FileManagerStyle.colSubtext
                    }

                    M3EConditionList {
                        conds: root.smartFolder?.conds ?? []
                        menuHost: root.menuHost
                        fieldsMeta: root.conditionFields
                        tone: "surface"
                        onEdited: nextConds => {
                            if (!root.smartFolder)
                                return;
                            root.store.patchSmartFolder(root.smartFolder.id, { conds: nextConds });
                            smartFolderView.reload(false);
                        }
                    }

                    // Subfolders recursion toggle
                    RippleButton {
                        id: recToggleBtn
                        readonly property bool isRec: root.smartFolder?.recursive !== false
                        implicitHeight: 36
                        implicitWidth: Math.ceil(recRow.implicitWidth) + 22
                        width: implicitWidth
                        height: implicitHeight
                        buttonRadius: 18
                        padding: 0
                        colBackground: isRec ? FileManagerStyle.colSecondaryContainer : Qt.alpha(FileManagerStyle.colOnSurface, 0.07)
                        colBackgroundHover: isRec ? FileManagerStyle.colSecondaryContainerHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.13)
                        onClicked: {
                            if (!root.smartFolder) return;
                            root.store.patchSmartFolder(root.smartFolder.id, { recursive: !recToggleBtn.isRec });
                            smartFolderView.reload(false);
                        }
                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: recRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: recToggleBtn.isRec ? "account_tree" : "folder"
                                    iconSize: 15
                                    color: recToggleBtn.isRec ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Subfolders")
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: recToggleBtn.isRec ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }

                    // Include subfolders in results toggle
                    RippleButton {
                        id: incDirToggleBtn
                        readonly property bool incDir: !!root.smartFolder?.includeFolders
                        implicitHeight: 36
                        implicitWidth: Math.ceil(incRow.implicitWidth) + 22
                        width: implicitWidth
                        height: implicitHeight
                        buttonRadius: 18
                        padding: 0
                        colBackground: incDir ? FileManagerStyle.colSecondaryContainer : Qt.alpha(FileManagerStyle.colOnSurface, 0.07)
                        colBackgroundHover: incDir ? FileManagerStyle.colSecondaryContainerHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.13)
                        onClicked: {
                            if (!root.smartFolder) return;
                            root.store.patchSmartFolder(root.smartFolder.id, { includeFolders: !incDirToggleBtn.incDir });
                            smartFolderView.reload(false);
                        }
                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: incRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "create_new_folder"
                                    iconSize: 15
                                    color: incDirToggleBtn.incDir ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Show folders")
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: incDirToggleBtn.incDir ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }

                // Live match count in t-digits
                StyledText {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 6
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    text: String(smartFolderView.visibleItems?.length ?? 0)
                    font.family: FileManagerStyle.fontMain
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }

                // Delete smart folder
                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: 18
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: FileManagerStyle.colErrorContainer
                    onClicked: {
                        if (root.smartFolder)
                            root.store.deleteSmartFolder(root.smartFolder.id);
                    }

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "delete"
                        iconSize: 19
                        color: FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledToolTip { text: Translation.tr("Delete smart folder") }
                }
            }
        }

        // ── Inline custom folder picker bar ─────────────────────────────
        Rectangle {
            visible: !!root.smartFolder && root.pickingCustomFolder
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.topMargin: 8
            implicitHeight: 48
            radius: Math.round(20 * Appearance.rounding.scale)
            color: FileManagerStyle.colSurfaceHigh

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                spacing: 8

                MaterialSymbol { text: "folder_open"; iconSize: 18; color: FileManagerStyle.colPrimary }

                TextInput {
                    id: customScopeInput
                    Layout.fillWidth: true
                    text: root.customFolderDraft
                    onTextChanged: root.customFolderDraft = text
                    font.family: FileManagerStyle.fontMain
                    font.pixelSize: 13
                    color: FileManagerStyle.colOnSurface
                    selectionColor: FileManagerStyle.colPrimaryContainer
                    selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                    clip: true
                    Keys.onReturnPressed: {
                        const p = String(root.customFolderDraft || "").trim();
                        if (p.length > 0 && root.smartFolder) {
                            root.store.patchSmartFolder(root.smartFolder.id, { scope: p });
                            smartFolderView.reload(false);
                        }
                        root.pickingCustomFolder = false;
                    }
                    Keys.onEscapePressed: root.pickingCustomFolder = false
                }

                RippleButton {
                    implicitHeight: 32
                    implicitWidth: 72
                    buttonRadius: 16
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: {
                        const p = String(root.customFolderDraft || "").trim();
                        if (p.length > 0 && root.smartFolder) {
                            root.store.patchSmartFolder(root.smartFolder.id, { scope: p });
                            smartFolderView.reload(false);
                        }
                        root.pickingCustomFolder = false;
                    }
                    contentItem: Item {
                        anchors.fill: parent
                        StyledText { anchors.centerIn: parent; text: Translation.tr("Apply"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimary }
                    }
                }

                RippleButton {
                    implicitHeight: 32
                    implicitWidth: 32
                    buttonRadius: 16
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.1)
                    onClicked: root.pickingCustomFolder = false
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16; color: FileManagerStyle.colOnSurfaceVariant }
                }
            }
        }

        // ── Virtualized FolderView displaying live matching files ───────
        FolderView {
            id: smartFolderView
            visible: !!root.smartFolder
            Layout.fillWidth: true
            Layout.fillHeight: true
            store: root.store
            menuHost: root.menuHost
            dragSurface: root.dragSurface
            paneIndex: root.paneIndex
            active: root.active
            split: root.split
            otherIndex: root.otherIndex
            onTrashMutated: root.trashMutated()
        }
    }
}

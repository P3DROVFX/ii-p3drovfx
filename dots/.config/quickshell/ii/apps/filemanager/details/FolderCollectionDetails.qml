pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Handles FolderDetails, CollectionDetails (Recent/Starred), and TrashDetails
 * matching Details.tsx.
 */
ColumnLayout {
    id: root

    required property var store
    required property string loc
    required property var items

    signal trashMutated()

    readonly property bool isTrash: root.loc === "trash"
    readonly property bool isCollection: root.loc === "recent" || root.loc === "starred"
    readonly property bool isFolder: !root.isTrash && !root.isCollection

    // Recursive size of the open folder (`dirsize`); -1 until it answers. The listing
    // alone gives folders their entry size only, so subfolders would not count.
    property real scanTotal: -1
    property bool scanComplete: true
    property var scanChildren: []
    property int _scanToken: 0

    function loadScan(): void {
        const tok = ++root._scanToken;
        if (!root.isFolder || !root.loc) {
            root.scanTotal = -1;
            root.scanChildren = [];
            return;
        }
        const loc = root.loc;
        FileManagerService.loadDirSize(loc, res => {
            if (tok !== root._scanToken || loc !== root.loc)
                return;
            const ok = !!(res && res.ok);
            root.scanTotal = ok ? Number(res.total ?? 0) : -1;
            root.scanComplete = !ok || res.complete !== false;
            root.scanChildren = ok && Array.isArray(res.children) ? res.children : [];
        });
    }

    onLocChanged: {
        root.scanTotal = -1;
        root.scanChildren = [];
        root.scanComplete = true;
        root.loadScan();
    }
    // A new listing after a change re-asks; the service answers from cache unless
    // the folder (or one below it) was mutated.
    onItemsChanged: scanDebounce.restart()
    Component.onCompleted: root.loadScan()

    Timer {
        id: scanDebounce
        interval: 400
        onTriggered: root.loadScan()
    }

    readonly property real totalBytes: root.isFolder && root.scanTotal >= 0 ? root.scanTotal : root.listedBytes
    readonly property real listedBytes: {
        let s = 0;
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++)
            s += Number(list[i]?.size ?? 0);
        return s;
    }

    readonly property int folderCount: {
        let c = 0;
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.isDir || list[i]?.kind === "folder")
                c++;
        }
        return c;
    }

    readonly property int fileCount: Math.max(0, (root.items?.length ?? 0) - folderCount)

    readonly property var customApp: root.isFolder ? (root.store?.folderIcons?.[root.loc] ?? null) : null
    readonly property var folderHue: {
        if (root.customApp?.hue)
            return FileManagerStyle.hueTokens(root.customApp.hue);
        const name = root.store.locationLabel(root.loc);
        return FileManagerStyle.hueTokens(Fmt.hueForItem({ isDir: true, name: name }));
    }

    readonly property var largestRows: {
        // Scanned children carry recursive sizes; hidden ones stay in the total only.
        const showHidden = !!root.store?.showHidden;
        const list = root.isFolder && root.scanChildren.length > 0
            ? root.scanChildren.filter(c => showHidden || !String(c.name ?? "").startsWith("."))
            : (root.items ?? []).slice();
        list.sort((a, b) => Number(b.size ?? 0) - Number(a.size ?? 0));
        const out = [];
        for (let i = 0; i < Math.min(5, list.length); i++) {
            const it = list[i];
            out.push({
                id: String(it.path ?? ""),
                name: String(it.name ?? ""),
                size: Number(it.size ?? 0),
                hue: Fmt.hueForItem(it),
                icon: Fmt.iconForItem(it)
            });
        }
        return out;
    }

    readonly property var recentFiles: {
        const list = [];
        const src = root.items ?? [];
        for (let i = 0; i < src.length; i++) {
            if (!(src[i]?.isDir || src[i]?.kind === "folder"))
                list.push(src[i]);
        }
        list.sort((a, b) => Number(b.mtime ?? 0) - Number(a.mtime ?? 0));
        return list.slice(0, 4);
    }

    readonly property var trashOrigins: {
        if (!root.isTrash)
            return [];
        const map = {};
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++) {
            const orig = String(list[i]?.origDir ?? "");
            const lbl = orig ? (orig.split("/").pop() || orig) : "—";
            map[lbl] = (map[lbl] || 0) + 1;
        }
        const out = [];
        for (const k in map)
            out.push({ name: k, count: map[k] });
        out.sort((a, b) => b.count - a.count);
        return out;
    }

    readonly property real latestMtime: {
        let best = 0;
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++) {
            const m = Number(list[i]?.mtime ?? 0);
            if (m > best) best = m;
        }
        return best;
    }

    Layout.fillWidth: true
    spacing: 0

    // ── MODE A: FolderDetails ───────────────────────────────────────────
    ColumnLayout {
        visible: root.isFolder
        Layout.fillWidth: true
        spacing: 0

        // Tinted hero size card (matching prototype Details.tsx:FolderDetails)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 40
            radius: 28
            color: root.folderHue.container

            ColumnLayout {
                id: heroCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 20
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true

                    MaterialSymbol {
                        text: root.customApp?.icon || root.store.locationIcon(root.loc)
                        iconSize: 30
                        fill: 1
                        color: root.folderHue.onContainer
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        visible: root.latestMtime > 0
                        text: Fmt.fmtAgo(root.latestMtime)
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCondensed
                        opacity: 0.78
                        color: root.folderHue.onContainer
                    }
                }

                StyledText {
                    Layout.topMargin: 22
                    text: Fmt.fmtSize(root.totalBytes, 1).split(" ")[0]
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 64
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: root.folderHue.onContainer
                }

                StyledText {
                    Layout.topMargin: 4
                    text: (root.scanComplete ? Translation.tr("%1 in this folder") : Translation.tr("%1 in this folder (at least)"))
                        .arg(Fmt.fmtSize(root.totalBytes, 1).split(" ")[1] || "B")
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesWide
                    color: root.folderHue.onContainer
                }

                Row {
                    Layout.topMargin: 12
                    spacing: 16
                    StyledText { text: `${root.folderCount} ${Translation.tr("folders")}`; font.pixelSize: 12; font.weight: Font.DemiBold; opacity: 0.85; color: root.folderHue.onContainer }
                    StyledText { text: `${root.fileCount} ${Translation.tr("files")}`; font.pixelSize: 12; font.weight: Font.DemiBold; opacity: 0.85; color: root.folderHue.onContainer }
                    StyledText { text: `${(root.items ?? []).length} ${Translation.tr("total")}`; font.pixelSize: 12; font.weight: Font.DemiBold; opacity: 0.85; color: root.folderHue.onContainer }
                }
            }
        }

        DetailsSectionTitle {
            visible: (root.items ?? []).length > 0
            title: Translation.tr("Composition")
        }
        DetailsComposition {
            visible: (root.items ?? []).length > 0
            items: root.items
        }

        DetailsSectionTitle {
            visible: root.largestRows.length > 0
            title: Translation.tr("Largest items")
        }
        DetailsRanked {
            visible: root.largestRows.length > 0
            rows: root.largestRows
            onRowClicked: id => {
                if (!id) return;
                const list = root.items ?? [];
                for (let i = 0; i < list.length; i++) {
                    if (list[i].path === id) {
                        if (list[i].isDir || list[i].kind === "folder")
                            root.store.navigate(id);
                        else
                            root.store.setSel([id], id);
                        return;
                    }
                }
            }
        }

        DetailsSectionTitle {
            visible: root.recentFiles.length > 0
            title: Translation.tr("Recently changed")
        }

        ColumnLayout {
            visible: root.recentFiles.length > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.recentFiles

                delegate: RippleButton {
                    id: recBtn
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 50
                    buttonRadius: 16
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                    onClicked: root.store.setSel([String(modelData.path ?? "")], String(modelData.path ?? ""))

                    contentItem: Item {
                        anchors.fill: parent
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 8
                            spacing: 10

                            FileThumb {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                item: recBtn.modelData
                                thumbBucket: 128
                                radius: 11
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: String(recBtn.modelData?.name ?? "")
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    text: Fmt.fmtAgo(recBtn.modelData?.mtime ?? 0)
                                    font.pixelSize: 11
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── MODE B: CollectionDetails (Recent / Starred) ────────────────────
    ColumnLayout {
        visible: root.isCollection
        Layout.fillWidth: true
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 2

            StyledText {
                text: String((root.items ?? []).length)
                font.family: FileManagerStyle.fontDigits
                font.pixelSize: 88
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesDigits
                color: FileManagerStyle.colOnSurface
            }
            StyledText {
                text: root.loc === "starred" ? Translation.tr("starred items") : Translation.tr("recent files")
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: 22
                font.variableAxes: FileManagerStyle.axesDisplay
                color: FileManagerStyle.colOnSurface
            }
            StyledText {
                text: Fmt.fmtSize(root.totalBytes)
                font.pixelSize: 13
                color: FileManagerStyle.colSubtext
            }
        }

        DetailsSectionTitle {
            visible: (root.items ?? []).length > 0
            title: Translation.tr("By type")
        }
        DetailsComposition {
            visible: (root.items ?? []).length > 0
            items: root.items
        }
    }

    // ── MODE C: TrashDetails ────────────────────────────────────────────
    ColumnLayout {
        visible: root.isTrash
        Layout.fillWidth: true
        spacing: 0

        Column {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 12
            spacing: 6

            MaterialShapeWrappedMaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                shape: MaterialShape.Shape.SoftBurst
                text: "delete"
                iconSize: 48
                padding: 36
                color: FileManagerStyle.colLayer2
                colSymbol: FileManagerStyle.colOnSurface
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Fmt.fmtSize(root.totalBytes, 1)
                font.family: FileManagerStyle.fontDigits
                font.pixelSize: 54
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesDigits
                color: FileManagerStyle.colOnSurface
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Translation.tr("%1 items waiting").arg((root.items ?? []).length)
                font.pixelSize: 13
                color: FileManagerStyle.colSubtext
            }
        }

        DetailsSectionTitle {
            visible: root.trashOrigins.length > 0
            title: Translation.tr("Where they came from")
        }

        ColumnLayout {
            visible: root.trashOrigins.length > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.trashOrigins
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: 14
                    color: FileManagerStyle.colLayer2

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: modelData.name
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: String(modelData.count)
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }

        ColumnLayout {
            visible: (root.items ?? []).length > 0
            Layout.fillWidth: true
            Layout.topMargin: 18
            spacing: 8

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 42
                buttonRadius: 21
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                onClicked: {
                    const names = [];
                    const list = root.items ?? [];
                    for (let i = 0; i < list.length; i++) {
                        if (list[i]?.trashName)
                            names.push(list[i].trashName);
                    }
                    if (names.length === 0) return;
                    FileManagerService.restoreTrash(names, res => {
                        if (res && res.ok) {
                            FileManagerService.directoryMutated("trash");
                            root.trashMutated();
                            root.store.showToast(Translation.tr("Restored %1 items").arg(names.length), "restore_from_trash", "", null);
                        }
                    });
                }

                DashedBorder {
                    anchors.fill: parent
                    color: FileManagerStyle.colOutline
                    borderWidth: 2
                    dashLength: 6
                    gapLength: 4
                    radius: 21
                }

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "restore_from_trash"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Restore all"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                    }
                }
            }

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 42
                buttonRadius: 21
                padding: 0
                colBackground: FileManagerStyle.colErrorContainer
                colBackgroundHover: Qt.darker(FileManagerStyle.colErrorContainer, 1.08)
                onClicked: {
                    FileManagerService.emptyTrash(res => {
                        if (res && res.ok) {
                            FileManagerService.directoryMutated("trash");
                            root.trashMutated();
                            root.store.showToast(Translation.tr("Trash emptied"), "delete_forever", "", null);
                        }
                    });
                }

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "delete_forever"; iconSize: 18; color: FileManagerStyle.colOnErrorContainer }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Empty trash"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnErrorContainer }
                    }
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.presets

/**
 * Settings -> Hyprland -> Cursor & icons -> Community store.
 *
 * Zero server, zero central index: discovers public GitHub repositories tagged
 * with `ii-p3drovfx-cursor` carrying a `cursor-pack.json` manifest or prebuilt
 * Linux cursor theme. Reuses PresetStore's GithubSignInPanel for publishing.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Cursor store")
    subtitle: Translation.tr("Discover, install, update, and publish community cursor packs")

    // 0 browse · 1 installed · 2 publish
    property int activeTab: 0
    // 0 stars · 1 recently updated · 2 name
    property int sortMode: 1
    property bool applyOnInstall: true

    // Publish form state
    property string publishPackPath: ""
    property string publishRepoName: "ii-cursors"
    property string publishCursorId: ""
    property string publishDescription: ""
    property string publishVersion: "1.0.0"
    property bool publishPrivate: false
    property bool publishOverwrite: false

    readonly property string portalScript: FileUtils.trimFileProtocol(`${Directories.scriptPath}/portal_pick.py`)
    readonly property string homeDir: FileUtils.trimFileProtocol(String(Directories.home ?? ""))
    readonly property var userThemes: Array.from(HyprlandEnv.themes ?? []).filter(theme => {
        const dir = String(theme.dir ?? "");
        return page.homeDir !== "" && (
            dir.startsWith(page.homeDir + "/.local/share/icons")
            || dir.startsWith(page.homeDir + "/.icons")
        );
    })

    readonly property var sortedResults: {
        const rows = Array.from(CursorStore.discoverResults ?? []).slice();
        if (page.sortMode === 1)
            rows.sort((a, b) => String(b.updatedAt ?? "").localeCompare(String(a.updatedAt ?? "")));
        else if (page.sortMode === 2)
            rows.sort((a, b) => String(a.title ?? a.name ?? "").toLowerCase().localeCompare(String(b.title ?? b.name ?? "").toLowerCase()));
        else
            rows.sort((a, b) => (b.stars ?? 0) - (a.stars ?? 0));
        return rows;
    }

    function themeFullPath(theme: var): string {
        const dir = String(theme?.dir ?? "").replace(/\/+$/, "");
        const name = String(theme?.name ?? "");
        if (dir === "" || name === "") return dir;
        if (dir.endsWith("/" + name)) return dir;
        return `${dir}/${name}`;
    }

    function slugifyCursorId(raw: string): string {
        return String(raw ?? "")
            .toLowerCase()
            .replace(/[^a-z0-9._\-]+/g, "-")
            .replace(/^[-._]+|[-._]+$/g, "")
            .slice(0, 64);
    }

    function prefillFromTheme(theme: var) {
        if (!theme || !theme.dir) return;
        const name = String(theme.name ?? "");
        const title = String(theme.title ?? name);
        page.publishPackPath = page.themeFullPath(theme);
        page.publishCursorId = page.slugifyCursorId(name);
        page.publishDescription = Translation.tr("%1 cursor theme").arg(title);
        page.activeTab = 2;
    }

    Component.onCompleted: {
        HyprlandEnv.refreshThemes();
        CursorStore.refreshInstalled();
        CursorStore.discover("", 30, false);
        CursorStore.checkUpdates();
        if (CursorStore.pendingPublishTheme) {
            const pending = CursorStore.pendingPublishTheme;
            CursorStore.pendingPublishTheme = null;
            page.prefillFromTheme(pending);
        }
    }

    Timer {
        id: searchDebounce
        interval: 700
        repeat: false
        onTriggered: CursorStore.discover(searchField.text, 30, false)
    }

    function pickPublishPack() {
        if (pickPackProc.running) return;
        pickPackProc.command = [
            "python3", page.portalScript,
            "--title", Translation.tr("Select exported cursor pack (.zip)"),
            "--folder", page.homeDir,
            "--filter", Translation.tr("Cursor pack zip") + "|*.zip",
            "--filter", Translation.tr("All files") + "|*"
        ];
        pickPackProc.running = true;
    }

    function setPublishPath(p: string) {
        page.publishPackPath = p;
        if (p !== "") {
            const stem = p.split("/").pop().replace(/\.zip$/i, "");
            page.publishCursorId = page.slugifyCursorId(stem);
        }
    }

    // Tab switcher
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        HyprPill {
            materialIcon: "storefront"
            mainText: Translation.tr("Browse")
            prominent: page.activeTab === 0
            onClicked: page.activeTab = 0
        }

        HyprPill {
            materialIcon: "inventory_2"
            mainText: CursorStore.installed.length > 0
                ? Translation.tr("Installed (%1)").arg(CursorStore.installed.length)
                : Translation.tr("Installed")
            prominent: page.activeTab === 1
            onClicked: {
                page.activeTab = 1;
                CursorStore.refreshInstalled();
                CursorStore.checkUpdates();
            }
        }

        HyprPill {
            materialIcon: "cloud_upload"
            mainText: Translation.tr("Publish")
            prominent: page.activeTab === 2
            onClicked: page.activeTab = 2
        }

        Item { Layout.fillWidth: true }
    }

    StyledText {
        Layout.fillWidth: true
        visible: CursorStore.statusText !== ""
        text: CursorStore.statusText
        wrapMode: Text.WordWrap
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: CursorStore.statusError ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
    }

    // Install conflict prompt (Replace / Rename / Cancel)
    Rectangle {
        id: conflictCard
        visible: CursorStore.installConflict !== null
        Layout.fillWidth: true
        implicitHeight: conflictCol.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colSecondaryContainer

        property string renameValue: ""
        Connections {
            target: CursorStore
            function onInstallConflictChanged() {
                if (CursorStore.installConflict)
                    conflictCard.renameValue = String(CursorStore.installConflict.suggestedRename ?? "");
            }
        }

        ColumnLayout {
            id: conflictCol
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSecondaryContainer
                text: CursorStore.installConflict ? String(CursorStore.installConflict.message ?? "") : ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialTextField {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("New local theme name")
                    text: conflictCard.renameValue
                    onTextChanged: {
                        if (conflictCard.renameValue !== text) conflictCard.renameValue = text;
                    }
                }

                HyprPill {
                    prominent: true
                    enabled: !CursorStore.working && conflictCard.renameValue.trim() !== ""
                    materialIcon: "drive_file_rename_outline"
                    mainText: Translation.tr("Install renamed")
                    onClicked: {
                        const c = CursorStore.installConflict;
                        if (c) CursorStore.installPack(String(c.slug), conflictCard.renameValue.trim(), Boolean(c.applyNow), false);
                    }
                }

                HyprPill {
                    enabled: !CursorStore.working
                    materialIcon: "swap_horiz"
                    mainText: Translation.tr("Replace")
                    onClicked: {
                        const c = CursorStore.installConflict;
                        if (c) CursorStore.installPack(String(c.slug), String(c.theme), Boolean(c.applyNow), true);
                    }
                }

                HyprPill {
                    materialIcon: "close"
                    mainText: Translation.tr("Cancel")
                    onClicked: CursorStore.clearInstallConflict()
                }
            }
        }
    }

    // Non-collection existing repo confirmation prompt
    Rectangle {
        visible: CursorStore.publishInitPrompt !== null
        Layout.fillWidth: true
        implicitHeight: initCol.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colSecondaryContainer

        ColumnLayout {
            id: initCol
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSecondaryContainer
                text: CursorStore.publishInitPrompt ? String(CursorStore.publishInitPrompt.message ?? "") : ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item { Layout.fillWidth: true }

                HyprPill {
                    materialIcon: "close"
                    mainText: Translation.tr("Cancel")
                    onClicked: CursorStore.clearPublishInitPrompt()
                }

                HyprPill {
                    prominent: true
                    enabled: !CursorStore.working
                    materialIcon: "create_new_folder"
                    mainText: Translation.tr("Initialize collection & publish")
                    onClicked: CursorStore.publishPack(
                        page.publishPackPath,
                        page.publishRepoName.trim(),
                        page.publishCursorId.trim(),
                        page.publishDescription.trim(),
                        page.publishVersion.trim() || "1.0.0",
                        page.publishPrivate,
                        page.publishOverwrite,
                        true
                    )
                }
            }
        }
    }

    // ------------------------------------------------------------------ Tab 0: Browse

    ColumnLayout {
        visible: page.activeTab === 0
        Layout.fillWidth: true
        spacing: 12

        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "info"
            text: Translation.tr("Community cursor packs are public GitHub repositories tagged with ii-p3drovfx-cursor and are not reviewed by this project.")
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            HyprSearchField {
                id: searchField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Search community cursors…")
                onTextChanged: CursorStore.discover(searchField.text, 30, false)
                onAccepted: {
                    searchDebounce.stop();
                    CursorStore.discover(searchField.text, 30, true);
                }
            }

            HyprPill {
                materialIcon: "refresh"
                mainText: Translation.tr("Refresh")
                enabled: !CursorStore.discovering
                onClicked: {
                    searchDebounce.stop();
                    CursorStore.discover(searchField.text, 30, true);
                    CursorStore.checkUpdates();
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { "mode": 0, "icon": "star", "label": Translation.tr("Stars") },
                    { "mode": 1, "icon": "schedule", "label": Translation.tr("Updated") },
                    { "mode": 2, "icon": "sort_by_alpha", "label": Translation.tr("Name") }
                ]

                delegate: HyprPill {
                    id: sortChip
                    required property var modelData
                    materialIcon: sortChip.modelData.icon
                    mainText: sortChip.modelData.label
                    prominent: page.sortMode === sortChip.modelData.mode
                    onClicked: page.sortMode = sortChip.modelData.mode
                }
            }

            Item { Layout.fillWidth: true }

            RippleButton {
                implicitHeight: 34
                horizontalPadding: 12
                buttonRadius: Appearance.rounding.full
                colBackground: page.applyOnInstall ? Appearance.colors.colSecondaryContainer : "transparent"
                colBackgroundHover: page.applyOnInstall ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                onClicked: page.applyOnInstall = !page.applyOnInstall
                contentItem: RowLayout {
                    spacing: 6
                    MaterialSymbol {
                        text: page.applyOnInstall ? "check_circle" : "radio_button_unchecked"
                        iconSize: 16
                        color: page.applyOnInstall ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                    }
                    StyledText {
                        text: Translation.tr("Apply on install")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: page.applyOnInstall ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        StyledIndeterminateProgressBar {
            Layout.fillWidth: true
            visible: CursorStore.discovering
        }

        StyledText {
            Layout.fillWidth: true
            visible: CursorStore.discoverError !== ""
            text: CursorStore.discoverError
            wrapMode: Text.WordWrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.m3colors.m3error
        }

        StyledText {
            Layout.fillWidth: true
            Layout.margins: 20
            visible: !CursorStore.discovering && page.sortedResults.length === 0 && CursorStore.discoverError === ""
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Translation.tr("No community cursor packs found yet. Export a pack from Make a custom cursor and publish it in the Publish tab to be the first!")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12
            uniformCellWidths: true

            Repeater {
                model: page.sortedResults

                delegate: StorePackCard {
                    required property var modelData
                    entry: modelData
                }
            }
        }
    }

    // ------------------------------------------------------------------ Tab 1: Installed & updates

    ColumnLayout {
        visible: page.activeTab === 1
        Layout.fillWidth: true
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Themes linked to GitHub repositories for one-click updates.")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            HyprPill {
                materialIcon: "sync"
                mainText: CursorStore.checkingUpdates ? Translation.tr("Checking…") : Translation.tr("Check updates")
                enabled: !CursorStore.checkingUpdates
                onClicked: CursorStore.checkUpdates()
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.margins: 20
            visible: CursorStore.installed.length === 0
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("No community cursor packs installed or published yet.")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
        }

        Repeater {
            model: CursorStore.installed

            delegate: Rectangle {
                id: instRow
                required property var modelData
                readonly property var upd: CursorStore.updates[modelData.theme] ?? null
                readonly property bool hasUpdate: upd?.updateAvailable === true

                Layout.fillWidth: true
                implicitHeight: instCol.implicitHeight + 24
                radius: Appearance.rounding.large
                color: Appearance.colors.colLayer1

                RowLayout {
                    id: instCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        margins: 14
                    }
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: `${instRow.modelData.theme} · v${instRow.modelData.version || "1.0.0"}`
                            elide: Text.ElideRight
                            font.family: Appearance.font.family.title
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colOnLayer1
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: String(instRow.modelData.slug ?? "")
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }

                    HyprPill {
                        visible: instRow.hasUpdate
                        prominent: true
                        enabled: !CursorStore.working
                        materialIcon: "system_update_alt"
                        mainText: Translation.tr("Update")
                        onClicked: CursorStore.updatePack(String(instRow.modelData.theme), page.applyOnInstall)
                    }

                    HyprPill {
                        visible: instRow.modelData.localExists !== false
                        materialIcon: "check"
                        mainText: Translation.tr("Apply")
                        onClicked: HyprlandEnv.applyCursor(String(instRow.modelData.theme), HyprlandEnv.cursorSize)
                    }

                    HyprPill {
                        materialIcon: "link_off"
                        mainText: Translation.tr("Unlink")
                        enabled: !CursorStore.working
                        onClicked: CursorStore.unlinkPack(String(instRow.modelData.theme))
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ Tab 2: Publish

    HyprPane {
        visible: page.activeTab === 2
        symbol: "cloud_upload"
        title: Translation.tr("Publish a cursor pack")
        subtitle: Translation.tr("Adds the cursor to your GitHub collection repo (default: ii-cursors) tagged ii-p3drovfx-cursor")

        GithubSignInPanel {
            Layout.fillWidth: true
        }

        ColumnLayout {
            visible: page.userThemes.length > 0
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Installed cursors")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: page.userThemes

                    delegate: HyprPill {
                        required property var modelData
                        readonly property bool picked: page.publishPackPath === page.themeFullPath(modelData)
                        prominent: picked
                        materialIcon: picked ? "check" : "arrow_selector_tool"
                        mainText: String(modelData.title ?? modelData.name ?? "")
                        onClicked: page.prefillFromTheme(modelData)
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            HyprPill {
                materialIcon: "archive"
                mainText: page.publishPackPath !== ""
                    ? page.publishPackPath.split("/").pop()
                    : Translation.tr("Pick exported pack (.zip)")
                onClicked: page.pickPublishPack()
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Pick an installed cursor above, or choose an exported pack (.zip) from Make a custom cursor.")
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 12
            rowSpacing: 10
            uniformCellWidths: true

            MaterialTextField {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Collection repo (default: ii-cursors)")
                text: page.publishRepoName
                onTextChanged: {
                    if (page.publishRepoName !== text) page.publishRepoName = text;
                }
            }

            MaterialTextField {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Cursor ID (e.g. zoro-cursor)")
                text: page.publishCursorId
                onTextChanged: {
                    if (page.publishCursorId !== text) page.publishCursorId = text;
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colSubtext
            text: Translation.tr("Will publish to %1/%2/cursors/%3")
                .arg(PresetStore.auth.login || "<user>")
                .arg(page.publishRepoName.trim() || "ii-cursors")
                .arg(page.publishCursorId.trim() || "<cursor-id>")
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 12
            rowSpacing: 10
            uniformCellWidths: true

            MaterialTextField {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Version (e.g. 1.0.0)")
                text: page.publishVersion
                onTextChanged: {
                    if (page.publishVersion !== text) page.publishVersion = text;
                }
            }

            MaterialTextField {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Short description")
                text: page.publishDescription
                onTextChanged: {
                    if (page.publishDescription !== text) page.publishDescription = text;
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            RippleButton {
                implicitHeight: 34
                horizontalPadding: 12
                buttonRadius: Appearance.rounding.full
                colBackground: page.publishPrivate ? Appearance.colors.colSecondaryContainer : "transparent"
                colBackgroundHover: page.publishPrivate ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                onClicked: page.publishPrivate = !page.publishPrivate
                contentItem: RowLayout {
                    spacing: 6
                    MaterialSymbol {
                        text: page.publishPrivate ? "lock" : "public"
                        iconSize: 16
                        color: page.publishPrivate ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                    }
                    StyledText {
                        text: page.publishPrivate ? Translation.tr("Private repository") : Translation.tr("Public (listed in store)")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: page.publishPrivate ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }

            RippleButton {
                implicitHeight: 34
                horizontalPadding: 12
                buttonRadius: Appearance.rounding.full
                colBackground: page.publishOverwrite ? Appearance.colors.colSecondaryContainer : "transparent"
                colBackgroundHover: page.publishOverwrite ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                onClicked: page.publishOverwrite = !page.publishOverwrite
                contentItem: RowLayout {
                    spacing: 6
                    MaterialSymbol {
                        text: page.publishOverwrite ? "check_circle" : "radio_button_unchecked"
                        iconSize: 16
                        color: page.publishOverwrite ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                    }
                    StyledText {
                        text: Translation.tr("Replace if ID exists")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: page.publishOverwrite ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }

            Item { Layout.fillWidth: true }

            HyprPill {
                prominent: true
                materialIcon: CursorStore.working ? "hourglass_top" : "cloud_upload"
                mainText: CursorStore.working ? Translation.tr("Publishing…") : Translation.tr("Publish cursor")
                enabled: PresetStore.auth.authenticated === true
                    && !CursorStore.working
                    && page.publishPackPath !== ""
                    && page.publishRepoName.trim() !== ""
                    && page.publishCursorId.trim() !== ""
                onClicked: CursorStore.publishPack(
                    page.publishPackPath,
                    page.publishRepoName.trim(),
                    page.publishCursorId.trim(),
                    page.publishDescription.trim(),
                    page.publishVersion.trim() || "1.0.0",
                    page.publishPrivate,
                    page.publishOverwrite,
                    false
                )
            }
        }
    }

    // ------------------------------------------------------------------ Pickers & cards

    Process {
        id: pickPackProc
        stdout: StdioCollector {
            id: pickPackOut
        }
        onExited: code => {
            if (code === 0) {
                const picked = String(pickPackOut.text).split("\n")[0].trim();
                if (picked !== "") page.setPublishPath(picked);
            } else if (code === 2) {
                if (fallbackZipLoader.active) fallbackZipLoader.item.open();
                else fallbackZipLoader.active = true;
            }
        }
    }

    Loader {
        id: fallbackZipLoader
        active: false
        sourceComponent: FileDialog {
            currentFolder: Directories.home
            nameFilters: [Translation.tr("Cursor pack zip (*.zip)"), Translation.tr("All files (*)")]
            onAccepted: page.setPublishPath(decodeURIComponent(String(selectedFile).replace(/^file:\/\//, "")))
        }
        onLoaded: item.open()
    }

    component StorePackCard: Rectangle {
        id: card
        required property var entry
        readonly property bool isBusy: CursorStore.working && CursorStore.busySlug === card.entry.slug

        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer1

        ColumnLayout {
            id: cardCol
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 108
                radius: Appearance.rounding.normal
                clip: true
                color: Appearance.colors.colLayer2

                Image {
                    id: previewImg
                    anchors.fill: parent
                    source: card.entry.previewUrl ? String(card.entry.previewUrl) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: previewImg.status !== Image.Ready
                    text: "arrow_selector_tool"
                    iconSize: 32
                    color: Appearance.colors.colSubtext
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: String(card.entry.title ?? card.entry.name ?? "")
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const kindLabel = card.entry.kind === "two" ? Translation.tr("2 cursors")
                            : card.entry.kind === "linux-theme" ? Translation.tr("Linux theme")
                            : Translation.tr("Full pack");
                        return `${card.entry.author ?? ""} · ${kindLabel} · v${card.entry.version ?? "1.0.0"} · ★ ${card.entry.stars ?? 0}`;
                    }
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: String(card.entry.description ?? "") !== ""
                    text: String(card.entry.description ?? "")
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                HyprPill {
                    prominent: !card.entry.installed || card.entry.updateAvailable
                    enabled: !CursorStore.working
                    materialIcon: card.isBusy ? "hourglass_top"
                        : card.entry.updateAvailable ? "system_update_alt"
                        : card.entry.installed ? "check"
                        : "download"
                    mainText: card.isBusy ? Translation.tr("Working…")
                        : card.entry.updateAvailable ? Translation.tr("Update")
                        : card.entry.installed ? Translation.tr("Reinstall")
                        : (page.applyOnInstall ? Translation.tr("Install & apply") : Translation.tr("Install"))
                    onClicked: {
                        if (card.entry.installed && String(card.entry.installedTheme ?? "") !== "")
                            CursorStore.updatePack(String(card.entry.installedTheme), page.applyOnInstall);
                        else
                            CursorStore.installPack(String(card.entry.slug), "", page.applyOnInstall, false);
                    }
                }

                Item { Layout.fillWidth: true }

                RippleButton {
                    implicitWidth: 34
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: Qt.openUrlExternally(String(card.entry.htmlUrl ?? ""))
                    contentItem: MaterialSymbol {
                        text: "open_in_new"
                        iconSize: 18
                        color: Appearance.colors.colSubtext
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
}

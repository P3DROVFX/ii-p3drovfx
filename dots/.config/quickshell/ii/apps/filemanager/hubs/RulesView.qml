pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Automation Rules page matching Expressive File Manager's Rules.tsx.
 * Integrated bidirectionally with the shell's Modes & Routines engine: every rule
 * syncs as a `[Files] <name>` routine in `Modes`, can be triggered from either app,
 * and runs real file operations via `scripts/filemanager/rules_engine.py`.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    property int paneIndex: 0

    readonly property var rulesList: root.store?.rules ?? []
    readonly property var selectedRule: {
        const sid = String(root.store?.ruleSel ?? "");
        for (let i = 0; i < root.rulesList.length; i++) {
            if (root.rulesList[i] && root.rulesList[i].id === sid)
                return root.rulesList[i];
        }
        return root.rulesList.length > 0 ? root.rulesList[0] : null;
    }

    property var liveMatches: []
    property int liveMatchCount: 0
    property int runStep: -1        // -1 idle, 0 When, 1 If, 2 Then
    property bool pickingCustomFolder: false
    property string customFolderDraft: ""
    property var _customFolderCb: null

    readonly property var eventsMeta: ({
        added: { label: "A file is added to", icon: "add_circle" },
        modified: { label: "A file changes in", icon: "edit_document" },
        phone: { label: "Phone sends a file to", icon: "mobile_share" },
        schedule: { label: "On a schedule, scan", icon: "event_repeat" },
        manual: { label: "Manual run only, scan", icon: "touch_app" }
    })

    readonly property var actionsMeta: ({
        move: { label: "Move to", icon: "drive_file_move", arg: "folder" },
        copy: { label: "Copy to", icon: "file_copy", arg: "folder" },
        rename: { label: "Rename as", icon: "edit", arg: "text" },
        tag: { label: "Add tag", icon: "sell", arg: "tag" },
        untag: { label: "Remove tag", icon: "label_off", arg: "tag" },
        compress: { label: "Compress to .zip", icon: "folder_zip", arg: "" },
        extract: { label: "Extract archive", icon: "unarchive", arg: "" },
        convert: { label: "Convert to format", icon: "transform", arg: "text" },
        shell: { label: "Run command", icon: "terminal", arg: "text" },
        notify: { label: "Send notification", icon: "notifications_active", arg: "text" },
        trash: { label: "Move to trash", icon: "delete", arg: "" }
    })

    readonly property var conditionFields: ({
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
                "appimage, deb, rpm, iso",
                "nsp, xci, rvz"
            ]
        },
        name: { label: "Name", icon: "text_fields", ops: ["contains", "starts with", "ends with", "does not contain", "matches glob"] },
        type: { label: "Type", icon: "category", ops: ["is", "is not"], choices: ["PDF", "Image", "Video", "Audio", "Document", "Archive", "Code", "Application", "Disk image", "Game ROM"] },
        size: { label: "Size", icon: "straighten", ops: ["larger than", "smaller than"], unit: "MB" },
        age: { label: "Modified", icon: "schedule", ops: ["newer than", "older than"], unit: "days" },
        date: { label: "Date", icon: "calendar_today", ops: ["before", "after", "on"], presets: [new Date().toISOString().slice(0, 10), "2026-01-01", "2025-01-01"] },
        tag: { label: "Tag", icon: "sell", ops: ["has", "does not have"], choices: ["Work", "Finance", "College", "Personal", "Travel", "Ideas", "Large"] }
    })

    readonly property int todayTotal: {
        let sum = 0;
        for (let i = 0; i < root.rulesList.length; i++)
            sum += Number(root.rulesList[i]?.runsToday || 0);
        return sum;
    }

    readonly property int activeCount: {
        let n = 0;
        for (let i = 0; i < root.rulesList.length; i++)
            if (root.rulesList[i]?.enabled) n++;
        return n;
    }

    function refreshPreview(): void {
        if (!root.selectedRule) {
            root.liveMatches = [];
            return;
        }
        const script = `${Directories.scriptPath}/filemanager/rules_engine.py`;
        const payload = JSON.stringify({
            rule: root.selectedRule,
            fileTags: root.store?.fileTags ?? {}
        });
        previewProc._buf = "";
        previewProc.command = [
            "python3", "-c",
            "import sys,subprocess; p=subprocess.run(['python3',sys.argv[1],'preview'],input=sys.argv[2],text=True,capture_output=True); sys.stdout.write(p.stdout)",
            script, payload
        ];
        previewProc.running = true;
    }

    function executeSelectedRule(): void {
        if (!root.selectedRule || root.runStep >= 0)
            return;
        root.store.savePrefs();
        root.runStep = 0;
        stepTimer.restart();
    }

    function openTemplatesMenu(anchorItem: Item): void {
        if (!root.menuHost || !anchorItem)
            return;
        const dl = FileUtils.trimFileProtocol(Directories.downloads);
        const pics = FileUtils.trimFileProtocol(Directories.pictures);
        const desk = FileUtils.trimFileProtocol(Directories.desktop);
        const docs = FileUtils.trimFileProtocol(Directories.documents);
        const templates = [
            {
                icon: "add",
                label: Translation.tr("Blank rule"),
                onClick: () => root.store.addRule({ name: Translation.tr("New rule"), event: "added", schedule: { freq: "daily", day: "Mon", time: "09:00" }, folder: dl, recursive: false, conds: [], actions: [{ id: "ac-1", kind: "notify", arg: "Rule matched" }], hue: "violet" })
            },
            {
                icon: "image",
                label: Translation.tr("Sort downloaded images → Pictures"),
                onClick: () => root.store.addRule({ name: Translation.tr("Images → Pictures"), event: "added", folder: dl, recursive: false, conds: [{ id: "cd-1", field: "type", op: "is", value: "Image" }], actions: [{ id: "ac-1", kind: "move", arg: pics }], hue: "tertiary" })
            },
            {
                icon: "description",
                label: Translation.tr("Sort PDFs & Docs → Documents"),
                onClick: () => root.store.addRule({ name: Translation.tr("PDFs & Docs → Documents"), event: "added", folder: dl, recursive: false, conds: [{ id: "cd-1", field: "type", op: "is", value: "Document" }], actions: [{ id: "ac-1", kind: "move", arg: docs }, { id: "ac-2", kind: "notify", arg: "Sorted document" }], hue: "amber" })
            },
            {
                icon: "screenshot_monitor",
                label: Translation.tr("Auto-delete old screenshots (>15d)"),
                onClick: () => root.store.addRule({ name: Translation.tr("Auto-delete old screenshots (>15d)"), event: "schedule", schedule: { freq: "daily", day: "Mon", time: "22:00" }, folder: pics + "/Screenshots", recursive: false, conds: [{ id: "cd-1", field: "type", op: "is", value: "Image" }, { id: "cd-2", field: "age", op: "older than", value: "15" }], actions: [{ id: "ac-1", kind: "trash", arg: "" }], hue: "rose" })
            },
            {
                icon: "delete_sweep",
                label: Translation.tr("Clean old installers (.AppImage/.deb/.iso)"),
                onClick: () => root.store.addRule({ name: Translation.tr("Clean old installers"), event: "schedule", schedule: { freq: "weekly", day: "Sun", time: "22:00" }, folder: dl, recursive: false, conds: [{ id: "cd-1", field: "ext", op: "is", value: "appimage, deb, rpm, iso, exe" }, { id: "cd-2", field: "age", op: "older than", value: "14" }], actions: [{ id: "ac-1", kind: "trash", arg: "" }], hue: "rose" })
            },
            {
                icon: "transform",
                label: Translation.tr("Convert PNGs to WebP"),
                onClick: () => root.store.addRule({ name: Translation.tr("PNG → WebP"), event: "manual", folder: dl, recursive: false, conds: [{ id: "cd-1", field: "ext", op: "is", value: "png" }], actions: [{ id: "ac-1", kind: "convert", arg: "webp" }], hue: "blue" })
            }
        ];
        root.menuHost.openAtItem(anchorItem, [templates], 290, "left");
    }

    function openFolderPickerMenu(anchorItem: Item, currentPath: string, onPick): void {
        if (!root.menuHost || !anchorItem)
            return;
        const home = FileUtils.trimFileProtocol(Directories.home);
        const places = [
            { label: "Downloads", icon: "download", path: FileUtils.trimFileProtocol(Directories.downloads) },
            { label: "Documents", icon: "description", path: FileUtils.trimFileProtocol(Directories.documents) },
            { label: "Pictures", icon: "image", path: FileUtils.trimFileProtocol(Directories.pictures) },
            { label: "Screenshots", icon: "screenshot_monitor", path: FileUtils.trimFileProtocol(Directories.pictures) + "/Screenshots" },
            { label: "Videos", icon: "movie", path: FileUtils.trimFileProtocol(Directories.videos) },
            { label: "Music", icon: "music_note", path: FileUtils.trimFileProtocol(Directories.music) },
            { label: "Desktop", icon: "desktop_windows", path: FileUtils.trimFileProtocol(Directories.desktop) },
            { label: "Projects", icon: "code_blocks", path: home + "/Projects" }
        ];
        const g1 = places.map(p => ({
            icon: p.icon,
            label: Translation.tr(p.label),
            checked: currentPath === p.path,
            onClick: () => onPick(p.path)
        }));
        const g2 = (FileManagerService.roots ?? [])
            .filter(r => r && r.mount && r.mount !== "/")
            .map(r => ({
                icon: String(r.icon || "hard_drive_2"),
                label: String(r.label || r.mount),
                checked: currentPath === r.mount,
                onClick: () => onPick(String(r.mount))
            }));
        const g3 = [
            {
                icon: "folder_open",
                label: Translation.tr("Choose custom folder…"),
                onClick: () => {
                    root.customFolderDraft = currentPath || home;
                    root._customFolderCb = onPick;
                    root.pickingCustomFolder = true;
                }
            }
        ];
        root.menuHost.openAtItem(anchorItem, g2.length > 0 ? [g1, g2, g3] : [g1, g3], 250, "left");
    }

    onSelectedRuleChanged: root.refreshPreview()
    Component.onCompleted: root.refreshPreview()

    Process {
        id: previewProc
        property string _buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { previewProc._buf += chunk; }
        }
        onExited: {
            let parsed = null;
            try { parsed = JSON.parse(previewProc._buf); } catch (e) {}
            previewProc._buf = "";
            root.liveMatches = (parsed && parsed.ok && Array.isArray(parsed.matches)) ? parsed.matches : [];
            root.liveMatchCount = (parsed && parsed.ok) ? Number(parsed.count || root.liveMatches.length) : 0;
        }
    }

    Process {
        id: runProc
        property string _buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { runProc._buf += chunk; }
        }
        onExited: {
            let parsed = null;
            try { parsed = JSON.parse(runProc._buf); } catch (e) {}
            runProc._buf = "";
            if (parsed && parsed.ok && parsed.rule) {
                root.store.patchRule(parsed.rule.id, {
                    runsToday: parsed.rule.runsToday,
                    total: parsed.rule.total,
                    last: parsed.rule.last,
                    history: parsed.rule.history
                });
                const n = Number(parsed.handled || 0);
                root.store.showToast(
                    n > 0
                        ? Translation.tr("Rule ran · %1 %2 handled").arg(n).arg(n === 1 ? Translation.tr("file") : Translation.tr("files"))
                        : Translation.tr("Rule ran · no matching files right now"),
                    "automation", "", null
                );
                root.refreshPreview();
            }
            root.runStep = -1;
        }
    }

    Timer {
        id: stepTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (root.runStep < 2) {
                root.runStep += 1;
                stepTimer.restart();
            } else if (root.selectedRule) {
                const script = `${Directories.scriptPath}/filemanager/rules_engine.py`;
                runProc._buf = "";
                runProc.command = ["python3", script, "run", String(root.selectedRule.id)];
                runProc.running = true;
            } else {
                root.runStep = -1;
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── Left Column: Rule List (320px, Rules.tsx:39-88) ─────────────
        Flickable {
            id: listFlick
            Layout.preferredWidth: 320
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: listCol.implicitHeight + 40
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            TouchpadScrollHandler { flickable: listFlick }

            ColumnLayout {
                id: listCol
                width: listFlick.width
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 16
                    Layout.topMargin: 24
                    spacing: 2

                    StyledText {
                        text: Translation.tr("AUTOMATION")
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCaption
                        color: FileManagerStyle.colSubtext
                    }

                    StyledText {
                        text: Translation.tr("Rules")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 38
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledText {
                        text: `${root.activeCount} ${Translation.tr("active")} · ${root.todayTotal} ${Translation.tr("runs today")}`
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }

                    // Modes & Routines bridge pill
                    RippleButton {
                        Layout.topMargin: 8
                        implicitHeight: 30
                        implicitWidth: modesPillRow.implicitWidth + 20
                        buttonRadius: 15
                        padding: 0
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: {
                            if (FileManagerService.iiShellRunning)
                                FileManagerService.callShellIpc(["modes", "open"]);
                            else
                                root.store.showToast(Translation.tr("Standalone mode — rules still run locally via rules_engine.py"), "auto_awesome", "", null);
                        }

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: modesPillRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "auto_awesome"; iconSize: 15; color: FileManagerStyle.colPrimary }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: FileManagerService.iiShellRunning
                                        ? Translation.tr("Synced with Modes & Routines")
                                        : Translation.tr("Standalone mode · local runner")
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }

                    // Primary "New rule ▾" button
                    RippleButton {
                        id: newRuleBtn
                        Layout.fillWidth: true
                        Layout.topMargin: 14
                        implicitHeight: 48
                        buttonRadius: 18
                        padding: 0
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        onClicked: root.openTemplatesMenu(newRuleBtn)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "add"; iconSize: 20; color: FileManagerStyle.colOnPrimary }
                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("New rule"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnPrimary }
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "keyboard_arrow_down"; iconSize: 18; color: FileManagerStyle.colOnPrimary }
                            }
                        }
                    }
                }

                // Rule cards
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    Layout.topMargin: 14
                    spacing: 8

                    Repeater {
                        model: root.rulesList

                        delegate: Rectangle {
                            id: ruleCard
                            required property var modelData
                            readonly property bool isSel: root.selectedRule && root.selectedRule.id === modelData.id
                            readonly property var hue: FileManagerStyle.hueTokens(String(modelData.hue || "violet"))

                            Layout.fillWidth: true
                            implicitHeight: rcCol.implicitHeight + 30
                            radius: Math.round(24 * Appearance.rounding.scale)
                            color: isSel ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceContainer
                            opacity: modelData.enabled ? 1.0 : 0.62

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.store.selectRule(String(ruleCard.modelData.id))
                            }

                            ColumnLayout {
                                id: rcCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 15
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    StyledText {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: String(ruleCard.modelData.name || Translation.tr("Rule"))
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesRound
                                        color: ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                    }

                                    StyledSwitch {
                                        z: 5
                                        checked: !!ruleCard.modelData.enabled
                                        onToggled: root.store.patchRule(String(ruleCard.modelData.id), { enabled: checked })
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    // Trigger icon badge
                                    Rectangle {
                                        width: 28
                                        height: 28
                                        radius: 14
                                        color: ruleCard.hue.container
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: String(root.eventsMeta[ruleCard.modelData.event]?.icon ?? "bolt")
                                            iconSize: 15
                                            color: ruleCard.hue.onContainer
                                        }
                                    }

                                    Repeater {
                                        model: (ruleCard.modelData.actions ?? []).slice(0, 3)
                                        delegate: Row {
                                            required property var modelData
                                            spacing: 4
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 10
                                                height: 2
                                                radius: 1
                                                color: ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                                opacity: 0.3
                                            }
                                            Rectangle {
                                                width: 28
                                                height: 28
                                                radius: 14
                                                color: Qt.alpha(ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface, 0.10)
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: String(root.actionsMeta[modelData.kind]?.icon ?? "play_arrow")
                                                    iconSize: 15
                                                    color: ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                                }
                                            }
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    StyledText {
                                        text: String(ruleCard.modelData.runsToday || 0)
                                        font.pixelSize: 22
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                    }

                                    StyledText {
                                        text: Translation.tr("today")
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        opacity: 0.7
                                        color: ruleCard.isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Right Column: Visual When → If → Then Flow Editor ───────────
        Flickable {
            id: editorFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: Math.max(height, editorCol.implicitHeight + 64)
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            TouchpadScrollHandler { flickable: editorFlick }

            M3EEmptyState {
                visible: !root.selectedRule
                anchors.centerIn: parent
                shape: MaterialShape.Shape.Clover4Leaf
                icon: "automation"
                title: Translation.tr("No automation rules yet")
                subtitle: Translation.tr("Create a rule to organize downloads, tag files, or tidy folders — synced automatically with Modes & Routines.")
                actionLabel: Translation.tr("New rule")
                actionIcon: "add"
                onActionTriggered: root.openTemplatesMenu(newRuleBtn)
            }

            ColumnLayout {
                id: editorCol
                visible: !!root.selectedRule
                width: Math.min(680, editorFlick.width - 48)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 24
                spacing: 0

                readonly property var r: root.selectedRule

                // Rule Title + Run now + Delete
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    TextInput {
                        Layout.fillWidth: true
                        text: String(editorCol.r?.name ?? "")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 30
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                        selectionColor: FileManagerStyle.colPrimaryContainer
                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                        clip: true
                        onEditingFinished: if (editorCol.r) root.store.patchRule(editorCol.r.id, { name: text.trim() || editorCol.r.name })
                    }

                    RippleButton {
                        implicitHeight: 44
                        implicitWidth: runBtnRow.implicitWidth + 32
                        buttonRadius: root.runStep >= 0 ? 14 : 22
                        padding: 0
                        enabled: root.runStep < 0
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        onClicked: root.executeSelectedRule()

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: runBtnRow
                                anchors.centerIn: parent
                                spacing: 8
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.runStep >= 0 ? "hourglass_top" : "play_arrow"; iconSize: 19; color: FileManagerStyle.colOnSecondaryContainer }
                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.runStep >= 0 ? Translation.tr("Running…") : Translation.tr("Run now"); font.pixelSize: 14; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 40
                        implicitHeight: 40
                        buttonRadius: 20
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: FileManagerStyle.colErrorContainer
                        onClicked: if (editorCol.r) root.store.deleteRule(editorCol.r.id)
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "delete"; iconSize: 20; color: FileManagerStyle.colOnSurfaceVariant }
                        StyledToolTip { text: Translation.tr("Delete rule") }
                    }
                }

                StyledText {
                    Layout.topMargin: 4
                    text: `${editorCol.r?.total ?? 0} ${Translation.tr("files handled")} · ${editorCol.r?.enabled ? Translation.tr("watching · Modes & Routines") : Translation.tr("paused")}`
                    font.pixelSize: 12
                    color: FileManagerStyle.colSubtext
                }

                // ── 1. WHEN block (tertiary-container) ──────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: 22
                    implicitHeight: whenCol.implicitHeight + 40
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colTertiaryContainer

                    ColumnLayout {
                        id: whenCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            MaterialShapeWrappedMaterialSymbol {
                                shape: root.runStep > 0 ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Clover4Leaf
                                text: root.runStep > 0 ? "check" : "bolt"
                                iconSize: 19
                                padding: 10
                                color: FileManagerStyle.colOnTertiaryContainer
                                colSymbol: FileManagerStyle.colTertiaryContainer
                            }
                            StyledText { text: Translation.tr("When"); font.family: FileManagerStyle.fontTitle; font.pixelSize: 22; font.weight: Font.Bold; color: FileManagerStyle.colOnTertiaryContainer }
                            Item { Layout.fillWidth: true }
                            StyledText { visible: root.runStep === 0; text: Translation.tr("RUNNING"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colOnTertiaryContainer }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 8

                            RippleButton {
                                id: evBtn
                                implicitHeight: 40
                                implicitWidth: Math.ceil(evRow.implicitWidth) + 28
                                width: implicitWidth
                                height: implicitHeight
                                buttonRadius: 20
                                padding: 0
                                colBackground: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.12)
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.20)
                                onClicked: {
                                    if (!root.menuHost || !editorCol.r)
                                        return;
                                    const keys = Object.keys(root.eventsMeta);
                                    const items = keys.map(k => ({
                                        icon: root.eventsMeta[k].icon,
                                        label: Translation.tr(root.eventsMeta[k].label),
                                        checked: k === editorCol.r.event,
                                        onClick: () => root.store.patchRule(editorCol.r.id, { event: k })
                                    }));
                                    root.menuHost.openAtItem(evBtn, [items], 280, "left");
                                }
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: evRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: String(root.eventsMeta[editorCol.r?.event]?.icon ?? "bolt"); iconSize: 18; color: FileManagerStyle.colOnTertiaryContainer }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr(String(root.eventsMeta[editorCol.r?.event]?.label ?? "A file is added to")); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnTertiaryContainer }
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 18; color: FileManagerStyle.colOnTertiaryContainer }
                                    }
                                }
                            }

                            RippleButton {
                                id: whenFolderBtn
                                implicitHeight: 40
                                implicitWidth: Math.ceil(wfRow.implicitWidth) + 28
                                width: implicitWidth
                                height: implicitHeight
                                buttonRadius: 20
                                padding: 0
                                colBackground: FileManagerStyle.colOnTertiaryContainer
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.9)
                                onClicked: root.openFolderPickerMenu(whenFolderBtn, String(editorCol.r?.folder ?? ""), p => {
                                    if (editorCol.r) {
                                        root.store.patchRule(editorCol.r.id, { folder: p });
                                        root.refreshPreview();
                                    }
                                })
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: wfRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "folder"; iconSize: 18; color: FileManagerStyle.colTertiaryContainer }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.store.locationLabel(String(editorCol.r?.folder ?? "")); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colTertiaryContainer }
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 18; color: FileManagerStyle.colTertiaryContainer }
                                    }
                                }
                            }

                            // Include subfolders toggle
                            RippleButton {
                                id: ruleRecBtn
                                readonly property bool isRec: !!editorCol.r?.recursive
                                implicitHeight: 40
                                implicitWidth: Math.ceil(rrRow.implicitWidth) + 24
                                width: implicitWidth
                                height: implicitHeight
                                buttonRadius: 20
                                padding: 0
                                colBackground: isRec ? FileManagerStyle.colOnTertiaryContainer : Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.12)
                                colBackgroundHover: isRec ? Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.9) : Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.2)
                                onClicked: {
                                    if (!editorCol.r) return;
                                    root.store.patchRule(editorCol.r.id, { recursive: !ruleRecBtn.isRec });
                                    root.refreshPreview();
                                }
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: rrRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "account_tree"; iconSize: 16; color: ruleRecBtn.isRec ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colOnTertiaryContainer }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Subfolders"); font.pixelSize: 12; font.weight: Font.Bold; color: ruleRecBtn.isRec ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colOnTertiaryContainer }
                                    }
                                }
                            }
                        }

                        // Custom Schedule controls (Frequency + Day + HH:MM) when event === "schedule"
                        Flow {
                            visible: String(editorCol.r?.event ?? "") === "schedule"
                            Layout.fillWidth: true
                            spacing: 8

                            readonly property var sched: editorCol.r?.schedule ?? ({ freq: "daily", day: "Mon", time: "09:00" })

                            RippleButton {
                                id: freqBtn
                                implicitHeight: 36
                                implicitWidth: Math.ceil(fqRow.implicitWidth) + 24
                                width: implicitWidth
                                height: implicitHeight
                                buttonRadius: 18
                                padding: 0
                                colBackground: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.14)
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.22)
                                onClicked: {
                                    if (!root.menuHost || !editorCol.r) return;
                                    const cur = editorCol.r.schedule ?? { freq: "daily", day: "Mon", time: "09:00" };
                                    const freqs = [
                                        { id: "hourly", label: Translation.tr("Every hour") },
                                        { id: "daily", label: Translation.tr("Every day") },
                                        { id: "weekly", label: Translation.tr("Every week") },
                                        { id: "monthly", label: Translation.tr("Every month") }
                                    ];
                                    root.menuHost.openAtItem(freqBtn, [freqs.map(f => ({
                                        icon: "event_repeat",
                                        label: f.label,
                                        checked: cur.freq === f.id,
                                        onClick: () => root.store.patchRule(editorCol.r.id, { schedule: Object.assign({}, cur, { freq: f.id }) })
                                    }))], 200, "left");
                                }
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: fqRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "schedule"; iconSize: 15; color: FileManagerStyle.colOnTertiaryContainer }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: {
                                                const f = String(editorCol.r?.schedule?.freq || "daily");
                                                return f === "hourly" ? Translation.tr("Every hour") : f === "weekly" ? Translation.tr("Every week") : f === "monthly" ? Translation.tr("Every month") : Translation.tr("Every day");
                                            }
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: FileManagerStyle.colOnTertiaryContainer
                                        }
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 16; color: FileManagerStyle.colOnTertiaryContainer }
                                    }
                                }
                            }

                            RippleButton {
                                id: dayBtn
                                visible: String(editorCol.r?.schedule?.freq || "daily") === "weekly"
                                implicitHeight: 36
                                implicitWidth: Math.ceil(dyRow.implicitWidth) + 24
                                width: implicitWidth
                                height: implicitHeight
                                buttonRadius: 18
                                padding: 0
                                colBackground: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.14)
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.22)
                                onClicked: {
                                    if (!root.menuHost || !editorCol.r) return;
                                    const cur = editorCol.r.schedule ?? { freq: "weekly", day: "Mon", time: "09:00" };
                                    const days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
                                    root.menuHost.openAtItem(dayBtn, [days.map(d => ({
                                        icon: "calendar_today",
                                        label: d,
                                        checked: cur.day === d,
                                        onClick: () => root.store.patchRule(editorCol.r.id, { schedule: Object.assign({}, cur, { day: d }) })
                                    }))], 150, "left");
                                }
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: dyRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: String(editorCol.r?.schedule?.day || "Mon"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnTertiaryContainer }
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 16; color: FileManagerStyle.colOnTertiaryContainer }
                                    }
                                }
                            }

                            Rectangle {
                                visible: String(editorCol.r?.schedule?.freq || "daily") !== "hourly"
                                implicitHeight: 36
                                implicitWidth: 92
                                radius: 18
                                color: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.14)

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("at"); font.pixelSize: 12; color: FileManagerStyle.colOnTertiaryContainer; opacity: 0.75 }
                                    TextInput {
                                        width: 48
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(editorCol.r?.schedule?.time || "09:00")
                                        font.family: FileManagerStyle.fontMain
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colOnTertiaryContainer
                                        horizontalAlignment: Text.AlignHCenter
                                        onEditingFinished: {
                                            if (!editorCol.r) return;
                                            const cur = editorCol.r.schedule ?? { freq: "daily", day: "Mon", time: "09:00" };
                                            root.store.patchRule(editorCol.r.id, { schedule: Object.assign({}, cur, { time: text.trim() || "09:00" }) });
                                        }
                                    }
                                }
                            }
                        }

                        // Inline custom folder path input (used by both When & Then folder pickers)
                        Rectangle {
                            visible: root.pickingCustomFolder
                            Layout.fillWidth: true
                            implicitHeight: 42
                            radius: 16
                            color: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 6
                                spacing: 8

                                MaterialSymbol { text: "folder_open"; iconSize: 16; color: FileManagerStyle.colOnTertiaryContainer }
                                TextInput {
                                    Layout.fillWidth: true
                                    text: root.customFolderDraft
                                    onTextChanged: root.customFolderDraft = text
                                    font.family: FileManagerStyle.fontMain
                                    font.pixelSize: 13
                                    color: FileManagerStyle.colOnTertiaryContainer
                                    clip: true
                                    Keys.onReturnPressed: {
                                        if (root._customFolderCb && root.customFolderDraft.trim().length > 0)
                                            root._customFolderCb(root.customFolderDraft.trim());
                                        root.pickingCustomFolder = false;
                                    }
                                    Keys.onEscapePressed: root.pickingCustomFolder = false
                                }
                                RippleButton {
                                    implicitHeight: 30
                                    implicitWidth: 64
                                    buttonRadius: 15
                                    colBackground: FileManagerStyle.colOnTertiaryContainer
                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.85)
                                    onClicked: {
                                        if (root._customFolderCb && root.customFolderDraft.trim().length > 0)
                                            root._customFolderCb(root.customFolderDraft.trim());
                                        root.pickingCustomFolder = false;
                                    }
                                    contentItem: Item {
                                        anchors.fill: parent
                                        StyledText { anchors.centerIn: parent; text: Translation.tr("Apply"); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colTertiaryContainer }
                                    }
                                }
                                RippleButton {
                                    implicitHeight: 30
                                    implicitWidth: 30
                                    buttonRadius: 15
                                    colBackground: "transparent"
                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.16)
                                    onClicked: root.pickingCustomFolder = false
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 15; color: FileManagerStyle.colOnTertiaryContainer }
                                }
                            }
                        }
                    }
                }

                // Connector line
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 26
                    Rectangle { x: 38; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 3; radius: 2; color: Qt.alpha(FileManagerStyle.colOnSurface, 0.15) }
                }

                // ── 2. IF block (secondary-container + M3EConditionList) ─
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: ifCol.implicitHeight + 40
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colSecondaryContainer

                    ColumnLayout {
                        id: ifCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            MaterialShapeWrappedMaterialSymbol {
                                shape: root.runStep > 1 ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie6Sided
                                text: root.runStep > 1 ? "check" : "filter_alt"
                                iconSize: 19
                                padding: 10
                                color: FileManagerStyle.colOnSecondaryContainer
                                colSymbol: FileManagerStyle.colSecondaryContainer
                            }
                            StyledText { text: Translation.tr("If"); font.family: FileManagerStyle.fontTitle; font.pixelSize: 22; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 28
                                implicitWidth: matchLbl.implicitWidth + 20
                                radius: 14
                                color: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.12)
                                StyledText {
                                    id: matchLbl
                                    anchors.centerIn: parent
                                    text: `${root.liveMatchCount} ${root.liveMatchCount === 1 ? Translation.tr("file matches") : Translation.tr("files match")} ${Translation.tr("now")}`
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSecondaryContainer
                                }
                            }
                        }

                        StyledText {
                            visible: (editorCol.r?.conds ?? []).length === 0
                            text: Translation.tr("No conditions — every file in this folder triggers the rule.")
                            font.pixelSize: 13
                            color: FileManagerStyle.colOnSecondaryContainer
                            opacity: 0.78
                        }

                        M3EConditionList {
                            Layout.fillWidth: true
                            conds: editorCol.r?.conds ?? []
                            menuHost: root.menuHost
                            fieldsMeta: root.conditionFields
                            tone: "secondary"
                            onEdited: nextConds => {
                                if (!editorCol.r)
                                    return;
                                root.store.patchRule(editorCol.r.id, { conds: nextConds });
                                root.refreshPreview();
                            }
                        }

                        Flow {
                            visible: root.liveMatches.length > 0
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: root.liveMatches.slice(0, 4)
                                delegate: Rectangle {
                                    required property var modelData
                                    implicitHeight: 26
                                    implicitWidth: mTxt.implicitWidth + 18
                                    radius: 13
                                    color: FileManagerStyle.colSecondary
                                    StyledText {
                                        id: mTxt
                                        anchors.centerIn: parent
                                        text: String(modelData.name || "")
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colOnSecondary
                                    }
                                }
                            }
                        }
                    }
                }

                // Connector line
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 26
                    Rectangle { x: 38; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 3; radius: 2; color: Qt.alpha(FileManagerStyle.colOnSurface, 0.15) }
                }

                // ── 3. THEN block (primary-container) ───────────────────
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: thenCol.implicitHeight + 40
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colPrimaryContainer

                    ColumnLayout {
                        id: thenCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            MaterialShapeWrappedMaterialSymbol {
                                shape: MaterialShape.Shape.Sunny
                                text: "play_arrow"
                                iconSize: 19
                                padding: 10
                                color: FileManagerStyle.colOnPrimaryContainer
                                colSymbol: FileManagerStyle.colPrimaryContainer
                            }
                            StyledText { text: Translation.tr("Then"); font.family: FileManagerStyle.fontTitle; font.pixelSize: 22; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimaryContainer }
                            Item { Layout.fillWidth: true }
                            StyledText { visible: root.runStep === 2; text: Translation.tr("RUNNING"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colOnPrimaryContainer }
                        }

                        Repeater {
                            model: editorCol.r?.actions ?? []

                            delegate: Rectangle {
                                id: actRowRect
                                required property var modelData
                                required property int index
                                readonly property var meta: root.actionsMeta[modelData.kind] ?? { label: "Notify", icon: "notifications_active", arg: "" }

                                Layout.fillWidth: true
                                implicitHeight: 48
                                radius: 18
                                color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.08)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Rectangle {
                                        width: 36
                                        height: 36
                                        radius: 18
                                        color: FileManagerStyle.colOnPrimaryContainer
                                        StyledText {
                                            anchors.centerIn: parent
                                            text: String(actRowRect.index + 1)
                                            font.pixelSize: 18
                                            font.weight: Font.Bold
                                            font.variableAxes: FileManagerStyle.axesDigits
                                            color: FileManagerStyle.colPrimaryContainer
                                        }
                                    }

                                    RippleButton {
                                        id: kindPickBtn
                                        implicitHeight: 36
                                        implicitWidth: Math.ceil(kpRow.implicitWidth) + 20
                                        width: implicitWidth
                                        height: implicitHeight
                                        buttonRadius: 18
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.12)
                                        onClicked: {
                                            if (!root.menuHost || !editorCol.r)
                                                return;
                                            const items = Object.keys(root.actionsMeta).map(k => ({
                                                icon: root.actionsMeta[k].icon,
                                                label: Translation.tr(root.actionsMeta[k].label),
                                                checked: k === actRowRect.modelData.kind,
                                                onClick: () => {
                                                    const arr = (editorCol.r.actions ?? []).slice();
                                                    arr[actRowRect.index] = Object.assign({}, arr[actRowRect.index], { kind: k, arg: "" });
                                                    root.store.patchRule(editorCol.r.id, { actions: arr });
                                                }
                                            }));
                                            root.menuHost.openAtItem(kindPickBtn, [items], 240, "left");
                                        }
                                        contentItem: Item {
                                            anchors.fill: parent
                                            Row {
                                                id: kpRow
                                                anchors.centerIn: parent
                                                spacing: 5
                                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: actRowRect.meta.icon; iconSize: 18; color: FileManagerStyle.colOnPrimaryContainer }
                                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr(actRowRect.meta.label); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimaryContainer }
                                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 16; color: FileManagerStyle.colOnPrimaryContainer }
                                            }
                                        }
                                    }

                                    // Optional argument button
                                    RippleButton {
                                        id: argBtn
                                        visible: String(actRowRect.meta.arg || "").length > 0
                                        implicitHeight: 34
                                        implicitWidth: Math.ceil(argRow.implicitWidth) + 22
                                        width: implicitWidth
                                        height: implicitHeight
                                        buttonRadius: 17
                                        padding: 0
                                        colBackground: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.12)
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.18)
                                        onClicked: {
                                            if (!root.menuHost || !editorCol.r)
                                                return;
                                            const argType = String(actRowRect.meta.arg || "");
                                            const setArg = v => {
                                                const arr = (editorCol.r.actions ?? []).slice();
                                                arr[actRowRect.index] = Object.assign({}, arr[actRowRect.index], { arg: v });
                                                root.store.patchRule(editorCol.r.id, { actions: arr });
                                            };
                                            if (argType === "folder") {
                                                root.openFolderPickerMenu(argBtn, String(actRowRect.modelData.arg || ""), setArg);
                                            } else if (argType === "tag") {
                                                const tags = ["Work", "Finance", "College", "Personal", "Travel", "Ideas"];
                                                root.menuHost.openAtItem(argBtn, [tags.map(t => ({ icon: "sell", label: t, checked: t === actRowRect.modelData.arg, onClick: () => setArg(t) }))], 200, "left");
                                            } else if (argType === "device") {
                                                const devs = ["This PC", "Phone"];
                                                root.menuHost.openAtItem(argBtn, [devs.map(t => ({ icon: t === "Phone" ? "smartphone" : "computer", label: t, checked: t === actRowRect.modelData.arg, onClick: () => setArg(t) }))], 200, "left");
                                            } else if (argType === "text") {
                                                const pats = ["{date} {name}", "{name}", "Archive {date} {name}"];
                                                root.menuHost.openAtItem(argBtn, [pats.map(t => ({ icon: "edit", label: t, checked: t === actRowRect.modelData.arg, onClick: () => setArg(t) }))], 220, "left");
                                            }
                                        }
                                        contentItem: Item {
                                            anchors.fill: parent
                                            Row {
                                                id: argRow
                                                anchors.centerIn: parent
                                                spacing: 4
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: {
                                                        const a = String(actRowRect.modelData.arg || "");
                                                        if (!a) return Translation.tr("Pick…");
                                                        return actRowRect.meta.arg === "folder" ? root.store.locationLabel(a) : a;
                                                    }
                                                    font.pixelSize: 13
                                                    font.weight: Font.Bold
                                                    color: FileManagerStyle.colOnPrimaryContainer
                                                }
                                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_drop_down"; iconSize: 16; color: FileManagerStyle.colOnPrimaryContainer }
                                            }
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    RippleButton {
                                        implicitWidth: 32
                                        implicitHeight: 32
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.14)
                                        onClicked: {
                                            if (!editorCol.r)
                                                return;
                                            const arr = (editorCol.r.actions ?? []).slice();
                                            arr.splice(actRowRect.index, 1);
                                            root.store.patchRule(editorCol.r.id, { actions: arr });
                                        }
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16; color: FileManagerStyle.colOnPrimaryContainer }
                                    }
                                }
                            }
                        }

                        // Dashed "+ Add step" button
                        Item {
                            id: addStepSlot
                            Layout.fillWidth: true
                            implicitHeight: 40

                            DashedBorder {
                                anchors.fill: parent
                                radius: 18
                                borderWidth: 1
                                color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.45)
                            }

                            RippleButton {
                                anchors.fill: parent
                                buttonRadius: 18
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.10)
                                onClicked: {
                                    if (!root.menuHost || !editorCol.r)
                                        return;
                                    const items = Object.keys(root.actionsMeta).map(k => ({
                                        icon: root.actionsMeta[k].icon,
                                        label: Translation.tr(root.actionsMeta[k].label),
                                        onClick: () => {
                                            const arr = (editorCol.r.actions ?? []).concat([{ id: "ac-" + Date.now(), kind: k, arg: "" }]);
                                            root.store.patchRule(editorCol.r.id, { actions: arr });
                                        }
                                    }));
                                    root.menuHost.openAtItem(addStepSlot, [items], 240, "left");
                                }
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "add"; iconSize: 18; color: FileManagerStyle.colOnPrimaryContainer }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Add step"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimaryContainer }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

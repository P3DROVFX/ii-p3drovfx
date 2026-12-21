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
 * Phase 8D — Utility bento blocks, mapped 1:1 to Home.tsx:
 *  12. Quick      — 6 tiles (4 when the block is narrower than the @2xl 672px container).
 *  13. Cloud      — real rclone/GVFS cloud state with real pause/resume or setup prompt.
 *  14. Tags       — real per-tag file counts, navigation to a real tag view, New tag action.
 *  15. Clipboard  — notched amber ticket reflecting the real internal file clipboard.
 *  16. TrashCard  — real trash count/size with a real Empty action.
 *
 * Every block is created by a Loader in HomeView and destroyed with it (0 RAM on leave).
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0
    property string blockId: "quick"
    property var utility: null

    readonly property var caps: root.utility?.capabilities ?? ({})

    readonly property var tagCatalog: [
        { name: "Work", hue: "blue" },
        { name: "Finance", hue: "amber" },
        { name: "College", hue: "violet" },
        { name: "Personal", hue: "rose" },
        { name: "Travel", hue: "tertiary" },
        { name: "Ideas", hue: "primary" }
    ]

    function toast(text: string, icon: string): void {
        root.store.showToast(text, icon, "", null);
    }

    function refreshUtility(): void {
        FileManagerService.loadUtilityInfo(JSON.stringify(root.store?.fileTags ?? {}));
    }

    function runQuickAction(key: string): void {
        switch (key) {
        case "scan":
            if (root.caps["simple-scan"]) {
                FileManagerService.launchScanner(ok => {
                    if (!ok.ok)
                        root.toast(String(ok.error ?? Translation.tr("Could not open scanner")), "error");
                });
            } else {
                root.toast(Translation.tr("No scanner is configured"), "document_scanner");
            }
            break;
        case "server":
            FileManagerService.openServerDialog(res => {
                root.toast(res.ok
                    ? Translation.tr("Opened network connection dialog")
                    : Translation.tr("No network connection dialog is available"),
                    res.ok ? "lan" : "error");
            });
            break;
        case "extract":
            root.store.navigate(root.store.homePath + "/Downloads", root.paneIndex);
            break;
        case "phone":
            FileManagerService.loadPhoneOnly(res => {
                const phone = res?.phone ?? {};
                root.toast(phone.connected
                    ? Translation.tr("Select files to send to %1").arg(String(phone.deviceName ?? Translation.tr("your phone")))
                    : Translation.tr("No phone is connected"),
                    phone.connected ? "send_to_mobile" : "phone_mobile");
            });
            break;
        case "terminal":
            FileManagerService.openInTerminal(root.store.homePath);
            break;
        case "backup": {
            const roots = FileManagerService.roots ?? [];
            let dest = "";
            for (let i = 0; i < roots.length; i++) {
                if (roots[i].type === "external" && roots[i].removable) {
                    dest = String(roots[i].mount ?? "");
                    break;
                }
            }
            if (!dest) {
                root.toast(Translation.tr("No backup drive is connected"), "usb_off");
                break;
            }
            const paths = (root.store.starredPaths ?? []).slice();
            const repos = (root.store.trackedRepos ?? []).slice();
            for (let i = 0; i < repos.length; i++)
                paths.push(repos[i]);
            if (paths.length === 0) {
                root.toast(Translation.tr("Star files or track a project to back it up"), "backup");
                break;
            }
            TransferService.enqueue(paths, dest, "copy");
            break;
        }
        }
    }

    Loader {
        anchors.fill: parent
        sourceComponent: {
            if (root.blockId === "quick") return compQuick;
            if (root.blockId === "cloud") return compCloud;
            if (root.blockId === "tags") return compTags;
            if (root.blockId === "clipboard") return compClipboard;
            return compTrash;
        }
    }

    // ── 12. Quick — flex-1 tiles, last two only at >= 672px (@2xl) ──────
    Component {
        id: compQuick

        Item {
            id: card
            readonly property int visibleCount: width >= 672 ? 6 : 4
            readonly property var actions: [
                { key: "scan", label: Translation.tr("Scan"), icon: "document_scanner", hue: "blue" },
                { key: "server", label: Translation.tr("Connect server"), icon: "lan", hue: "violet" },
                { key: "extract", label: Translation.tr("Extract .zip"), icon: "folder_zip", hue: "amber" },
                { key: "phone", label: Translation.tr("Send to phone"), icon: "send_to_mobile", hue: "tertiary" },
                { key: "terminal", label: Translation.tr("Terminal"), icon: "terminal", hue: "secondary" },
                { key: "backup", label: Translation.tr("Back up"), icon: "backup", hue: "rose" }
            ]

            Row {
                anchors.fill: parent
                spacing: 8

                Repeater {
                    model: card.actions

                    delegate: RippleButton {
                        id: tile
                        required property var modelData
                        required property int index
                        visible: index < card.visibleCount
                        width: visible
                            ? (card.width - 8 * (card.visibleCount - 1)) / card.visibleCount
                            : 0
                        height: parent.height
                        buttonRadius: hovered ? 40 : 24
                        padding: 0
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: root.runQuickAction(String(tile.modelData.key))

                        Behavior on buttonRadius {
                            enabled: !FileManagerStyle.reducedMotion
                            NumberAnimation {
                                duration: 450
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: FileManagerStyle.motionDefault.bezierCurve
                            }
                        }

                        contentItem: Item {
                            id: tileContent
                            anchors.fill: parent
                            anchors.margins: 16

                            readonly property var hue: FileManagerStyle.hueTokens(String(tile.modelData.hue ?? "primary"))

                            Item {
                                anchors.top: parent.top
                                width: 44
                                height: 44

                                Rectangle {
                                    id: iconBox
                                    anchors.fill: parent
                                    radius: tile.hovered ? 14 : 22
                                    color: tileContent.hue.container

                                    Behavior on radius {
                                        enabled: !FileManagerStyle.reducedMotion
                                        NumberAnimation { duration: 500 }
                                    }
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: String(tile.modelData.icon ?? "")
                                    iconSize: 22
                                    color: tileContent.hue.onContainer
                                }
                            }

                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                text: String(tile.modelData.label ?? "")
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 13. Cloud — the shell's Google Drive backup service (rclone via scripts/gdrive) ──
    // The standalone app never imports services/ from the shell: it reads the
    // service's last state through its IPC "status()" and the read-only Config
    // snapshot, and every button opens Settings at Google Drive Backup.
    Component {
        id: compCloud

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colBlueContainer
            clip: true

            readonly property var status: FileManagerService.googleDriveStatus ?? ({})
            readonly property var options: Config.options?.googleDrive ?? ({})
            readonly property bool available: status.configured === true || options.enabled === true
            readonly property bool syncing: status.syncing === true
            readonly property bool enabled: !!options.enabled
            readonly property real progress: Math.max(0, Math.min(1, Number(status.progress ?? 0)))
            readonly property string folder: String(status.folder ?? "")
            readonly property real backupMb: Number(options.driveBackupUsageMb ?? 0)
            readonly property real usedMb: Number(options.totalDriveUsageMb ?? 0)
            readonly property real quotaMb: Number(options.driveQuotaMb ?? 0)
            readonly property real lastSyncMs: Date.parse(String(options.lastSyncTime ?? ""))
            readonly property string subtitleText: {
                if (!card.available)
                    return Translation.tr("Manage in Settings");
                if (card.syncing)
                    return Translation.tr("%1% · %2").arg(Math.round(card.progress * 100))
                        .arg(card.folder.length > 0 ? card.folder : "rclone");
                if (!card.enabled)
                    return Translation.tr("changes stay on this PC only");
                if (isFinite(card.lastSyncMs) && card.lastSyncMs > 0)
                    return Translation.tr("synced %1 · %2 backed up").arg(Fmt.fmtAgo(card.lastSyncMs))
                        .arg(Fmt.fmtSize(card.backupMb * 1048576, 1));
                return Translation.tr("synced · %1 of %2")
                    .arg(Fmt.fmtSize(card.usedMb * 1048576, 1))
                    .arg(Fmt.fmtSize(card.quotaMb * 1048576, 0));
            }

            function manage(): void {
                if (!FileManagerService.openGoogleDriveSettings()) {
                    root.toast(Translation.tr("Start the ii shell to open Google Drive backup settings"), "cloud_off");
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 12

                RippleButton {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: "transparent" // hover is scale-only, no tint
                    visualScale: hovered ? 1.02 : 1.0
                    Behavior on visualScale {
                        enabled: !FileManagerStyle.reducedMotion
                        NumberAnimation { duration: 150 }
                    }
                    onClicked: card.manage()

                    contentItem: Item {
                        anchors.fill: parent

                        ColumnLayout {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Row {
                                spacing: 6
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: card.syncing ? "cloud_sync" : (card.available ? "cloud_done" : "cloud_off")
                                    iconSize: 16
                                    color: FileManagerStyle.colOnBlueContainer
                                    opacity: 0.8
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Google Drive Backup")
                                    elide: Text.ElideRight
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnBlueContainer
                                    opacity: 0.8
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.topMargin: 2
                                text: !card.available
                                    ? Translation.tr("Set up backup")
                                    : (card.syncing
                                        ? Translation.tr("Syncing…")
                                        : (card.enabled ? Translation.tr("All caught up.") : Translation.tr("Paused.")))
                                elide: Text.ElideRight
                                font.family: FileManagerStyle.fontTitle
                                font.pixelSize: card.width >= 384 ? 30 : 24
                                font.weight: Font.DemiBold
                                font.variableAxes: FileManagerStyle.axesDisplay
                                color: FileManagerStyle.colOnBlueContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: card.subtitleText
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                color: FileManagerStyle.colOnBlueContainer
                                opacity: 0.8
                            }
                        }
                    }
                }

                StyledSwitch {
                    visible: card.available
                    Layout.alignment: Qt.AlignVCenter
                    checked: card.enabled
                    activeColor: FileManagerStyle.colBlue
                    activeThumbColor: FileManagerStyle.colOnBlue
                    inactiveColor: FileManagerStyle.colSurfaceHighest
                    inactiveThumbColor: FileManagerStyle.colOutline
                    StyledToolTip { text: Translation.tr("Manage in Settings") }
                    onToggled: {
                        // Never fake a config change: restore the real state and
                        // take the user straight to the backup settings page.
                        checked = Qt.binding(() => card.enabled);
                        card.manage();
                    }
                }

                RippleButton {
                    visible: !card.available
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 36
                    implicitWidth: setUpRow.implicitWidth + 24
                    buttonRadius: 18
                    padding: 0
                    colBackground: Qt.alpha(FileManagerStyle.colOnBlueContainer, 0.14)
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnBlueContainer, 0.24)
                    onClicked: card.manage()
                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: setUpRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "settings"; iconSize: 17; color: FileManagerStyle.colOnBlueContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Set up"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnBlueContainer }
                        }
                    }
                }
            }
        }
    }

    // ── 14. Tags — real counts, real tag view, real tag creation ───────
    Component {
        id: compTags

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            property bool adding: false
            readonly property var counts: root.utility?.tagCounts ?? ({})
            readonly property int total: {
                let n = 0;
                for (let i = 0; i < root.tagCatalog.length; i++)
                    n += Number(counts[root.tagCatalog[i].name] ?? 0);
                return n;
            }

            function commitTag(): void {
                const name = tagInput.text.trim();
                const sel = root.store.activePane?.sel ?? [];
                if (name.length === 0 || sel.length === 0) {
                    root.toast(Translation.tr("Select files first, then name the tag"), "new_label");
                    card.adding = false;
                    return;
                }
                for (let i = 0; i < sel.length; i++)
                    root.store.addTag(String(sel[i]), name);
                root.toast(Translation.tr("Tagged %1 %2 as %3")
                    .arg(sel.length).arg(sel.length === 1 ? Translation.tr("file") : Translation.tr("files")).arg(name), "sell");
                tagInput.text = "";
                card.adding = false;
                root.refreshUtility();
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true

                    StyledText {
                        text: Translation.tr("Tags")
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesRound
                        color: FileManagerStyle.colOnSurface
                    }
                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: Translation.tr("%1 files").arg(card.total)
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.tagCatalog

                        delegate: M3EChip {
                            required property var modelData
                            label: String(modelData.name)
                            dotColor: FileManagerStyle.hueTokens(String(modelData.hue)).accent
                            trailingCount: String(Number(card.counts[modelData.name] ?? 0))
                            onClicked: root.store.navigate("tag:" + modelData.name, root.paneIndex)
                        }
                    }

                    M3EChip {
                        visible: !card.adding
                        symbol: "add"
                        label: Translation.tr("New")
                        onClicked: {
                            card.adding = true;
                            tagInput.forceActiveFocus();
                        }
                    }

                    Rectangle {
                        visible: card.adding
                        width: 180
                        height: 32
                        radius: 16
                        color: FileManagerStyle.colSurfaceHighest

                        StyledTextInput {
                            id: tagInput
                            anchors.fill: parent
                            anchors.margins: 8
                            font.pixelSize: 12
                            color: FileManagerStyle.colOnSurface
                            onAccepted: card.commitTag()
                            Keys.onEscapePressed: {
                                card.adding = false;
                                tagInput.text = "";
                            }
                        }
                        StyledText {
                            anchors.left: tagInput.left
                            anchors.verticalCenter: tagInput.verticalCenter
                            visible: tagInput.text.length === 0
                            text: Translation.tr("Tag name")
                            font.pixelSize: 12
                            color: FileManagerStyle.colSubtext
                        }
                    }
                }
            }
        }
    }

    // ── 15. Clipboard — notched amber ticket ────────────────────────────
    Component {
        id: compClipboard

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colAmberContainer
            clip: true

            readonly property var clipState: root.store.clip
            readonly property var paths: Array.isArray(clipState?.paths) ? clipState.paths : []
            readonly property string clipLabel: paths.length === 0
                ? Translation.tr("Nothing copied yet")
                : (paths.length === 1 ? String(paths[0]).split("/").pop() : Translation.tr("%1 items").arg(paths.length))

            // Radial-gradient notches from Home.tsx: two half circles cut from the sides.
            Rectangle {
                x: -13
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 13
                color: FileManagerStyle.colSurfaceLow
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: -13
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 13
                color: FileManagerStyle.colSurfaceLow
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Row {
                        spacing: 6
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.clipState?.op === "cut" ? "content_cut" : "content_paste"
                            iconSize: 16
                            color: FileManagerStyle.colOnAmberContainer
                            opacity: 0.8
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Clipboard")
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnAmberContainer
                            opacity: 0.8
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        text: card.clipLabel
                        elide: Text.ElideRight
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesRound
                        color: FileManagerStyle.colOnAmberContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: paths.length === 0
                            ? Translation.tr("Press Ctrl+C on any file")
                            : (card.clipState?.op === "cut"
                                ? Translation.tr("Cut · paste to move")
                                : Translation.tr("Copied · ready to paste"))
                        elide: Text.ElideRight
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnAmberContainer
                        opacity: 0.75
                    }
                }

                Item {
                    Layout.preferredWidth: 2
                    Layout.fillHeight: true
                    Layout.maximumHeight: parent.height * 0.7
                    Layout.alignment: Qt.AlignVCenter

                    DashedBorder {
                        anchors.fill: parent
                        radius: 1
                        borderWidth: 2
                        dashLength: 3
                        gapLength: 3
                        color: Qt.alpha(FileManagerStyle.colOnAmberContainer, 0.3)
                    }
                }

                RippleButton {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 44
                    implicitHeight: 44
                    buttonRadius: 22
                    padding: 0
                    colBackground: Qt.alpha(FileManagerStyle.colOnAmberContainer, 0.12)
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnAmberContainer, 0.22)
                    onClicked: {
                        if (paths.length > 0)
                            root.store.clearClip();
                        else
                            root.store.navigate(root.store.homePath + "/Downloads", root.paneIndex);
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: paths.length > 0 ? "backspace" : "keyboard_command_key"
                        iconSize: 20
                        color: FileManagerStyle.colOnAmberContainer
                    }
                }
            }
        }
    }

    // ── 16. TrashCard — real count, size and empty action ───────────────
    Component {
        id: compTrash

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            property int count: 0
            property bool confirming: false
            readonly property real sizeBytes: Number(root.utility?.trashBytes ?? 0)
            // S cards beside the always-open sidebar: shrink digits and make the
            // destructive action icon-only so it can never overlap the labels.
            readonly property bool compact: card.width < 440

            function refreshCount(): void {
                FileManagerService.loadTrash(res => {
                    card.count = (res && res.ok && Array.isArray(res.items)) ? res.items.length : 0;
                });
            }

            Component.onCompleted: card.refreshCount()
            Connections {
                target: FileManagerService
                function onDirectoryMutated(dirPath: string) {
                    if (dirPath === "trash")
                        card.refreshCount();
                }
            }
            Timer {
                id: confirmTimer
                interval: 4000
                repeat: false
                onTriggered: card.confirming = false
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: card.compact ? 10 : 16

                RippleButton {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0 // allow shrinking instead of overlapping the Empty pill
                    Layout.fillHeight: true
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: "transparent" // hover is scale-only, no tint
                    visualScale: hovered ? 1.02 : 1.0
                    Behavior on visualScale {
                        enabled: !FileManagerStyle.reducedMotion
                        NumberAnimation { duration: 150 }
                    }
                    onClicked: root.store.navigate("trash", root.paneIndex)

                    contentItem: Item {
                        anchors.fill: parent

                        RowLayout {
                            anchors.fill: parent
                            spacing: card.compact ? 8 : 16

                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                text: String(card.count)
                                font.family: FileManagerStyle.fontDigits
                                font.pixelSize: card.compact ? 40 : 56
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesDigits
                                color: FileManagerStyle.colOnSurfaceVariant
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    elide: Text.ElideRight
                                    text: Translation.tr("In the trash")
                                    font.pixelSize: card.compact ? 13 : 15
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    elide: Text.ElideRight
                                    text: Translation.tr("%1 · clears in 30 days").arg(Fmt.fmtSize(card.sizeBytes))
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }
                    }
                }

                RippleButton {
                    visible: card.count > 0
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 40
                    implicitWidth: card.compact ? 40 : (emptyRow.implicitWidth + 32)
                    buttonRadius: 20
                    padding: 0
                    colBackground: FileManagerStyle.colErrorContainer
                    colBackgroundHover: FileManagerStyle.colError
                    StyledToolTip { text: Translation.tr("Empty trash") }
                    onClicked: {
                        if (!card.confirming) {
                            card.confirming = true;
                            confirmTimer.restart();
                        } else {
                            card.confirming = false;
                            confirmTimer.stop();
                            FileManagerService.emptyTrash(res => {
                                if (res && res.ok) {
                                    FileManagerService.directoryMutated("trash");
                                    root.toast(Translation.tr("Trash emptied"), "delete_forever");
                                    root.refreshUtility();
                                } else {
                                    root.toast(String(res?.error ?? Translation.tr("Could not empty trash")), "error");
                                }
                            });
                        }
                    }
                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: emptyRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "delete_forever"
                                iconSize: 18
                                color: FileManagerStyle.colOnErrorContainer
                            }
                            StyledText {
                                visible: !card.compact
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.confirming ? Translation.tr("Confirm") : Translation.tr("Empty")
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnErrorContainer
                            }
                        }
                    }
                }
            }
        }
    }
}

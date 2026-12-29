import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components
import "UtilityFiles.js" as UtilityFiles

/**
 * Interactive Drop Shelf hub with three Material 3 Expressive tabs when a phone
 * is connected:
 *  0. Shelf       — dropped files, phone recents, and drag/drop send chips
 *  1. Phone files — inline browser for the phone's mounted storage (drag, copy PNG, pin)
 *  2. Clipboard   — phone clipboard history (images & text) + PC recent clipboard
 */
ColumnLayout {
    id: panel

    property var host: null
    readonly property var tile: panel.host?.tile ?? null
    readonly property var items: panel.tile?.items ?? []
    readonly property var entries: FileShelf.entries
    readonly property bool removeAfterDrag: Config.options?.dock?.utilities?.shelf?.removeAfterDrag ?? false

    // 0 = Shelf, 1 = Phone files, 2 = Clipboard
    property int activeTab: 0
    property string copiedKey: ""
    property string pinnedKey: ""

    spacing: 8

    Timer {
        id: copiedResetTimer
        interval: 1200
        onTriggered: panel.copiedKey = ""
    }

    Timer {
        id: pinnedResetTimer
        interval: 1200
        onTriggered: panel.pinnedKey = ""
    }

    function flashCopied(key): void {
        panel.copiedKey = key;
        copiedResetTimer.restart();
    }

    function flashPinned(key): void {
        panel.pinnedKey = key;
        pinnedResetTimer.restart();
    }

    onActiveTabChanged: {
        if (panel.activeTab === 1 && FileShelf.phoneConnected)
            FileShelf.browsePhoneDir(FileShelf.phoneBrowseSubpath);
    }

    Component.onCompleted: FileShelf.watchPhone(true)
    Component.onDestruction: FileShelf.watchPhone(false)

    // ── M3E Connected Tab Bar ─────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        visible: FileShelf.phoneConnected
        implicitHeight: 42
        radius: height / 2
        color: ClockStyle.colField

        RowLayout {
            anchors.fill: parent
            anchors.margins: 3
            spacing: 3

            component TabPill: RippleButton {
                id: tabBtn
                property int tabIndex: 0
                property string symbol: ""
                property string label: ""
                property int badge: 0
                readonly property bool selected: panel.activeTab === tabBtn.tabIndex

                Layout.fillWidth: true
                Layout.fillHeight: true
                horizontalPadding: 8
                buttonRadius: height / 2
                colBackground: tabBtn.selected ? ClockStyle.colPrimaryContainer : "transparent"
                colBackgroundHover: tabBtn.selected ? ClockStyle.colPrimaryContainerHover : ClockStyle.colFieldHover
                colRipple: ClockStyle.colSurfaceActive
                onClicked: panel.activeTab = tabBtn.tabIndex

                contentItem: Item {
                    implicitWidth: tabRow.implicitWidth
                    implicitHeight: tabRow.implicitHeight

                    RowLayout {
                        id: tabRow
                        anchors.centerIn: parent
                        spacing: 5

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: tabBtn.symbol
                            iconSize: 16
                            fill: tabBtn.selected ? 1 : 0
                            color: tabBtn.selected ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurfaceVariant
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: tabBtn.label
                            color: tabBtn.selected ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface
                            font.pixelSize: ClockStyle.textSmall
                            font.weight: tabBtn.selected ? Font.Bold : Font.Medium
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            visible: tabBtn.badge > 0
                            implicitWidth: Math.max(18, badgeTxt.implicitWidth + 8)
                            implicitHeight: 16
                            radius: 8
                            color: tabBtn.selected ? ClockStyle.colPrimary : ClockStyle.colSurfaceHighest
                            StyledText {
                                id: badgeTxt
                                anchors.centerIn: parent
                                text: String(tabBtn.badge)
                                color: tabBtn.selected ? ClockStyle.colOnPrimary : ClockStyle.colOnSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                            }
                        }
                    }
                }
            }

            TabPill {
                tabIndex: 0
                symbol: "shelves"
                label: Translation.tr("Shelf")
                badge: FileShelf.entryCount
            }
            TabPill {
                tabIndex: 1
                symbol: "folder_open"
                label: Translation.tr("Phone")
            }
            TabPill {
                tabIndex: 2
                symbol: "content_paste"
                label: Translation.tr("Clipboard")
                badge: (IiLinkService.phoneClipHistory ?? []).length
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // TAB 0: SHELF (local files + phone recents + drag/drop send chips)
    // ═══════════════════════════════════════════════════════════════════════
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 0 || !FileShelf.phoneConnected
        spacing: 8

        // Drag everything at once.
        Rectangle {
            Layout.fillWidth: true
            visible: panel.items.length > 1
            implicitHeight: 48
            radius: ClockStyle.radiusLarge
            color: allDrag.containsMouse ? ClockStyle.colPrimaryContainerHover : ClockStyle.colPrimaryContainer
            RowLayout {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol {
                    text: "drag_pan"
                    iconSize: 20
                    color: ClockStyle.colOnPrimaryContainer
                }
                StyledText {
                    text: Translation.tr("Drag all %1 items").arg(panel.items.length)
                    color: ClockStyle.colOnPrimaryContainer
                    font.pixelSize: ClockStyle.textNormal
                    font.weight: Font.DemiBold
                }
            }
            FileDragArea {
                id: allDrag
                anchors.fill: parent
                paths: panel.items
                onDragFinished: if (panel.removeAfterDrag) panel.tile?.clear()
            }
        }

        // Send to Phone or linked PCs: drop files on a chip, or tap it to send this whole shelf.
        Flow {
            Layout.fillWidth: true
            visible: FileShelf.phoneConnected || (FileShelf.pcEnabled && sendRepeater.count > 0)
            spacing: 8

            Rectangle {
                id: phoneSendChip
                visible: FileShelf.phoneConnected
                implicitWidth: phoneChipRow.implicitWidth + 28
                implicitHeight: 42
                radius: height / 2
                color: phoneDrop.containsDrag ? ClockStyle.colPrimary
                    : phoneChipMouse.containsMouse ? ClockStyle.colPrimaryContainerHover
                    : ClockStyle.colPrimaryContainer

                RowLayout {
                    id: phoneChipRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        text: phoneDrop.containsDrag ? "file_download" : "send_to_mobile"
                        iconSize: 18
                        color: phoneDrop.containsDrag ? ClockStyle.colOnPrimary : ClockStyle.colOnPrimaryContainer
                    }
                    StyledText {
                        text: phoneDrop.containsDrag
                            ? Translation.tr("Drop to send to %1").arg(FileShelf.activePhoneName)
                            : Translation.tr("Send to %1").arg(FileShelf.activePhoneName)
                        color: phoneDrop.containsDrag ? ClockStyle.colOnPrimary : ClockStyle.colOnPrimaryContainer
                        font.pixelSize: ClockStyle.textSmall
                        font.weight: Font.DemiBold
                    }
                }

                MouseArea {
                    id: phoneChipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: panel.items.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    enabled: panel.items.length > 0
                    onClicked: {
                        if (FileShelf.sendToPhone(panel.items) && panel.removeAfterDrag)
                            panel.tile?.clear();
                    }
                }

                DropArea {
                    id: phoneDrop
                    anchors.fill: parent
                    onDropped: d => {
                        if (d.hasUrls) {
                            FileShelf.sendToPhone(d.urls);
                            d.accept(Qt.CopyAction);
                        }
                    }
                }
            }

            Repeater {
                id: sendRepeater
                model: FileShelf.pcEnabled ? Object.keys(IiLinkService.pcConnections) : []

                delegate: Rectangle {
                    id: chip
                    required property string modelData
                    readonly property string pcName: IiLinkService.pcConnections[chip.modelData]?.name || Translation.tr("PC")
                    implicitWidth: chipRow.implicitWidth + 28
                    implicitHeight: 42
                    radius: height / 2
                    color: drop.containsDrag ? ClockStyle.colPrimary
                        : chipMouse.containsMouse ? ClockStyle.colSecondaryContainerHover
                        : ClockStyle.colSecondaryContainer

                    RowLayout {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            text: "send_to_mobile"
                            iconSize: 18
                            color: drop.containsDrag ? ClockStyle.colOnPrimary : ClockStyle.colOnSecondaryContainer
                        }
                        StyledText {
                            text: Translation.tr("Send to %1").arg(chip.pcName)
                            color: drop.containsDrag ? ClockStyle.colOnPrimary : ClockStyle.colOnSecondaryContainer
                            font.pixelSize: ClockStyle.textSmall
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        enabled: panel.items.length > 0
                        onClicked: FileShelf.sendToPc(chip.modelData, panel.items)
                    }

                    DropArea {
                        id: drop
                        anchors.fill: parent
                        onDropped: d => {
                            if (d.hasUrls)
                                FileShelf.sendToPc(chip.modelData, d.urls);
                        }
                    }
                }
            }
        }

        // Quick toggle for the phone's recent photos and videos on the shelf.
        RippleButton {
            id: phoneMediaToggle
            Layout.fillWidth: true
            visible: FileShelf.phoneAvailable
            implicitHeight: 42
            buttonRadius: ClockStyle.radiusNormal
            colBackground: ClockStyle.colField
            colBackgroundHover: ClockStyle.colFieldHover
            colRipple: ClockStyle.colFieldHover
            onClicked: FileShelf.togglePhoneEnabled()

            contentItem: Item {
                anchors.fill: parent
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 10

                    MaterialSymbol {
                        text: FileShelf.phoneEnabled ? "smartphone" : "mobile_off"
                        iconSize: 18
                        fill: FileShelf.phoneEnabled ? 1 : 0
                        color: FileShelf.phoneEnabled ? ClockStyle.colPrimary : ClockStyle.colOnSurfaceVariant
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Phone recent media")
                        color: ClockStyle.colOnSurface
                        font.pixelSize: ClockStyle.textSmall
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: FileShelf.phoneEnabled
                        enabled: false
                        down: phoneMediaToggle.isPressed
                        isPressed: phoneMediaToggle.isPressed
                    }
                }
            }
        }

        FileGrid {
            Layout.fillWidth: true
            visible: panel.entries.length > 0
            files: panel.entries.map(path => ({ path: path, name: FileShelf.name(path), modified: 0 }))
            showAge: false
            removable: true
            onRemoveRequested: path => panel.tile?.remove(path)
            onDragged: path => {
                if (panel.removeAfterDrag)
                    panel.tile?.remove(path);
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: panel.entries.length === 0
            implicitHeight: 92
            radius: ClockStyle.radiusLarge
            color: ClockStyle.colField
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "shelves"
                    iconSize: 20
                    padding: 8
                    shape: MaterialShape.Shape.Cookie7Sided
                    color: ClockStyle.colSecondaryContainer
                    colSymbol: ClockStyle.colOnSecondaryContainer
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Drop files on the shelf to keep them here")
                    color: ClockStyle.colOnSurfaceVariant
                    font.pixelSize: ClockStyle.textSmall
                }
            }
        }

        ClockButton {
            Layout.fillWidth: true
            visible: panel.items.length > 0
            symbol: "clear_all"
            label: Translation.tr("Clear shelf")
            danger: true
            onClicked: panel.tile?.clear()
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // TAB 1: PHONE FILES (inline browser — no external dialog needed)
    // ═══════════════════════════════════════════════════════════════════════
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 1 && FileShelf.phoneConnected
        spacing: 8

        // Quick-jump folder pills
        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { label: Translation.tr("Root"), sub: "", icon: "smartphone" },
                    { label: "Download", sub: "Download", icon: "download" },
                    { label: "Screenshots", sub: "Pictures/Screenshots", icon: "screenshot_region" },
                    { label: "DCIM", sub: "DCIM", icon: "photo_camera" },
                    { label: "Pictures", sub: "Pictures", icon: "photo_library" },
                    { label: "Documents", sub: "Documents", icon: "description" }
                ]

                delegate: RippleButton {
                    id: quickChip
                    required property var modelData
                    readonly property bool current: FileShelf.phoneBrowseSubpath === quickChip.modelData.sub
                    implicitHeight: 30
                    implicitWidth: quickRow.implicitWidth + 20
                    horizontalPadding: 0
                    buttonRadius: height / 2
                    colBackground: quickChip.current ? ClockStyle.colPrimaryContainer : ClockStyle.colField
                    colBackgroundHover: quickChip.current ? ClockStyle.colPrimaryContainerHover : ClockStyle.colFieldHover
                    colRipple: ClockStyle.colSurfaceActive
                    onClicked: FileShelf.browsePhoneDir(quickChip.modelData.sub)

                    contentItem: Item {
                        implicitWidth: quickRow.implicitWidth
                        implicitHeight: quickRow.implicitHeight

                        RowLayout {
                            id: quickRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                text: quickChip.modelData.icon
                                iconSize: 14
                                color: quickChip.current ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurfaceVariant
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                text: quickChip.modelData.label
                                color: quickChip.current ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: quickChip.current ? Font.Bold : Font.Medium
                            }
                        }
                    }
                }
            }
        }

        // Current path bar with Up + Refresh
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            ClockCardAction {
                visible: FileShelf.phoneBrowseSubpath !== ""
                implicitWidth: 30
                implicitHeight: 30
                symbol: "arrow_back"
                tip: Translation.tr("Up")
                colContent: ClockStyle.colOnSurface
                onClicked: FileShelf.browsePhoneUp()
            }

            StyledText {
                Layout.fillWidth: true
                text: FileShelf.phoneBrowseSubpath === ""
                    ? FileShelf.activePhoneName
                    : "/" + FileShelf.phoneBrowseSubpath
                color: ClockStyle.colOnSurfaceVariant
                font.pixelSize: ClockStyle.textSmall
                font.weight: Font.DemiBold
                elide: Text.ElideLeft
            }

            ClockCardAction {
                implicitWidth: 30
                implicitHeight: 30
                symbol: "refresh"
                tip: Translation.tr("Refresh")
                colContent: ClockStyle.colOnSurfaceVariant
                onClicked: FileShelf.browsePhoneDir(FileShelf.phoneBrowseSubpath)
            }
        }

        // Loading / Error / Empty states
        Rectangle {
            Layout.fillWidth: true
            visible: FileShelf.phoneDirLoading || FileShelf.phoneDirError !== "" || FileShelf.phoneDirEntries.length === 0
            implicitHeight: 88
            radius: ClockStyle.radiusLarge
            color: ClockStyle.colField

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: FileShelf.phoneDirLoading ? "sync" : (FileShelf.phoneDirError !== "" ? "error" : "folder_off")
                    iconSize: 22
                    color: ClockStyle.colOnSurfaceVariant
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: FileShelf.phoneDirLoading
                        ? Translation.tr("Loading phone storage…")
                        : (FileShelf.phoneDirError !== "" ? FileShelf.phoneDirError : Translation.tr("Empty folder"))
                    color: ClockStyle.colOnSurfaceVariant
                    font.pixelSize: ClockStyle.textSmall
                }
            }
        }

        // Scrollable inline file & folder list
        ListView {
            id: phoneFilesList
            Layout.fillWidth: true
            visible: !FileShelf.phoneDirLoading && FileShelf.phoneDirEntries.length > 0
            implicitHeight: Math.min(310, contentHeight)
            clip: true
            spacing: 4
            model: FileShelf.phoneDirEntries

            delegate: Rectangle {
                id: fileRow
                required property var modelData
                required property int index
                readonly property bool isDir: Boolean(fileRow.modelData.isDir)
                readonly property string fullPath: String(fileRow.modelData.path ?? "")
                readonly property bool isImg: !fileRow.isDir && UtilityFiles.isImage(fileRow.fullPath)
                readonly property bool copiedNow: panel.copiedKey === fileRow.fullPath
                readonly property bool pinnedNow: panel.pinnedKey === fileRow.fullPath

                width: phoneFilesList.width
                height: 48
                radius: ClockStyle.radiusNormal
                color: fileRow.copiedNow ? ClockStyle.colPrimaryContainer
                    : rowHover.hovered ? ClockStyle.colFieldHover : ClockStyle.colField

                HoverHandler { id: rowHover }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 10

                    // Folder icon, image thumbnail, or generic file icon
                    Item {
                        implicitWidth: 34
                        implicitHeight: 34

                        FileThumb {
                            anchors.fill: parent
                            visible: fileRow.isImg
                            path: fileRow.fullPath
                            radius: ClockStyle.radiusSmall
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: !fileRow.isImg
                            radius: ClockStyle.radiusSmall
                            color: fileRow.isDir ? ClockStyle.colSecondaryContainer : ClockStyle.colSurfaceHighest
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: fileRow.isDir ? "folder" : "draft"
                                iconSize: 18
                                fill: fileRow.isDir ? 1 : 0
                                color: fileRow.isDir ? ClockStyle.colOnSecondaryContainer : ClockStyle.colOnSurfaceVariant
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: fileRow.copiedNow ? Translation.tr("Copied to clipboard") : String(fileRow.modelData.name ?? "")
                            color: fileRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface
                            font.pixelSize: ClockStyle.textSmall
                            font.weight: Font.DemiBold
                            elide: Text.ElideMiddle
                        }
                        StyledText {
                            visible: !fileRow.isDir
                            Layout.fillWidth: true
                            text: fileRow.isImg
                                ? FileShelf.formatSize(fileRow.modelData.size) + " · " + Translation.tr("Drag or copy PNG")
                                : FileShelf.formatSize(fileRow.modelData.size)
                            color: fileRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            elide: Text.ElideRight
                        }
                    }

                    MaterialSymbol {
                        visible: fileRow.isDir
                        text: "chevron_right"
                        iconSize: 18
                        color: ClockStyle.colOnSurfaceVariant
                    }

                    Row {
                        visible: !fileRow.isDir && (rowHover.hovered || fileRow.copiedNow || fileRow.pinnedNow)
                        spacing: 2
                        z: 5

                        ClockCardAction {
                            implicitWidth: 28
                            implicitHeight: 28
                            symbol: fileRow.copiedNow ? "check" : "content_copy"
                            tip: fileRow.isImg ? Translation.tr("Copy PNG to clipboard") : Translation.tr("Copy file to clipboard")
                            colContent: fileRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface
                            onClicked: {
                                if (IiLinkService.copyFileToClipboard(fileRow.fullPath))
                                    panel.flashCopied(fileRow.fullPath);
                            }
                        }

                        ClockCardAction {
                            implicitWidth: 28
                            implicitHeight: 28
                            symbol: fileRow.pinnedNow ? "check" : "add"
                            tip: Translation.tr("Add to shelf")
                            colContent: fileRow.pinnedNow ? ClockStyle.colPrimary : ClockStyle.colOnSurface
                            onClicked: {
                                FileShelf.add([fileRow.fullPath]);
                                panel.flashPinned(fileRow.fullPath);
                            }
                        }
                    }
                }

                // Folders open inline; files drag natively to any app (VS Code, Dolphin, Chrome) or open on click.
                MouseArea {
                    anchors.fill: parent
                    visible: fileRow.isDir
                    cursorShape: Qt.PointingHandCursor
                    onClicked: FileShelf.browsePhoneDir(String(fileRow.modelData.rel ?? ""))
                }

                FileDragArea {
                    anchors.fill: parent
                    anchors.rightMargin: 64
                    visible: !fileRow.isDir
                    paths: [fileRow.fullPath]
                    dragIcon: fileRow.isImg ? "image-x-generic" : "text-x-generic"
                    onClicked: {
                        if (fileRow.isImg) {
                            if (IiLinkService.copyFileToClipboard(fileRow.fullPath))
                                panel.flashCopied(fileRow.fullPath);
                        } else {
                            FileShelf.open(fileRow.fullPath);
                        }
                    }
                }
            }
        }

        // Open full mounted folder in system file manager
        ClockButton {
            Layout.fillWidth: true
            visible: FileShelf.phoneMountDir !== ""
            symbol: "open_in_new"
            label: Translation.tr("Open in file manager")
            onClicked: {
                const sub = FileShelf.phoneBrowseSubpath;
                const target = sub ? `${FileShelf.phoneMountDir}/${sub}` : FileShelf.phoneMountDir;
                Quickshell.execDetached(["xdg-open", target]);
                panel.host?.closePanel();
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // TAB 2: CLIPBOARD (Phone clipboard history + PC recent clipboard)
    // ═══════════════════════════════════════════════════════════════════════
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 2 && FileShelf.phoneConnected
        spacing: 8

        // Primary sync actions
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            ClockButton {
                Layout.fillWidth: true
                variant: "filled"
                symbol: "content_paste_go"
                label: Translation.tr("Pull from phone")
                onClicked: IiLinkService.pullPhoneClipboard(FileShelf.activePhoneDev)
            }

            ClockButton {
                Layout.fillWidth: true
                symbol: "send_to_mobile"
                label: Translation.tr("Send to phone")
                onClicked: IiLinkService.sendClipboardToPhone()
            }
        }

        // Section: From phone
        StyledText {
            Layout.leftMargin: 4
            text: Translation.tr("From %1").arg(FileShelf.activePhoneName)
            color: ClockStyle.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Bold
        }

        Rectangle {
            Layout.fillWidth: true
            visible: (IiLinkService.phoneClipHistory ?? []).length === 0
            implicitHeight: 68
            radius: ClockStyle.radiusLarge
            color: ClockStyle.colField
            StyledText {
                anchors.centerIn: parent
                width: parent.width - 24
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Translation.tr("Tap Pull from phone or copy text/images on your phone")
                color: ClockStyle.colOnSurfaceVariant
                font.pixelSize: ClockStyle.textSmall
            }
        }

        Repeater {
            model: (IiLinkService.phoneClipHistory ?? []).slice(0, 5)
            delegate: Rectangle {
                id: pClipRow
                required property var modelData
                readonly property bool isImg: pClipRow.modelData.kind === "image" && String(pClipRow.modelData.path ?? "") !== ""
                readonly property string key: pClipRow.isImg ? String(pClipRow.modelData.path) : String(pClipRow.modelData.text ?? "")
                readonly property bool copiedNow: panel.copiedKey === pClipRow.key

                Layout.fillWidth: true
                implicitHeight: 50
                radius: ClockStyle.radiusNormal
                color: pClipRow.copiedNow ? ClockStyle.colPrimaryContainer
                    : pClipHover.hovered ? ClockStyle.colFieldHover : ClockStyle.colField

                HoverHandler { id: pClipHover }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 10

                    FileThumb {
                        visible: pClipRow.isImg
                        implicitWidth: 36
                        implicitHeight: 36
                        path: String(pClipRow.modelData.path ?? "")
                        radius: ClockStyle.radiusSmall
                    }

                    MaterialSymbol {
                        visible: !pClipRow.isImg
                        text: pClipRow.copiedNow ? "check" : "notes"
                        iconSize: 18
                        color: pClipRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colPrimary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: pClipRow.copiedNow
                                ? Translation.tr("Copied · Ready for Ctrl+V")
                                : pClipRow.isImg
                                    ? UtilityFiles.baseName(String(pClipRow.modelData.path ?? ""))
                                    : String(pClipRow.modelData.text ?? "").replace(/\s+/g, " ").trim()
                            color: pClipRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface
                            font.pixelSize: ClockStyle.textSmall
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: pClipRow.isImg
                                ? Translation.tr("Click to copy PNG · Drag to paste")
                                : Translation.tr("Click to copy text")
                            color: pClipRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            elide: Text.ElideRight
                        }
                    }

                    ClockCardAction {
                        visible: pClipRow.isImg && pClipHover.hovered
                        z: 5
                        implicitWidth: 28
                        implicitHeight: 28
                        symbol: panel.pinnedKey === pClipRow.key ? "check" : "add"
                        tip: Translation.tr("Add to shelf")
                        colContent: ClockStyle.colOnSurface
                        onClicked: {
                            FileShelf.add([String(pClipRow.modelData.path)]);
                            panel.flashPinned(pClipRow.key);
                        }
                    }
                }

                FileDragArea {
                    anchors.fill: parent
                    anchors.rightMargin: pClipRow.isImg ? 36 : 0
                    paths: pClipRow.isImg ? [String(pClipRow.modelData.path)] : []
                    dragIcon: "image-x-generic"
                    onClicked: {
                        if (pClipRow.isImg) {
                            IiLinkService.copyFileToClipboard(String(pClipRow.modelData.path));
                        } else {
                            Quickshell.clipboardText = String(pClipRow.modelData.text ?? "");
                        }
                        panel.flashCopied(pClipRow.key);
                    }
                }
            }
        }

        // Section: Recent on PC (click to copy, or send straight to phone)
        StyledText {
            Layout.leftMargin: 4
            Layout.topMargin: 4
            visible: (Cliphist.entries ?? []).length > 0
            text: Translation.tr("Recent on PC")
            color: ClockStyle.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Bold
        }

        Repeater {
            model: (Cliphist.entries ?? []).slice(0, 4)
            delegate: RippleButton {
                id: pcRow
                required property string modelData
                readonly property bool isImg: Cliphist.entryIsImage(pcRow.modelData)
                readonly property bool copiedNow: panel.copiedKey === pcRow.modelData
                readonly property color colInk: pcRow.copiedNow ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSurface

                Layout.fillWidth: true
                implicitHeight: 46
                buttonRadius: ClockStyle.radiusNormal
                colBackground: pcRow.copiedNow ? ClockStyle.colPrimaryContainer : ClockStyle.colField
                colBackgroundHover: ClockStyle.colFieldHover
                colRipple: ClockStyle.colSurfaceActive
                onClicked: {
                    Cliphist.copy(pcRow.modelData);
                    panel.flashCopied(pcRow.modelData);
                }

                HoverHandler { id: pcRowHover }

                contentItem: Item {
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8

                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            visible: pcRow.isImg && !pcRow.copiedNow
                            implicitWidth: 44
                            implicitHeight: 32
                            Loader {
                                anchors.centerIn: parent
                                active: pcRow.isImg
                                sourceComponent: CliphistImage {
                                    entry: pcRow.modelData
                                    maxWidth: 44
                                    maxHeight: 32
                                }
                            }
                        }

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            visible: !pcRow.isImg || pcRow.copiedNow
                            text: pcRow.copiedNow ? "check" : "notes"
                            iconSize: 16
                            color: pcRow.colInk
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: pcRow.copiedNow
                                ? Translation.tr("Copied")
                                : pcRow.isImg
                                    ? Translation.tr("Image")
                                    : StringUtils.cleanCliphistEntry(pcRow.modelData).replace(/\s+/g, " ").trim()
                            color: pcRow.colInk
                            font.pixelSize: ClockStyle.textSmall
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        ClockCardAction {
                            Layout.alignment: Qt.AlignVCenter
                            visible: pcRowHover.hovered
                            implicitWidth: 28
                            implicitHeight: 28
                            symbol: "send_to_mobile"
                            tip: Translation.tr("Send to %1").arg(FileShelf.activePhoneName)
                            colContent: pcRow.colInk
                            onClicked: {
                                Cliphist.copy(pcRow.modelData);
                                Qt.callLater(() => IiLinkService.sendClipboardToPhone());
                                panel.flashCopied(pcRow.modelData);
                            }
                        }
                    }
                }
            }
        }
    }
}

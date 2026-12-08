pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * M3E File Conflict Resolution side sheet.
 * Opens automatically when TransferService.pendingConflict is set; 0 RAM when closed.
 */
M3ESideSheetSlot {
    id: root

    readonly property var conflict: TransferService.pendingConflict
    open: root.conflict !== null
    sheetWidth: FileManagerStyle.detailsWidthNormal
    layoutGap: FileManagerStyle.paneGap
    Layout.fillHeight: true

    Loader {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.sheetWidth
        active: root.shouldMount
        sourceComponent: sheetContent
    }

    Component {
        id: sheetContent

        FocusScope {
            id: sheetRoot
            focus: true

            property bool applyAll: false
            readonly property var cf: TransferService.pendingConflict
            readonly property bool isDir: !!(cf?.isDir)
            readonly property string fileName: String(cf?.name ?? "")
            readonly property string srcPath: String(cf?.src ?? "")
            readonly property string dstPath: String(cf?.dst ?? "")
            readonly property real srcSize: Number(cf?.srcSize ?? 0)
            readonly property real dstSize: Number(cf?.dstSize ?? 0)
            readonly property real srcMtime: Number(cf?.srcMtime ?? 0)
            readonly property real dstMtime: Number(cf?.dstMtime ?? 0)

            readonly property bool isImage: {
                if (isDir) return false;
                const lower = fileName.toLowerCase();
                return /\.(png|jpe?g|webp|gif|bmp|avif|svg)$/.test(lower);
            }

            readonly property string sizeDiffLabel: {
                if (isDir) return Translation.tr("Folder");
                if (srcSize === dstSize) return Translation.tr("Same size");
                const delta = Math.abs(srcSize - dstSize);
                return srcSize > dstSize
                    ? Translation.tr("Incoming +%1").arg(Fmt.fmtSize(delta))
                    : Translation.tr("Incoming -%1").arg(Fmt.fmtSize(delta));
            }

            readonly property string sizeDiffTone: {
                if (isDir || srcSize === dstSize) return "neutral";
                return srcSize > dstSize ? "primary" : "tertiary";
            }

            readonly property string timeDiffLabel: {
                if (srcMtime <= 0 || dstMtime <= 0) return "";
                if (Math.abs(srcMtime - dstMtime) < 2000) return Translation.tr("Same date");
                return srcMtime > dstMtime
                    ? Translation.tr("Incoming is newer")
                    : Translation.tr("Existing is newer");
            }

            readonly property string timeDiffTone: {
                if (srcMtime <= 0 || dstMtime <= 0) return "neutral";
                if (Math.abs(srcMtime - dstMtime) < 2000) return "neutral";
                return srcMtime > dstMtime ? "primary" : "amber";
            }

            function parentFolderDisplay(fullPath: string): string {
                const s = String(fullPath || "");
                const idx = s.lastIndexOf("/");
                const dir = idx > 0 ? s.slice(0, idx) : "/";
                const home = String(Directories.home ?? "").replace(/^file:\/\//, "");
                if (home.length > 0 && dir.startsWith(home))
                    return "~" + dir.slice(home.length);
                return dir;
            }

            function metaLine(sizeBytes: real, mtimeMs: real): string {
                const parts = [];
                if (!isDir) parts.push(Fmt.fmtSize(sizeBytes));
                const ago = Fmt.fmtAgo(mtimeMs);
                if (ago.length > 0) parts.push(ago);
                const dateStr = Fmt.fmtDate(mtimeMs);
                if (dateStr && dateStr !== "—") parts.push(dateStr);
                return parts.join(" · ");
            }

            Keys.onEscapePressed: event => {
                TransferService.resolveConflict("cancel", false);
                event.accepted = true;
            }

            opacity: 0
            transform: Translate {
                id: entranceTranslate
                x: FileManagerStyle.reducedMotion ? 0 : 24
                Behavior on x {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                }
            }
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
            }
            Component.onCompleted: {
                sheetRoot.opacity = 1;
                entranceTranslate.x = 0;
            }

            Rectangle {
                id: sheetCard
                anchors.fill: parent
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurfaceLow
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 14

                    // ── Header ──────────────────────────────────────────
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        MaterialShapeWrappedMaterialSymbol {
                            shape: MaterialShape.Shape.Cookie7Sided
                            iconSize: 19
                            padding: 9
                            color: FileManagerStyle.colAmberContainer
                            colSymbol: FileManagerStyle.colOnAmberContainer
                            text: "compare_arrows"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                text: Translation.tr("FILE CONFLICT")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCaption
                                color: FileManagerStyle.colAmber
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("File already exists")
                                elide: Text.ElideRight
                                font.family: FileManagerStyle.fontTitle
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        RippleButton {
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: FileManagerStyle.pill(34)
                            padding: 0
                            colBackground: FileManagerStyle.colLayer2
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            colBackgroundActive: FileManagerStyle.colLayer2Active
                            onClicked: TransferService.resolveConflict("cancel", false)

                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 18
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }

                            StyledToolTip { text: Translation.tr("Cancel transfer") }
                        }
                    }

                    // ── Scrollable Body ─────────────────────────────────
                    StyledFlickable {
                        id: bodyFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: bodyCol.implicitHeight
                        interactive: contentHeight > height

                        ColumnLayout {
                            id: bodyCol
                            width: bodyFlick.width
                            spacing: 12

                            // ── Hero Card: Filename + Visual Preview + Diff Pills ──
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: heroCol.implicitHeight + 24
                                radius: FileManagerStyle.radiusLarge
                                color: FileManagerStyle.colLayer2

                                ColumnLayout {
                                    id: heroCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 12
                                    spacing: 10

                                    // Side-by-side image preview when both files are images
                                    RowLayout {
                                        visible: sheetRoot.isImage && sheetRoot.srcPath.length > 0 && sheetRoot.dstPath.length > 0
                                        Layout.fillWidth: true
                                        spacing: 8

                                        // Incoming preview
                                        ClippingRectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            implicitHeight: 108
                                            radius: FileManagerStyle.radiusSmall
                                            color: FileManagerStyle.colSurfaceHighest

                                            Image {
                                                id: srcPreviewImg
                                                anchors.fill: parent
                                                source: sheetRoot.isImage && sheetRoot.srcPath.length > 0 ? ("file://" + sheetRoot.srcPath) : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: false
                                                sourceSize.width: 240
                                                sourceSize.height: 160
                                            }

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                visible: srcPreviewImg.status !== Image.Ready
                                                text: "image"
                                                iconSize: 26
                                                color: FileManagerStyle.colOnSurfaceVariant
                                                opacity: 0.45
                                            }

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.bottom: parent.bottom
                                                anchors.margins: 6
                                                implicitWidth: srcTagText.implicitWidth + 14
                                                implicitHeight: 20
                                                radius: FileManagerStyle.pill(20)
                                                color: FileManagerStyle.colPrimary

                                                StyledText {
                                                    id: srcTagText
                                                    anchors.centerIn: parent
                                                    text: Translation.tr("Incoming")
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: FileManagerStyle.colOnPrimary
                                                }
                                            }
                                        }

                                        // Existing preview
                                        ClippingRectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            implicitHeight: 108
                                            radius: FileManagerStyle.radiusSmall
                                            color: FileManagerStyle.colSurfaceHighest

                                            Image {
                                                id: dstPreviewImg
                                                anchors.fill: parent
                                                source: sheetRoot.isImage && sheetRoot.dstPath.length > 0 ? ("file://" + sheetRoot.dstPath) : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: false
                                                sourceSize.width: 240
                                                sourceSize.height: 160
                                            }

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                visible: dstPreviewImg.status !== Image.Ready
                                                text: "image"
                                                iconSize: 26
                                                color: FileManagerStyle.colOnSurfaceVariant
                                                opacity: 0.45
                                            }

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.bottom: parent.bottom
                                                anchors.margins: 6
                                                implicitWidth: dstTagText.implicitWidth + 14
                                                implicitHeight: 20
                                                radius: FileManagerStyle.pill(20)
                                                color: FileManagerStyle.colSecondaryContainer

                                                StyledText {
                                                    id: dstTagText
                                                    anchors.centerIn: parent
                                                    text: Translation.tr("Existing")
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: FileManagerStyle.colOnSecondaryContainer
                                                }
                                            }
                                        }
                                    }

                                    // Filename row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        MaterialShapeWrappedMaterialSymbol {
                                            visible: !sheetRoot.isImage
                                            shape: sheetRoot.isDir ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Flower
                                            iconSize: 18
                                            padding: 8
                                            color: FileManagerStyle.colPrimaryContainer
                                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                                            text: sheetRoot.isDir ? "folder" : "description"
                                        }

                                        StyledText {
                                            id: fileNameText
                                            Layout.fillWidth: true
                                            text: sheetRoot.fileName
                                            elide: Text.ElideMiddle
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: FileManagerStyle.colOnSurface

                                            StyledToolTip {
                                                visible: fileNameHover.hovered && fileNameText.truncated
                                                text: sheetRoot.fileName
                                            }
                                            HoverHandler { id: fileNameHover }
                                        }
                                    }

                                    // Smart comparison pills
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle {
                                            visible: sheetRoot.sizeDiffLabel.length > 0
                                            implicitWidth: sizePillRow.implicitWidth + 16
                                            implicitHeight: 24
                                            radius: FileManagerStyle.pill(24)
                                            color: sheetRoot.sizeDiffTone === "primary"
                                                ? FileManagerStyle.colPrimaryContainer
                                                : sheetRoot.sizeDiffTone === "tertiary"
                                                    ? FileManagerStyle.colTertiaryContainer
                                                    : FileManagerStyle.colSecondaryContainer

                                            RowLayout {
                                                id: sizePillRow
                                                anchors.centerIn: parent
                                                spacing: 4

                                                MaterialSymbol {
                                                    text: sheetRoot.isDir ? "folder" : "straighten"
                                                    iconSize: 13
                                                    color: sheetRoot.sizeDiffTone === "primary"
                                                        ? FileManagerStyle.colOnPrimaryContainer
                                                        : sheetRoot.sizeDiffTone === "tertiary"
                                                            ? FileManagerStyle.colOnTertiaryContainer
                                                            : FileManagerStyle.colOnSecondaryContainer
                                                }

                                                StyledText {
                                                    text: sheetRoot.sizeDiffLabel
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: sheetRoot.sizeDiffTone === "primary"
                                                        ? FileManagerStyle.colOnPrimaryContainer
                                                        : sheetRoot.sizeDiffTone === "tertiary"
                                                            ? FileManagerStyle.colOnTertiaryContainer
                                                            : FileManagerStyle.colOnSecondaryContainer
                                                }
                                            }
                                        }

                                        Rectangle {
                                            visible: sheetRoot.timeDiffLabel.length > 0
                                            implicitWidth: timePillRow.implicitWidth + 16
                                            implicitHeight: 24
                                            radius: FileManagerStyle.pill(24)
                                            color: sheetRoot.timeDiffTone === "primary"
                                                ? FileManagerStyle.colPrimaryContainer
                                                : sheetRoot.timeDiffTone === "amber"
                                                    ? FileManagerStyle.colAmberContainer
                                                    : FileManagerStyle.colSecondaryContainer

                                            RowLayout {
                                                id: timePillRow
                                                anchors.centerIn: parent
                                                spacing: 4

                                                MaterialSymbol {
                                                    text: "schedule"
                                                    iconSize: 13
                                                    color: sheetRoot.timeDiffTone === "primary"
                                                        ? FileManagerStyle.colOnPrimaryContainer
                                                        : sheetRoot.timeDiffTone === "amber"
                                                            ? FileManagerStyle.colOnAmberContainer
                                                            : FileManagerStyle.colOnSecondaryContainer
                                                }

                                                StyledText {
                                                    text: sheetRoot.timeDiffLabel
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: sheetRoot.timeDiffTone === "primary"
                                                        ? FileManagerStyle.colOnPrimaryContainer
                                                        : sheetRoot.timeDiffTone === "amber"
                                                            ? FileManagerStyle.colOnAmberContainer
                                                            : FileManagerStyle.colOnSecondaryContainer
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ── Grouped Source vs Destination Cards (M3E grouped shape) ──
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                readonly property real rOuter: Math.round(18 * Appearance.rounding.scale)
                                readonly property real rInner: Math.round(6 * Appearance.rounding.scale)

                                // Incoming (Source)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: srcContent.implicitHeight + 24
                                    topLeftRadius: parent.rOuter
                                    topRightRadius: parent.rOuter
                                    bottomLeftRadius: parent.rInner
                                    bottomRightRadius: parent.rInner
                                    color: FileManagerStyle.colLayer2

                                    RowLayout {
                                        id: srcContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        spacing: 12

                                        MaterialShapeWrappedMaterialSymbol {
                                            Layout.alignment: Qt.AlignTop
                                            shape: MaterialShape.Shape.SoftBurst
                                            iconSize: 17
                                            padding: 8
                                            color: FileManagerStyle.colPrimaryContainer
                                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                                            text: "input"
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            StyledText {
                                                text: Translation.tr("INCOMING (SOURCE)")
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                font.variableAxes: FileManagerStyle.axesCaption
                                                color: FileManagerStyle.colPrimary
                                            }

                                            StyledText {
                                                id: srcPathText
                                                Layout.fillWidth: true
                                                text: sheetRoot.parentFolderDisplay(sheetRoot.srcPath)
                                                elide: Text.ElideMiddle
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: FileManagerStyle.colOnSurface

                                                StyledToolTip {
                                                    visible: srcPathHover.hovered && srcPathText.truncated
                                                    text: sheetRoot.srcPath
                                                }
                                                HoverHandler { id: srcPathHover }
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: sheetRoot.metaLine(sheetRoot.srcSize, sheetRoot.srcMtime)
                                                elide: Text.ElideRight
                                                font.pixelSize: 11
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }
                                        }
                                    }
                                }

                                // Existing (Destination)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: dstContent.implicitHeight + 24
                                    topLeftRadius: parent.rInner
                                    topRightRadius: parent.rInner
                                    bottomLeftRadius: parent.rOuter
                                    bottomRightRadius: parent.rOuter
                                    color: FileManagerStyle.colLayer2

                                    RowLayout {
                                        id: dstContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        spacing: 12

                                        MaterialShapeWrappedMaterialSymbol {
                                            Layout.alignment: Qt.AlignTop
                                            shape: MaterialShape.Shape.Clover4Leaf
                                            iconSize: 17
                                            padding: 8
                                            color: FileManagerStyle.colSecondaryContainer
                                            colSymbol: FileManagerStyle.colOnSecondaryContainer
                                            text: "inventory_2"
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            StyledText {
                                                text: Translation.tr("EXISTING (DESTINATION)")
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                font.variableAxes: FileManagerStyle.axesCaption
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }

                                            StyledText {
                                                id: dstPathText
                                                Layout.fillWidth: true
                                                text: sheetRoot.parentFolderDisplay(sheetRoot.dstPath)
                                                elide: Text.ElideMiddle
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: FileManagerStyle.colOnSurface

                                                StyledToolTip {
                                                    visible: dstPathHover.hovered && dstPathText.truncated
                                                    text: sheetRoot.dstPath
                                                }
                                                HoverHandler { id: dstPathHover }
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: sheetRoot.metaLine(sheetRoot.dstSize, sheetRoot.dstMtime)
                                                elide: Text.ElideRight
                                                font.pixelSize: 11
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }
                                        }
                                    }
                                }
                            }

                            // ── Apply to All M3E Form Toggle (ClockFormToggle pattern) ──
                            Rectangle {
                                id: applyAllRow
                                Layout.fillWidth: true
                                implicitHeight: Math.max(60, toggleTextCol.implicitHeight + 22)
                                radius: FileManagerStyle.radiusNormal
                                color: sheetRoot.applyAll
                                    ? FileManagerStyle.colSecondaryContainer
                                    : (togglePointer.containsMouse ? FileManagerStyle.colLayer2Hover : FileManagerStyle.colLayer2)

                                Behavior on color {
                                    enabled: !FileManagerStyle.reducedMotion
                                    animation: FileManagerStyle.motionFast.colorAnimation.createObject(this)
                                }

                                MouseArea {
                                    id: togglePointer
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: sheetRoot.applyAll = !sheetRoot.applyAll
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    MaterialShapeWrappedMaterialSymbol {
                                        shape: sheetRoot.applyAll
                                            ? MaterialShape.Shape.Sunny
                                            : MaterialShape.Shape.Cookie6Sided
                                        iconSize: 17
                                        padding: 8
                                        color: sheetRoot.applyAll
                                            ? FileManagerStyle.colTertiary
                                            : FileManagerStyle.colPrimaryContainer
                                        colSymbol: sheetRoot.applyAll
                                            ? FileManagerStyle.colOnTertiary
                                            : FileManagerStyle.colOnPrimaryContainer
                                        text: sheetRoot.applyAll ? "done_all" : "checklist"
                                    }

                                    ColumnLayout {
                                        id: toggleTextCol
                                        Layout.fillWidth: true
                                        spacing: 1

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Translation.tr("Apply to all remaining conflicts")
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: sheetRoot.applyAll
                                                ? FileManagerStyle.colOnSecondaryContainer
                                                : FileManagerStyle.colOnSurface
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Translation.tr("Use this choice for remaining items")
                                            elide: Text.ElideRight
                                            font.pixelSize: 11
                                            color: sheetRoot.applyAll
                                                ? FileManagerStyle.colOnSecondaryContainer
                                                : FileManagerStyle.colOnSurfaceVariant
                                            opacity: 0.85
                                        }
                                    }

                                    StyledSwitch {
                                        checked: sheetRoot.applyAll
                                        checkable: false
                                        activeColor: FileManagerStyle.colOnSecondaryContainer
                                        activeThumbColor: FileManagerStyle.colSecondaryContainer
                                        inactiveColor: FileManagerStyle.colSurfaceHighest
                                        inactiveThumbColor: FileManagerStyle.colOutline
                                        onClicked: sheetRoot.applyAll = !sheetRoot.applyAll
                                    }
                                }
                            }
                        }
                    }

                    // ── Footer Action Buttons ───────────────────────────
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: implicitHeight
                        Layout.maximumHeight: implicitHeight
                        spacing: 8

                        // Primary: Keep both (auto-rename)
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 46
                            buttonRadius: FileManagerStyle.pill(46)
                            colBackground: FileManagerStyle.colPrimary
                            colBackgroundHover: FileManagerStyle.colPrimaryHover
                            colBackgroundActive: FileManagerStyle.colPrimaryActive
                            onClicked: TransferService.resolveConflict("keep", sheetRoot.applyAll)

                            contentItem: Item {
                                implicitWidth: keepRow.implicitWidth
                                implicitHeight: keepRow.implicitHeight

                                RowLayout {
                                    id: keepRow
                                    anchors.centerIn: parent
                                    spacing: 8

                                    MaterialSymbol {
                                        text: "file_copy"
                                        iconSize: 18
                                        color: FileManagerStyle.colOnPrimary
                                    }

                                    StyledText {
                                        text: Translation.tr("Keep both (auto-rename)")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colOnPrimary
                                    }
                                }
                            }
                        }

                        // Destructive: Replace existing
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 44
                            buttonRadius: FileManagerStyle.pill(44)
                            colBackground: FileManagerStyle.colErrorContainer
                            colBackgroundHover: ColorUtils.mix(FileManagerStyle.colErrorContainer, FileManagerStyle.colOnErrorContainer, 0.90)
                            colBackgroundActive: ColorUtils.mix(FileManagerStyle.colErrorContainer, FileManagerStyle.colOnErrorContainer, 0.82)
                            onClicked: TransferService.resolveConflict("replace", sheetRoot.applyAll)

                            contentItem: Item {
                                implicitWidth: replaceRow.implicitWidth
                                implicitHeight: replaceRow.implicitHeight

                                RowLayout {
                                    id: replaceRow
                                    anchors.centerIn: parent
                                    spacing: 8

                                    MaterialSymbol {
                                        text: "find_replace"
                                        iconSize: 18
                                        color: FileManagerStyle.colOnErrorContainer
                                    }

                                    StyledText {
                                        text: Translation.tr("Replace existing")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colOnErrorContainer
                                    }
                                }
                            }
                        }

                        // Secondary row: Skip + Cancel transfer (equal 50/50 split)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            RippleButton {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 42
                                buttonRadius: FileManagerStyle.pill(42)
                                colBackground: FileManagerStyle.colSecondaryContainer
                                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                                colBackgroundActive: FileManagerStyle.colSecondaryContainerActive
                                onClicked: TransferService.resolveConflict("skip", sheetRoot.applyAll)

                                contentItem: Item {
                                    implicitWidth: skipRow.implicitWidth
                                    implicitHeight: skipRow.implicitHeight

                                    RowLayout {
                                        id: skipRow
                                        anchors.centerIn: parent
                                        spacing: 6

                                        MaterialSymbol {
                                            text: "skip_next"
                                            iconSize: 17
                                            color: FileManagerStyle.colOnSecondaryContainer
                                        }

                                        StyledText {
                                            text: Translation.tr("Skip")
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: FileManagerStyle.colOnSecondaryContainer
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 42
                                buttonRadius: FileManagerStyle.pill(42)
                                colBackground: "transparent"
                                colBackgroundHover: ColorUtils.applyAlpha(FileManagerStyle.colOnSurface, 0.08)
                                colBackgroundActive: ColorUtils.applyAlpha(FileManagerStyle.colOnSurface, 0.14)
                                onClicked: TransferService.resolveConflict("cancel", false)

                                DashedBorder {
                                    anchors.fill: parent
                                    color: ColorUtils.applyAlpha(FileManagerStyle.colOutline, 0.7)
                                    borderWidth: 1
                                    dashLength: 5
                                    gapLength: 4
                                    radius: FileManagerStyle.pill(42)
                                }

                                contentItem: Item {
                                    implicitWidth: cancelLabel.implicitWidth
                                    implicitHeight: cancelLabel.implicitHeight

                                    StyledText {
                                        id: cancelLabel
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - 12)
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: Translation.tr("Cancel transfer")
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurface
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

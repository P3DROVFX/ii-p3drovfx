pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.clock.components
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * One program and exactly what uninstalling it does: the packages that go with it, the files,
 * and the settings and data it leaves behind, which the user may keep.
 */
ClockSheet {
    id: root

    // Kept by the sheet: the list may refresh, or lose the program, while it is open.
    property var program: null
    readonly property var plan: ProgramsService.plan?.key === root.program?.key ? ProgramsService.plan : null
    readonly property bool removing: ProgramsService.removingKey === root.program?.key
    readonly property string blocked: root.plan?.blocked ?? ""
    readonly property var removes: root.plan?.removes ?? []
    readonly property var files: root.plan?.files ?? []
    readonly property var leftovers: root.plan?.leftovers ?? []
    /// Paths the user decided to keep.
    property var keep: []
    readonly property var chosen: root.leftovers.filter(l => !root.keep.includes(l.path))

    title: root.program?.name ?? ""
    subtitle: root.program?.version ? Translation.tr("Version %1").arg(root.program.version) : ""

    function blockedText(): string {
        const detail = root.plan?.detail ?? "";
        const names = Array.isArray(detail) || typeof detail === "object" ? Array.from(detail).slice(0, 6).join(", ") : String(detail);
        switch (root.blocked) {
        case "needed":
            return Translation.tr("Other installed packages need it: %1").arg(names);
        case "protected":
            return Translation.tr("Removing it would also remove parts of the desktop: %1").arg(names);
        case "shared":
            return Translation.tr("Its folder also holds other programs: %1").arg(names);
        case "declared":
            return Translation.tr("It comes from your Nix configuration. Remove it there and rebuild.");
        case "image":
            return Translation.tr("It is part of the system image and can't be removed on its own.");
        case "missing":
            return Translation.tr("It is no longer installed.");
        default:
            return names.length > 0 ? names : Translation.tr("The package manager couldn't work out how to remove it.");
        }
    }

    component Caption: StyledText {
        Layout.fillWidth: true
        Layout.topMargin: ClockStyle.gapSmall
        Layout.leftMargin: ClockStyle.gapTiny
        font.pixelSize: ClockStyle.textSmall
        font.variableAxes: ProgramsStyle.axesBold
        color: ClockStyle.colOnSurfaceVariant
        elide: Text.ElideRight
    }

    // A filled row: icon in a shape, small caption, value. Rows of a group share its corners.
    component Row: Rectangle {
        id: row
        property string symbol: ""
        property int shapeKind: MaterialShape.Shape.Cookie7Sided
        property string caption: ""
        property string value: ""
        property int valueLines: 1
        default property alias trailing: trailingRow.data

        Layout.fillWidth: true
        implicitHeight: Math.max(58, rowText.implicitHeight + 20)
        radius: ClockStyle.radiusSmall
        color: ClockStyle.colField

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            MaterialShapeWrappedMaterialSymbol {
                visible: row.symbol.length > 0
                text: row.symbol
                iconSize: 18
                padding: 9
                shape: row.shapeKind
                color: ClockStyle.colPrimaryContainer
                colSymbol: ClockStyle.colOnPrimaryContainer
            }

            ColumnLayout {
                id: rowText
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: row.caption
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.variableAxes: ProgramsStyle.axesBold
                    color: ClockStyle.colOnSurfaceVariant
                }

                StyledText {
                    Layout.fillWidth: true
                    text: row.value
                    textFormat: Text.PlainText
                    wrapMode: row.valueLines > 1 ? Text.WrapAnywhere : Text.NoWrap
                    maximumLineCount: row.valueLines
                    elide: Text.ElideRight
                    font.family: ClockStyle.fontMain
                    font.pixelSize: ClockStyle.textNormal
                    font.variableAxes: ProgramsStyle.axesMedium
                    color: ClockStyle.colOnSurface
                }
            }

            RowLayout {
                id: trailingRow
                spacing: 2
            }
        }
    }

    // ── The program ─────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: ClockStyle.gapTiny
        spacing: ClockStyle.gapLarge

        ProgramIcon {
            program: root.program
            size: 72
        }

        StyledText {
            Layout.fillWidth: true
            text: root.program?.comment || ProgramsStyle.kindOf(root.program).label
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            font.pixelSize: ClockStyle.textNormal
            color: ClockStyle.colOnSurfaceVariant
        }
    }

    Row {
        Layout.topMargin: ClockStyle.gapTiny
        symbol: ProgramsStyle.kindOf(root.program).icon
        shapeKind: MaterialShape.Shape.Cookie4Sided
        caption: Translation.tr("Install type")
        value: {
            const parts = [ProgramsStyle.kindOf(root.program).label];
            if (root.program?.package)
                parts.push(root.program.package);
            return parts.join(" · ");
        }
    }

    Row {
        symbol: "folder"
        shapeKind: MaterialShape.Shape.Clover4Leaf
        caption: Translation.tr("Path")
        value: ProgramsStyle.shortPath(root.program?.path ?? "")
        valueLines: 3

        ClockCardAction {
            symbol: "content_copy"
            tip: Translation.tr("Copy path")
            onClicked: Quickshell.clipboardText = root.program.path
        }
    }

    Row {
        visible: (root.program?.size ?? 0) > 0 || (root.program?.installed ?? 0) > 0
        symbol: "hard_drive"
        shapeKind: MaterialShape.Shape.Sunny
        caption: Translation.tr("Size and install date")
        value: [ProgramsStyle.bytes(root.program?.size ?? 0),
            root.program?.installed > 0 ? new Date(root.program.installed * 1000).toLocaleDateString(Qt.locale(), Locale.ShortFormat) : ""]
            .filter(Boolean).join(" · ")
    }

    // ── What uninstalling does ──────────────────────────────────────────
    RowLayout {
        visible: root.plan === null || root.removing
        Layout.fillWidth: true
        Layout.topMargin: ClockStyle.gapLarge
        spacing: ClockStyle.gap

        Loader {
            active: parent.visible
            sourceComponent: MaterialLoadingIndicator {
                implicitSize: 40
            }
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: !root.removing ? Translation.tr("Checking what would be removed…")
                : ProgramsService.step === "clean" ? Translation.tr("Cleaning up files…")
                : Translation.tr("Uninstalling… You may be asked for your password.")
            font.pixelSize: ClockStyle.textNormal
            color: ClockStyle.colOnSurfaceVariant
        }
    }

    Rectangle {
        visible: root.blocked.length > 0 && !root.removing
        Layout.fillWidth: true
        Layout.topMargin: ClockStyle.gapSmall
        implicitHeight: blockedColumn.implicitHeight + 28
        radius: ClockStyle.radiusNormal
        color: ClockStyle.colTertiaryContainer

        ColumnLayout {
            id: blockedColumn
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 14
            }
            spacing: 4

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Can't be uninstalled from here")
                wrapMode: Text.Wrap
                font.pixelSize: ClockStyle.textNormal
                font.variableAxes: ProgramsStyle.axesBold
                color: ClockStyle.colOnTertiaryContainer
            }

            StyledText {
                Layout.fillWidth: true
                text: root.blockedText()
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: ClockStyle.textSmall
                color: ClockStyle.colOnTertiaryContainer
            }
        }
    }

    Caption {
        visible: planBody.visible && root.removes.length > 0
        text: Translation.tr("Packages removed with it (%1)").arg(root.removes.length)
    }

    ColumnLayout {
        id: planBody
        visible: root.plan !== null && root.blocked.length === 0 && !root.removing
        Layout.fillWidth: true
        spacing: ClockStyle.gapSmall

        Rectangle {
            visible: root.removes.length > 0
            Layout.fillWidth: true
            implicitHeight: packagesText.implicitHeight + 24
            radius: ClockStyle.radiusSmall
            color: ClockStyle.colField

            StyledText {
                id: packagesText
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 12
                }
                text: root.removes.join(", ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: ClockStyle.textSmall
                color: ClockStyle.colOnSurface
            }
        }

        Caption {
            visible: (root.program?.also ?? []).length > 0
            text: Translation.tr("Also in the same install")
        }

        StyledText {
            visible: (root.program?.also ?? []).length > 0
            Layout.fillWidth: true
            Layout.leftMargin: ClockStyle.gapTiny
            text: (root.program?.also ?? []).join(", ")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: ClockStyle.textSmall
            color: ClockStyle.colOnSurface
        }

        Caption {
            visible: root.files.length > 0
            text: Translation.tr("Files removed")
        }

        ColumnLayout {
            visible: root.files.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: ClockStyle.gapTiny
            spacing: 4

            Repeater {
                model: root.files

                StyledText {
                    required property var modelData
                    Layout.fillWidth: true
                    text: ProgramsStyle.shortPath(modelData.path)
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    font.pixelSize: ClockStyle.textSmall
                    color: ClockStyle.colOnSurface
                }
            }
        }

        Caption {
            visible: root.leftovers.length > 0
            text: Translation.tr("Settings and data to remove too")
        }

        Repeater {
            model: root.leftovers

            ClockFormToggle {
                required property var modelData
                symbol: modelData.kind === "config" ? "tune" : modelData.kind === "cache" ? "cached" : "database"
                shapeKind: modelData.kind === "config" ? MaterialShape.Shape.Cookie6Sided
                    : modelData.kind === "cache" ? MaterialShape.Shape.SoftBurst : MaterialShape.Shape.Puffy
                label: ProgramsStyle.shortPath(modelData.path)
                description: [modelData.kind === "config" ? Translation.tr("Settings")
                    : modelData.kind === "cache" ? Translation.tr("Cache") : Translation.tr("Data"),
                    ProgramsStyle.bytes(modelData.size)].filter(Boolean).join(" · ")
                checked: !root.keep.includes(modelData.path)
                onToggled: on => root.keep = on ? root.keep.filter(p => p !== modelData.path) : root.keep.concat([modelData.path])
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: ClockStyle.gapTiny
            Layout.topMargin: ClockStyle.gapTiny
            text: {
                if (root.plan?.handoff)
                    return Translation.tr("Steam opens and asks you to confirm.");
                if (root.program?.kind === "shortcut" || root.program?.kind === "webapp")
                    return Translation.tr("Only this launcher is removed. The program it opens stays installed.");
                const lines = [];
                if (root.files.some(f => !f.root) || root.chosen.some(l => l.kind !== "cache"))
                    lines.push(Translation.tr("Files from your home folder go to the trash."));
                if (root.files.some(f => f.root))
                    lines.push(Translation.tr("Files outside it are deleted for good."));
                return lines.join(" ");
            }
            visible: text.length > 0
            wrapMode: Text.Wrap
            font.pixelSize: ClockStyle.textSmall
            color: ClockStyle.colSubtext
        }
    }

    actions: [
        ClockSheetAction {
            label: Translation.tr("Cancel")
            visible: !root.removing
            onClicked: root.close()
        },
        ClockSheetAction {
            primary: true
            danger: true
            symbol: root.plan?.needsPassword ? "lock" : "delete"
            label: root.removing ? Translation.tr("Uninstalling…") : Translation.tr("Uninstall")
            enabled: root.plan !== null && root.blocked.length === 0 && !ProgramsService.busy
            onClicked: ProgramsService.uninstall(root.program, root.chosen.map(l => l.path))
        }
    ]
}

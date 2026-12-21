pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeToolbarTiers.js" as TeToolbarTiers

/**
 * Responsive Material 3 Expressive toolbar with 4 width tiers (§8.2 Spec · Toolbar).
 */
Rectangle {
    id: root

    required property TeStore store
    property bool firstTabActive: true
    property bool canUndo: false
    property bool canRedo: false

    signal undoRequested()
    signal redoRequested()

    // Settled width avoids reflow jitter during resize/mode animations (§8.2)
    property real settledWidth: width
    onWidthChanged: settleTimer.restart()

    Timer {
        id: settleTimer
        interval: 60
        repeat: false
        onTriggered: root.settledWidth = root.width
    }

    readonly property var tierInfo: TeToolbarTiers.computeTier(
        root.settledWidth > 0 ? root.settledWidth : root.width,
        root.store.settings.toolbarLabels
    )
    readonly property TeDocument doc: root.store.activeDoc
    readonly property string effectiveMode: TeToolbarTiers.effectiveModeForTier(
        doc ? doc.mode : "write",
        tierInfo
    )
    readonly property bool formattingEnabled: Boolean(doc && !doc.isEmptyTab && !doc.readOnly && effectiveMode !== "read")

    // Expose pill geometry so TeGoTo anchors right under it
    readonly property real pathPillX: tierInfo.twoRows ? row1Pill.x + 10 : singlePill.x + 10

    implicitHeight: tierInfo.twoRows ? 116 : TeStyle.toolbarHeight
    color: TeStyle.colPane
    topLeftRadius: (root.firstTabActive && !root.store.focusMode) ? 0 : TeStyle.radiusToolbar
    topRightRadius: TeStyle.radiusToolbar
    bottomLeftRadius: TeStyle.radiusToolbar
    bottomRightRadius: TeStyle.radiusToolbar

    Behavior on topLeftRadius {
        enabled: !TeStyle.reducedMotion
        animation: TeStyle.motionFast.numberAnimation.createObject(this)
    }

    readonly property var modeItems: {
        const list = [
            { id: "write", icon: "edit", label: Translation.tr("Write"), tooltip: Translation.tr("Write (Ctrl+1)") }
        ];
        if (root.tierInfo.allowSplit)
            list.push({ id: "split", icon: "vertical_split", label: Translation.tr("Split"), tooltip: Translation.tr("Split (Ctrl+2)") });
        list.push({ id: "read", icon: "chrome_reader_mode", label: Translation.tr("Read"), tooltip: Translation.tr("Read (Ctrl+3)") });
        return list;
    }

    readonly property var primaryFormatItems: [
        { id: "heading", icon: "title", tip: Translation.tr("Heading (Ctrl+Shift+H)") },
        { id: "bold", icon: "format_bold", tip: Translation.tr("Bold (Ctrl+B)") },
        { id: "italic", icon: "format_italic", tip: Translation.tr("Italic (Ctrl+I)") },
        { id: "link", icon: "link", tip: Translation.tr("Insert link (Ctrl+K)") }
    ]

    readonly property var secondaryFormatItems: [
        { id: "code", icon: "code", tip: Translation.tr("Code (Ctrl+E)") },
        { id: "bullet", icon: "format_list_bulleted", tip: Translation.tr("Bullet list") },
        { id: "checklist", icon: "checklist", tip: Translation.tr("Checklist") }
    ]

    // ── Single-row layout (Wide / Medium / Narrow) ──────────────────────
    RowLayout {
        visible: !root.tierInfo.twoRows
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 8

        TeButtonGroup {
            items: [
                { icon: "undo", tooltip: Translation.tr("Undo (Ctrl+Z)"), enabled: root.canUndo, action: () => root.undoRequested() },
                { icon: "redo", tooltip: Translation.tr("Redo (Ctrl+Shift+Z)"), enabled: root.canRedo, action: () => root.redoRequested() }
            ]
        }

        TePathPill {
            id: singlePill
            store: root.store
            showFolder: root.tierInfo.showFolderInPill
            showHeading: root.tierInfo.showHeadingInPill
            Layout.fillWidth: true
            Layout.minimumWidth: 200
        }

        TeIconButton {
            symbol: "search"
            iconSize: 22
            variant: root.store.findOpen ? "tonal" : "control"
            tooltip: Translation.tr("Find (Ctrl+F)")
            onClicked: root.store.findOpen ? root.store.closeFind() : root.store.openFind(false)
        }

        Row {
            visible: root.tierInfo.showPrimaryFormat
            spacing: 2
            Repeater {
                model: root.primaryFormatItems
                delegate: TeIconButton {
                    required property var modelData
                    symbol: modelData.icon
                    iconSize: 22
                    variant: "ghost"
                    implicitWidth: TeStyle.formatButtonWidth
                    implicitHeight: TeStyle.controlHeight
                    enabled: root.formattingEnabled
                    tooltip: modelData.tip
                    onClicked: {
                        if (root.doc)
                            root.store.formatActionRequested(root.doc.docId, modelData.id);
                    }
                }
            }
        }

        Row {
            visible: root.tierInfo.showSecondaryFormat
            spacing: 2
            Repeater {
                model: root.secondaryFormatItems
                delegate: TeIconButton {
                    required property var modelData
                    symbol: modelData.icon
                    iconSize: 22
                    variant: "ghost"
                    implicitWidth: TeStyle.formatButtonWidth
                    implicitHeight: TeStyle.controlHeight
                    enabled: root.formattingEnabled
                    tooltip: modelData.tip
                    onClicked: {
                        if (root.doc)
                            root.store.formatActionRequested(root.doc.docId, modelData.id);
                    }
                }
            }
        }

        TeIconButton {
            symbol: "more_horiz"
            iconSize: 22
            variant: root.store.moreMenuOpen ? "tonal" : "ghost"
            tooltip: Translation.tr("More formatting")
            onClicked: {
                root.store.saveMenuOpen = false;
                root.store.moreMenuOpen = !root.store.moreMenuOpen;
            }
        }

        TeSegmented {
            items: root.modeItems
            currentId: root.effectiveMode
            iconsOnly: root.tierInfo.segmentedIconsOnly
            onSelected: modeId => {
                if (root.doc)
                    root.store.setMode(root.doc.docId, modeId);
            }
        }

        TeSplitButton {
            icon: "save"
            label: Translation.tr("Save")
            tooltip: Translation.tr("Save (Ctrl+S)")
            menuTooltip: Translation.tr("Save & export options")
            iconsOnly: root.tierInfo.saveIconsOnly
            menuOpen: root.store.saveMenuOpen
            primaryEnabled: Boolean(root.doc && !root.doc.isEmptyTab && root.doc.state !== "Loading")
            onPrimaryClicked: {
                if (root.doc)
                    root.store.requestSave(root.doc.docId);
            }
            onMenuClicked: {
                root.store.moreMenuOpen = false;
                root.store.saveMenuOpen = !root.store.saveMenuOpen;
            }
        }

        TeIconButton {
            visible: root.tierInfo.showSettingsInBar
            symbol: "settings"
            iconSize: 22
            variant: root.store.settingsTabActive ? "tonal" : "control"
            tooltip: Translation.tr("Settings (Ctrl+,)")
            onClicked: root.store.openSettingsTab()
        }
    }

    // ── Two-row layout (Compact < 700 px) ───────────────────────────────
    ColumnLayout {
        visible: root.tierInfo.twoRows
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TePathPill {
                id: row1Pill
                store: root.store
                showFolder: false
                showHeading: false
                Layout.fillWidth: true
                Layout.minimumWidth: 160
            }

            TeIconButton {
                symbol: "search"
                iconSize: 22
                variant: root.store.findOpen ? "tonal" : "control"
                tooltip: Translation.tr("Find (Ctrl+F)")
                onClicked: root.store.findOpen ? root.store.closeFind() : root.store.openFind(false)
            }

            TeIconButton {
                symbol: "more_horiz"
                iconSize: 22
                variant: root.store.moreMenuOpen ? "tonal" : "ghost"
                tooltip: Translation.tr("More")
                onClicked: {
                    root.store.saveMenuOpen = false;
                    root.store.moreMenuOpen = !root.store.moreMenuOpen;
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TeButtonGroup {
                items: [
                    { icon: "undo", tooltip: Translation.tr("Undo (Ctrl+Z)"), enabled: root.canUndo, action: () => root.undoRequested() },
                    { icon: "redo", tooltip: Translation.tr("Redo (Ctrl+Shift+Z)"), enabled: root.canRedo, action: () => root.redoRequested() }
                ]
            }

            Item { Layout.fillWidth: true }

            TeSegmented {
                items: root.modeItems
                currentId: root.effectiveMode
                iconsOnly: true
                onSelected: modeId => {
                    if (root.doc)
                        root.store.setMode(root.doc.docId, modeId);
                }
            }

            TeSplitButton {
                icon: "save"
                label: Translation.tr("Save")
                tooltip: Translation.tr("Save (Ctrl+S)")
                menuTooltip: Translation.tr("Save & export options")
                iconsOnly: true
                menuOpen: root.store.saveMenuOpen
                primaryEnabled: Boolean(root.doc && !root.doc.isEmptyTab && root.doc.state !== "Loading")
                onPrimaryClicked: {
                    if (root.doc)
                        root.store.requestSave(root.doc.docId);
                }
                onMenuClicked: {
                    root.store.moreMenuOpen = false;
                    root.store.saveMenuOpen = !root.store.saveMenuOpen;
                }
            }
        }
    }
}

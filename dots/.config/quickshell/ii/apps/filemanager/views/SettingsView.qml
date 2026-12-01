pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Dedicated M3E Settings page (loc === "settings") mounted lazily in PanesHost.
 * Material 3 Expressive segmented grouped list: no borders, no nested cards,
 * expressive corner radii (outer 22px / inner 6px), aligned leading icons & trailing controls.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0

    property int thumbBytes: 0
    property int thumbCount: 0
    property bool clearingCache: false
    property bool rebuildingHelper: false
    property string rebuildMsg: ""

    function refreshCacheStats(): void {
        FileManagerService.getThumbCacheStats(res => {
            if (res && res.ok) {
                root.thumbBytes = Number(res.bytes ?? 0);
                root.thumbCount = Number(res.count ?? 0);
            }
        });
    }

    Component.onCompleted: root.refreshCacheStats()

    component ShortcutPill: Rectangle {
        required property var modelData
        readonly property string caption: String(modelData ?? "")
        implicitHeight: 28
        implicitWidth: pillText.implicitWidth + 18
        radius: Math.round(9 * Appearance.rounding.scale)
        color: FileManagerStyle.colSurfaceHigh

        StyledText {
            id: pillText
            anchors.centerIn: parent
            text: parent.caption
            font.pixelSize: 12
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesCondensed
            color: FileManagerStyle.colOnSurface
        }
    }

    component SettingsSectionHeader: RowLayout {
        property string label: ""
        property string icon: ""
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.bottomMargin: 4
        Layout.leftMargin: 6
        spacing: 8

        MaterialSymbol {
            visible: parent.icon.length > 0
            text: parent.icon
            iconSize: 16
            color: FileManagerStyle.colPrimary
            Layout.alignment: Qt.AlignVCenter
        }

        StyledText {
            text: parent.label
            font.pixelSize: 12
            font.weight: Font.Bold
            font.letterSpacing: 0.6
            font.variableAxes: FileManagerStyle.axesRound
            color: FileManagerStyle.colPrimary
            Layout.alignment: Qt.AlignVCenter
        }
    }

    component SettingsRow: Rectangle {
        id: rowRoot
        property string icon: ""
        property string title: ""
        property string subtitle: ""
        property color subtitleColor: FileManagerStyle.colSubtext
        property string position: "single" // "single" | "top" | "middle" | "bottom"
        property bool accentIcon: false
        default property alias trailing: trailingSlot.data

        readonly property real outerR: Math.round(22 * Appearance.rounding.scale)
        readonly property real innerR: Math.round(6 * Appearance.rounding.scale)

        Layout.fillWidth: true
        implicitHeight: Math.max(64, rowLayout.implicitHeight + 24)
        topLeftRadius: (position === "single" || position === "top") ? outerR : innerR
        topRightRadius: (position === "single" || position === "top") ? outerR : innerR
        bottomLeftRadius: (position === "single" || position === "bottom") ? outerR : innerR
        bottomRightRadius: (position === "single" || position === "bottom") ? outerR : innerR
        color: FileManagerStyle.colSurface

        RowLayout {
            id: rowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 14

            Rectangle {
                visible: rowRoot.icon.length > 0
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                Layout.alignment: Qt.AlignVCenter
                radius: Math.round(13 * Appearance.rounding.scale)
                color: rowRoot.accentIcon
                    ? FileManagerStyle.colPrimaryContainer
                    : FileManagerStyle.colSurfaceHigh

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: rowRoot.icon
                    iconSize: 20
                    color: rowRoot.accentIcon
                        ? FileManagerStyle.colOnPrimaryContainer
                        : FileManagerStyle.colOnSurfaceVariant
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: rowRoot.title
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: rowRoot.subtitle.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: rowRoot.subtitle
                    font.pixelSize: 12
                    color: rowRoot.subtitleColor
                }
            }

            RowLayout {
                id: trailingSlot
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                spacing: 8
            }
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentWrap.implicitHeight + 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        TouchpadScrollHandler {
            flickable: scroll
            forceEnabled: root.store ? root.store.smoothScroll : true
            bounce: true
        }

        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentWrap
            width: Math.min(820, parent.width - 56)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 28
            spacing: 14

            // ── Expressive Page Hero ────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heroRow.implicitHeight + 36
                radius: Math.round(28 * Appearance.rounding.scale)
                color: FileManagerStyle.colSurfaceLow

                RowLayout {
                    id: heroRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 22
                    anchors.rightMargin: 22
                    spacing: 16

                    Item {
                        Layout.preferredWidth: 54
                        Layout.preferredHeight: 54
                        Layout.alignment: Qt.AlignVCenter

                        MaterialShape {
                            anchors.fill: parent
                            shape: MaterialShape.Shape.Cookie7Sided
                            color: FileManagerStyle.colPrimaryContainer
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "tune"
                            iconSize: 26
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Settings")
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDisplay
                            color: FileManagerStyle.colOnSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: Translation.tr("Preferences, startup behavior, per-folder view memory, and backend tools")
                            font.pixelSize: 13
                            color: FileManagerStyle.colSubtext
                        }
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 30
                        implicitWidth: badgeRow.implicitWidth + 20
                        radius: 15
                        color: FileManagerService.usingNativeHelper
                            ? FileManagerStyle.colTertiaryContainer
                            : FileManagerStyle.colSurfaceHigh

                        Row {
                            id: badgeRow
                            anchors.centerIn: parent
                            spacing: 6

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: FileManagerService.usingNativeHelper ? "bolt" : "terminal"
                                iconSize: 15
                                color: FileManagerService.usingNativeHelper
                                    ? FileManagerStyle.colOnTertiaryContainer
                                    : FileManagerStyle.colOnSurfaceVariant
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: FileManagerService.usingNativeHelper
                                    ? Translation.tr("C++17 Native")
                                    : Translation.tr("Python Fallback")
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerService.usingNativeHelper
                                    ? FileManagerStyle.colOnTertiaryContainer
                                    : FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }

            // ── Section: Startup & Navigation ───────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "explore"
                    label: Translation.tr("STARTUP & NAVIGATION")
                }

                SettingsRow {
                    position: "top"
                    icon: "history"
                    title: Translation.tr("Continue where you left off")
                    subtitle: Translation.tr("Reopen the last visited folder or page when launching File Manager")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.continueLastLocation
                        onClicked: {
                            root.store.continueLastLocation = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "view_quilt"
                    title: Translation.tr("Remember view & sort per folder")
                    subtitle: Translation.tr("Each folder keeps its own grid/list mode, sort order, and item size")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.rememberFolderView
                        onClicked: {
                            root.store.rememberFolderView = checked;
                            root.store.scheduleSave();
                        }
                    }
                }
            }

            // ── Section: Appearance & Files ─────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "palette"
                    label: Translation.tr("APPEARANCE & FILES")
                }

                SettingsRow {
                    position: "top"
                    icon: "grid_view"
                    title: Translation.tr("Default folder view")
                    subtitle: Translation.tr("Layout used when opening a folder for the first time")

                    M3EChip {
                        Layout.alignment: Qt.AlignVCenter
                        label: Translation.tr("Grid")
                        symbol: "grid_view"
                        selected: root.store.defaultView === "grid"
                        onClicked: {
                            root.store.defaultView = "grid";
                            root.store.scheduleSave();
                        }
                    }

                    M3EChip {
                        Layout.alignment: Qt.AlignVCenter
                        label: Translation.tr("List")
                        symbol: "view_list"
                        selected: root.store.defaultView === "list"
                        onClicked: {
                            root.store.defaultView = "list";
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "swipe_vertical"
                    title: Translation.tr("Smooth kinetic scrolling")
                    subtitle: Translation.tr("Enable inertia and rubber-band bounce on touchpad and wheel scroll")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.smoothScroll
                        onClicked: {
                            root.store.smoothScroll = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "visibility"
                    title: Translation.tr("Show hidden files")
                    subtitle: Translation.tr("Display dotfiles and hidden directories by default")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.showHidden
                        onClicked: root.store.toggleHidden()
                    }
                }
            }

            // ── Section: Performance & Backend ──────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "speed"
                    label: Translation.tr("PERFORMANCE & BACKEND")
                }

                SettingsRow {
                    position: "top"
                    icon: "photo_library"
                    title: Translation.tr("Thumbnail cache")
                    subtitle: `${Fmt.fmtSize(root.thumbBytes)} · ${root.thumbCount} ${Translation.tr("files")}`

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        buttonRadius: 19
                        padding: 0
                        enabled: !root.clearingCache
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        onClicked: {
                            root.clearingCache = true;
                            FileManagerService.clearThumbCache(() => {
                                root.clearingCache = false;
                                root.refreshCacheStats();
                                root.store.showToast(Translation.tr("Thumbnail cache cleared"), "cleaning_services", "", null);
                            });
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.clearingCache ? Translation.tr("Clearing...") : Translation.tr("Clear cache")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "memory"
                    accentIcon: !!FileManagerService.usingNativeHelper
                    title: Translation.tr("Native C++ helper")
                    subtitle: root.rebuildMsg.length > 0
                        ? root.rebuildMsg
                        : (FileManagerService.usingNativeHelper
                            ? Translation.tr("Active (fast C++17 backend)")
                            : Translation.tr("Python fallback active"))
                    subtitleColor: FileManagerService.usingNativeHelper
                        ? FileManagerStyle.colPrimary
                        : FileManagerStyle.colSubtext

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        buttonRadius: 19
                        padding: 0
                        enabled: !root.rebuildingHelper
                        colBackground: FileManagerStyle.colPrimaryContainer
                        colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
                        onClicked: {
                            root.rebuildingHelper = true;
                            root.rebuildMsg = "";
                            FileManagerService.rebuildHelper(res => {
                                root.rebuildingHelper = false;
                                root.rebuildMsg = res && res.ok
                                    ? Translation.tr("Rebuilt successfully")
                                    : String(res?.error ?? Translation.tr("Build failed"));
                            });
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.rebuildingHelper ? Translation.tr("Building...") : Translation.tr("Rebuild")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }
                }
            }

            // ── Section: Saved Network Servers ──────────────────────────
            ColumnLayout {
                visible: (root.store.savedServers ?? []).length > 0
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "dns"
                    label: Translation.tr("SAVED NETWORK SERVERS")
                }

                Repeater {
                    model: root.store.savedServers ?? []
                    delegate: SettingsRow {
                        required property var modelData
                        required property int index
                        readonly property int totalCount: (root.store.savedServers ?? []).length
                        position: totalCount <= 1 ? "single" : (index === 0 ? "top" : (index === totalCount - 1 ? "bottom" : "middle"))
                        icon: modelData.protocol === "sftp" ? "terminal" : "lan"
                        title: String(modelData.label || modelData.uri || "")
                        subtitle: String(modelData.uri || "")

                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            buttonRadius: 19
                            padding: 0
                            colBackground: FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colErrorContainer
                            onClicked: root.store.removeSavedServer(modelData.uri)
                            contentItem: MaterialSymbol {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "delete"
                                iconSize: 18
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }

            // ── Section: Keyboard & mouse shortcuts (always last) ──────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Repeater {
                    model: [
                        {
                            header: "FILES & FOLDERS", icon: "folder_open", rows: [
                                { icon: "undo", title: "Undo last action", subtitle: "Reverses the last rename, move, copy, duplicate or trash action.", keys: ["Ctrl+Z"] },
                                { icon: "drive_file_rename_outline", title: "Rename", subtitle: "Rename the single selected item in place.", keys: ["F2", "Ctrl+R"] },
                                { icon: "file_copy", title: "Duplicate", subtitle: "Copy the selection next to the originals.", keys: ["Ctrl+D"] },
                                { icon: "delete", title: "Move to trash", subtitle: "Send the selection to XDG Trash (undoable).", keys: ["Delete"] },
                                { icon: "create_new_folder", title: "New folder", subtitle: "Create a folder in the current location.", keys: ["Ctrl+Shift+N"] },
                                { icon: "select_all", title: "Select all", subtitle: "Select every visible item.", keys: ["Ctrl+A"] },
                                { icon: "content_copy", title: "Copy", subtitle: "Copy the selection to the internal clipboard.", keys: ["Ctrl+C"] },
                                { icon: "content_cut", title: "Cut", subtitle: "Cut the selection for a move on paste.", keys: ["Ctrl+X"] },
                                { icon: "content_paste", title: "Paste", subtitle: "Paste the clipboard into the current folder.", keys: ["Ctrl+V"] },
                                { icon: "open_in_new", title: "Open", subtitle: "Open the selected item.", keys: ["Enter"] },
                                { icon: "close", title: "Clear selection", subtitle: "Deselect all items.", keys: ["Esc"] }
                            ]
                        },
                        {
                            header: "TABS, PANES & NAVIGATION", icon: "tab", rows: [
                                { icon: "tab", title: "New tab", subtitle: "Open a new tab at Home.", keys: ["Ctrl+T"] },
                                { icon: "tab_close", title: "Close tab", subtitle: "Close the current tab.", keys: ["Ctrl+W", "Middle click"] },
                                { icon: "splitscreen_right", title: "Split view", subtitle: "Toggle the dual-pane layout.", keys: ["Ctrl+S"] },
                                { icon: "arrow_back", title: "Go back", subtitle: "Return to the previous saved page of the focused pane.", keys: ["Alt+Left", "Backspace", "Mouse back"] },
                                { icon: "arrow_forward", title: "Go forward", subtitle: "Proceed to the next saved page of the focused pane.", keys: ["Alt+Right", "Mouse forward"] },
                                { icon: "arrow_upward", title: "Parent folder", subtitle: "Navigate to the parent folder.", keys: ["Alt+Up"] },
                                { icon: "search", title: "Focus search", subtitle: "Jump to the search field.", keys: ["Ctrl+F"] },
                                { icon: "edit_location", title: "Edit location", subtitle: "Type a path directly in the breadcrumb.", keys: ["Ctrl+L"] },
                                { icon: "info", title: "Properties", subtitle: "Show item properties in the details panel.", keys: ["Alt+Enter"] }
                            ]
                        },
                        {
                            header: "MOUSE & POINTER", icon: "mouse", rows: [
                                { icon: "menu", title: "Context menu", subtitle: "Open the grouped actions menu.", keys: ["Right click"] },
                                { icon: "select_all", title: "Marquee select", subtitle: "Drag on empty space to select a group of items.", keys: ["Left drag"] },
                                { icon: "add", title: "Add to selection", subtitle: "Hold Ctrl while clicking or dragging to extend the selection.", keys: ["Ctrl + click"] }
                            ]
                        }
                    ]

                    delegate: ColumnLayout {
                        required property var modelData
                        property var group: modelData
                        Layout.fillWidth: true
                        spacing: 3

                        SettingsSectionHeader {
                            icon: group.icon
                            label: Translation.tr(group.header)
                        }

                        Repeater {
                            model: group.rows

                            delegate: SettingsRow {
                                required property var modelData
                                required property int index
                                property var row: modelData
                                position: group.rows.length <= 1 ? "single" : (index === 0 ? "top" : (index === group.rows.length - 1 ? "bottom" : "middle"))
                                icon: row.icon
                                title: Translation.tr(row.title)
                                subtitle: Translation.tr(row.subtitle)

                                RowLayout {
                                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                    spacing: 6

                                    Repeater {
                                        model: row.keys
                                        delegate: ShortcutPill {}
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

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

/**
 * Settings -> Hyprland -> Shortcuts.
 *
 * Every keyboard shortcut, filed under the cheatsheet's categories. A shortcut can be changed
 * wherever it was written: the compositor's own files are never edited, so replacing a stock
 * shortcut writes a release of that key followed by a new bind into the block at the end of
 * custom/keybinds.lua, which loads afterwards.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Shortcuts")
    subtitle: HyprlandBinds.ready ? Translation.tr("%1 shortcuts").arg(HyprlandBinds.listed.length)
        : Translation.tr("Reading the config files…")

    readonly property bool advanced: Config.options.hyprland.advancedSettings
    property bool showEverything: false

    readonly property string query: search.text.trim().toLowerCase()

    /// The category on screen. "" is all of them; until one is picked the first is shown,
    /// because building every row at once is what used to make this page slow to open.
    property string pickedCategory: "\n"
    readonly property var groups: HyprlandBinds.grouped(HyprlandBinds.listed.concat(HyprlandBinds.unnamed))
    readonly property string category: page.pickedCategory !== "\n" ? page.pickedCategory
        : (page.groups[0]?.name ?? "")

    readonly property var allRows: {
        const out = [];
        for (const group of page.groups)
            for (const row of group.rows) out.push({ "row": row, "category": group.name });
        return out;
    }

    function listed(row: var): bool {
        return page.showEverything || HyprlandBinds.isListed(row);
    }

    /// Index in allRows -> place on screen. A search looks through every category. Rows are
    /// hidden rather than rebuilt: a hundred delegates per keystroke was most of what typing in
    /// the search box used to cost.
    readonly property var places: {
        const out = {};
        let count = 0;
        page.allRows.forEach((entry, index) => {
            const shown = page.listed(entry.row) && (page.query !== ""
                ? HyprlandBinds.matches(entry.row, page.query)
                : page.category === "" || entry.category === page.category);
            if (shown) out[index] = count++;
        });
        return out;
    }
    readonly property int shownCount: Object.keys(page.places).length
    readonly property int listColumns: page.wide ? 2 : 1

    readonly property var shellApps: [
        { "key": "N", "icon": "note_stack", "name": Translation.tr("Notes"),
          "globals": ["notesOpen", "notesToggle"], "about": "Shell: Open Notes" },
        { "key": "K", "icon": "calculate", "name": Translation.tr("Calculator"),
          "globals": ["calculatorAppToggle", "calculatorAppOpen"], "about": "Shell: Toggle Calculator" },
        { "key": "U", "icon": "apps", "name": Translation.tr("Programs"),
          "globals": ["programsAppToggle", "programsAppOpen"], "about": "Shell: Toggle Programs" },
        { "key": "H", "icon": "monitoring", "name": Translation.tr("System Monitor"),
          "globals": ["monitorAppToggle", "monitorAppOpen"], "about": "Shell: Toggle System Monitor" },
        { "key": "J", "icon": "phonelink_ring", "name": "ii tools",
          "globals": ["iiToolsAppToggle", "iiToolsAppOpen"], "about": "Shell: Toggle ii tools" },
        { "key": "W", "icon": "partly_cloudy_day", "name": Translation.tr("Weather"),
          "globals": ["weatherAppToggle", "weatherAppOpen"], "about": "Shell: Toggle Weather" },
        { "key": "T", "icon": "alarm", "name": Translation.tr("Clock"),
          "globals": ["clockOpen", "clockToggle"], "about": "Shell: Open Clock" },
        { "key": "M", "icon": "mail", "name": Translation.tr("Email"),
          "globals": ["emailOpen"], "about": "Shell: Open Email" },
        { "key": "C", "icon": "calendar_month", "name": Translation.tr("Calendar"),
          "globals": ["calendarOpen"], "about": "Shell: Open Calendar" },
        { "key": "G", "icon": "photo_library", "name": Translation.tr("Gallery"),
          "globals": ["galleryOpen"], "about": "Shell: Open Gallery" },
        { "key": "L", "icon": "movie", "name": Translation.tr("Video"),
          "globals": ["videoOpen"], "about": "Shell: Open Video" },
        { "key": "V", "icon": "photo_camera", "name": Translation.tr("Camera"),
          "globals": ["cameraOpen"], "about": "Shell: Open Camera" },
        { "key": "Y", "icon": "music_note", "name": Translation.tr("Music"),
          "globals": ["musicOpen"], "about": "Shell: Open Music" },
        { "key": "F", "icon": "folder_open", "name": Translation.tr("File Manager"),
          "globals": ["fileManagerOpen"], "about": "Shell: Open File Manager" }
    ]

    function openEditor() {
        HyprNavigation.open(page, Qt.resolvedUrl("HyprBindEditorPage.qml"));
    }

    function edit(row: var) {
        HyprlandBinds.beginEdit(row);
        page.openEditor();
    }

    /// Something elsewhere in the shell asked for a shortcut - a routine's trigger, so far. The
    /// draft is already filled in; all this has to do is show it.
    function takePendingEditor() {
        if (HyprlandBinds.takePendingEditor())
            page.openEditor();
    }

    // Deferred: opening walks up the parent chain, and on the first frame of a page that has
    // only just been loaded there is not yet a chain to walk.
    Component.onCompleted: Qt.callLater(page.takePendingEditor)

    // A second request arrives while this page is already built, so it never reaches the line above.
    Connections {
        target: HyprlandBinds
        function onPendingEditorChanged() {
            page.takePendingEditor();
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: page.width >= 560 ? 2 : 1
        columnSpacing: 8
        rowSpacing: 8

        HyprSearchField {
            id: search
            placeholderText: Translation.tr("Search by name, key or command")
        }

        HyprPill {
            Layout.fillWidth: page.width < 560
            centerContent: true
            implicitHeight: 56
            horizontalPadding: 22
            prominent: true
            materialIcon: "add"
            mainText: Translation.tr("New shortcut")
            onClicked: {
                HyprlandBinds.beginNew();
                page.openEditor();
            }
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6
        opacity: page.query === "" ? 1 : 0.4

        ColorsChip {
            label: Translation.tr("All")
            count: page.allRows.filter(entry => page.listed(entry.row)).length
            chosen: page.query === "" && page.category === ""
            onClicked: page.pick("")
        }

        Repeater {
            model: page.groups

            delegate: ColorsChip {
                required property var modelData

                label: modelData.name
                count: modelData.rows.filter(row => page.listed(row)).length
                visible: count > 0
                chosen: page.query === "" && page.category === modelData.name
                onClicked: page.pick(modelData.name)
            }
        }
    }

    function pick(category: string) {
        search.text = "";
        page.pickedCategory = category;
    }

    // Placed by hand: a grid layout keeps the gaps of the rows that are hidden.
    Item {
        id: list

        readonly property real pitch: 54

        Layout.fillWidth: true
        visible: page.shownCount > 0
        implicitHeight: Math.ceil(page.shownCount / page.listColumns) * list.pitch - 2

        Repeater {
            model: page.allRows

            // Built the first time its category is opened, then only hidden.
            delegate: Loader {
                id: slot

                required property var modelData
                required property int index
                readonly property int place: page.places[slot.index] ?? -1
                readonly property bool firstLine: slot.place < page.listColumns
                readonly property bool lastLine: slot.place >= page.shownCount - page.listColumns
                property bool built: false

                width: (list.width - (page.listColumns - 1) * 12) / page.listColumns
                x: (slot.place % page.listColumns) * (slot.width + 12)
                y: Math.floor(slot.place / page.listColumns) * list.pitch
                visible: slot.place >= 0
                active: slot.built
                onPlaceChanged: if (slot.place >= 0) slot.built = true
                Component.onCompleted: if (slot.place >= 0) slot.built = true

                sourceComponent: HyprShortcutRow {
                    row: slot.modelData.row
                    topLeftRadius: slot.firstLine ? Appearance.rounding.large : Appearance.rounding.verysmall
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: slot.lastLine ? Appearance.rounding.large : Appearance.rounding.verysmall
                    bottomRightRadius: bottomLeftRadius
                    onClicked: page.edit(slot.modelData.row)
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.margins: 12
        visible: page.query !== "" && page.shownCount === 0
        horizontalAlignment: Text.AlignHCenter
        text: Translation.tr("Nothing matches \"%1\".").arg(search.text.trim())
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.colors.colSubtext
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        // A layout keeps its old height when its last child hides, so it hides with them.
        visible: page.advanced || listNotes.hasProse
        Layout.fillWidth: true
        spacing: 2

        HyprToggle {
            visible: page.advanced
            buttonIcon: "visibility"
            text: Translation.tr("Show the ones with no name")
            switchOn: page.showEverything
            onRequested: wanted => page.showEverything = wanted
        }

        HyprOptionNote {
            id: listNotes
            notes: {
                const out = [];
                for (const missing of HyprlandBinds.missingEssentials)
                    out.push({
                        "icon": "warning",
                        "always": true,
                        "text": Translation.tr("Nothing on this keyboard can %1. Add a shortcut for it before you need one.")
                            .arg(String(missing.label).toLowerCase())
                    });
                if (HyprlandBinds.unnamed.length > 0 && !page.showEverything)
                    out.push({ "icon": "visibility_off", "text": Translation.tr("%1 more keys are bound without a name. They are the duplicates and fallbacks the config uses, and they still work.")
                        .arg(HyprlandBinds.unnamed.length) });
                if (HyprlandBinds.unreadable.length > 0)
                    out.push({ "icon": "code", "text": Translation.tr("%1 lines build their key in a loop, so this page cannot tell which keys they are. They are left alone.")
                        .arg(HyprlandBinds.unreadable.length) });
                if (HyprlandBinds.unexplainedLive > 0)
                    out.push({ "icon": "help", "text": Translation.tr("Hyprland reports %1 more keys bound than the files here account for — those are the ones from the loops above, and anything a plugin added.")
                        .arg(HyprlandBinds.unexplainedLive) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Shell apps")
        symbol: "widgets"
        description: Translation.tr("A tap gives the app a shortcut, another takes it away.")

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 4 : 2
            columnSpacing: 8
            rowSpacing: 8
            uniformCellWidths: true

            Repeater {
                model: page.shellApps
                delegate: ShellAppTile {}
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Where shortcuts live")
        symbol: "folder"

        Repeater {
            model: page.advanced ? HyprlandBinds.parsedFiles : []

            delegate: AppSettingRow {
                required property var modelData

                symbol: modelData.file.startsWith("custom/") ? "edit_note" : "inventory"
                title: modelData.file
                description: modelData.readable
                    ? Translation.tr("%1 lines").arg(modelData.binds.length) : Translation.tr("Not readable")
            }
        }

        HyprOptionNote {
            notes: [
                { "icon": "lock", "text": Translation.tr("hyprland/keybinds.lua is replaced on every update, so it is never edited from here. Changes go into the block at the end of custom/keybinds.lua, which loads last and wins.") },
                { "icon": "swap_horiz", "text": Translation.tr("Binding a key that is already bound registers both, and both fire. Every shortcut written here therefore releases its key first.") }
            ]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Related settings")
        symbol: "link"

        Flow {
            Layout.fillWidth: true
            spacing: 6

            RelatedChip {
                pageId: "cheatSheet"
                label: Translation.tr("Cheatsheet")
            }

            RelatedChip {
                pageId: "modes"
                label: Translation.tr("Modes & Routines")
            }

            RelatedChip {
                pageId: "tiling"
                label: Translation.tr("Window tiling")
            }
        }
    }

    HyprFooter {}

    /// One of the shell's own apps: on while any key opens it, whoever bound that key.
    component ShellAppTile: RippleButton {
        id: tile

        required property var modelData

        readonly property var bind: HyprlandBinds.effective.find(row => row.kind === "bind"
            && tile.modelData.globals.some(name => String(row.action ?? "").includes(`quickshell:${name}`))) ?? null
        readonly property bool bound: tile.bind !== null
        readonly property color foreground: tile.bound
            ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1

        function flip() {
            if (!tile.bound) {
                HyprlandBinds.saveBind(HyprlandBinds.bindId(["SUPER", "ALT"], tile.modelData.key),
                    `SUPER + ALT + ${tile.modelData.key}`,
                    HyprlandBinds.buildAction("global", `quickshell:${tile.modelData.globals[0]}`),
                    { "description": tile.modelData.about });
                return;
            }
            const mods = tile.bind.mods ?? [];
            const key = tile.bind.key ?? "";
            const id = tile.bind.id || HyprlandBinds.bindId(mods, key);
            if (HyprlandBinds.managedBind(id))
                HyprlandBinds.removeBind(id);
            else
                HyprlandBinds.releaseOnly(id, HyprlandBinds.comboSource(mods, key));
        }

        Layout.fillWidth: true
        implicitHeight: 104
        padding: 14
        buttonRadius: Appearance.rounding.large
        colBackground: tile.bound ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1
        colBackgroundHover: tile.bound ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colLayer1Hover
        colRipple: tile.bound ? Appearance.colors.colPrimaryContainerActive : Appearance.colors.colLayer1Active
        Accessible.name: tile.modelData.name
        Accessible.checkable: true
        Accessible.checked: tile.bound
        onClicked: tile.flip()

        contentItem: ColumnLayout {
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: tile.modelData.icon
                    iconSize: 24
                    fill: tile.bound ? 1 : 0
                    color: tile.foreground
                }
                StyledText {
                    Layout.fillWidth: true
                    text: tile.modelData.name
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: tile.foreground
                }
            }

            Item {
                Layout.fillHeight: true
            }

            Row {
                visible: tile.bound
                spacing: 4

                Repeater {
                    model: HyprlandBinds.sortMods(tile.bind?.mods ?? [])
                    delegate: HyprKeyChip {
                        required property var modelData
                        subdued: true
                        symbolKey: modelData
                        text: HyprlandBinds.modLabels[modelData] ?? modelData
                    }
                }
                HyprKeyChip {
                    symbolKey: tile.bind?.key ?? ""
                    text: HyprlandBinds.keyLabel(tile.bind?.key ?? "")
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: !tile.bound
                text: Translation.tr("No shortcut")
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> Default apps: what opens a link or a file, what each "open my ..."
 * shortcut starts, and - in advanced mode - the commands behind the shell's own buttons.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Default apps")
    subtitle: Translation.tr("What opens links, files and shortcuts")

    readonly property bool advanced: Config.options.hyprland.advancedSettings
    readonly property int gridColumns: page.width >= 1200 ? 4 : (page.wide ? 3 : 2)

    readonly property var shellApps: [
        { "key": "terminal", "icon": "terminal", "label": Translation.tr("Terminal for shell actions") },
        { "key": "network", "icon": "wifi", "label": Translation.tr("Network settings") },
        { "key": "networkEthernet", "icon": "settings_ethernet", "label": Translation.tr("Wired network settings") },
        { "key": "bluetooth", "icon": "bluetooth", "label": Translation.tr("Bluetooth settings") },
        { "key": "volumeMixer", "icon": "volume_up", "label": Translation.tr("Volume mixer") },
        { "key": "taskManager", "icon": "monitoring", "label": Translation.tr("Task manager") },
        { "key": "manageUser", "icon": "person", "label": Translation.tr("User accounts") },
        { "key": "changePassword", "icon": "password", "label": Translation.tr("Change password") },
        { "key": "update", "icon": "system_update", "label": Translation.tr("System update") }
    ]

    /// The app a chain of commands ends up starting: its first command that is installed.
    function commandOf(variable: string): string {
        const chain = HyprlandBinds.readChain(HyprlandBinds.appValue(variable));
        return chain.chain ? HyprlandBinds.winningCandidate(chain.candidates) : chain.plain;
    }

    Component.onCompleted: DefaultApps.refresh()

    AppSettingsSection {
        title: Translation.tr("Links and files open in")
        symbol: "app_settings_alt"

        GridLayout {
            Layout.fillWidth: true
            columns: page.gridColumns
            columnSpacing: 8
            rowSpacing: 8
            uniformCellWidths: true

            Repeater {
                model: DefaultApps.categories

                delegate: AppTile {
                    required property var modelData

                    symbol: modelData.icon
                    role: modelData.label
                    app: DefaultApps.appName(modelData.id)
                    appIcon: DefaultApps.appIcon(modelData.id)
                    enabled: !DefaultApps.updating
                    onClicked: {
                        DefaultApps.beginEdit(modelData.id);
                        HyprNavigation.open(page, Qt.resolvedUrl("DefaultAppPickerPage.qml"));
                    }
                }
            }
        }

        HyprOptionNote {
            Layout.topMargin: 6
            notes: {
                const out = [];
                if (DefaultApps.errorMessage !== "")
                    out.push({ "icon": "error", "always": true, "text": DefaultApps.errorMessage });
                if (DefaultApps.statusMessage !== "")
                    out.push({ "icon": "check_circle", "always": true, "text": DefaultApps.statusMessage });
                out.push({ "icon": "info", "text": Translation.tr("Changes are made with the XDG desktop association, so they apply immediately to xdg-open, file managers, portals and other desktop applications.") });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Shortcuts open")
        symbol: "keyboard_command_key"

        GridLayout {
            Layout.fillWidth: true
            columns: page.gridColumns
            columnSpacing: 8
            rowSpacing: 8
            uniformCellWidths: true

            Repeater {
                model: HyprlandBinds.appVariables

                delegate: AppTile {
                    required property var modelData

                    readonly property string command: page.commandOf(modelData.name)
                    readonly property string program: HyprlandBinds.probeWord(command)

                    symbol: modelData.icon
                    role: modelData.label
                    app: command === "" ? Translation.tr("None installed")
                        : (DesktopEntries.heuristicLookup(program)?.name ?? command.replace(/^\S*\//, ""))
                    appIcon: command === "" ? "" : AppSearch.guessIcon(program)
                    onClicked: {
                        HyprlandBinds.beginEditApp(modelData.name);
                        HyprNavigation.open(page, Qt.resolvedUrl("HyprAppChainPage.qml"));
                    }
                }
            }
        }

        HyprOptionNote {
            Layout.topMargin: 6
            notes: {
                const out = [{ "icon": "info", "text": Translation.tr("Shortcuts try these commands in order. The first one installed is the one that opens, so your config still works when a preferred app is unavailable.") }];
                const changed = HyprlandBinds.appVariables
                    .filter(variable => HyprlandBinds.appSource(variable.name) === "managed").length;
                if (changed > 0)
                    out.push({ "icon": "edit", "text": Translation.tr("%1 of these are set by this page.").arg(changed) });
                const missing = HyprlandBinds.appVariables
                    .filter(variable => page.commandOf(variable.name) === "").length;
                if (missing > 0)
                    out.push({ "icon": "warning", "text": Translation.tr("%1 of them have nothing installed, so their shortcut does nothing when pressed.").arg(missing) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Apps the shell opens")
        symbol: "widgets"
        description: Translation.tr("These are the commands behind buttons in the shell, such as the Wi-Fi settings link and the volume mixer. They are separate from XDG defaults and take effect as soon as they are changed.")

        Repeater {
            model: page.advanced ? page.shellApps : []

            delegate: HyprField {
                id: shellAppField

                required property var modelData

                icon: modelData.icon
                text: modelData.label
                inputText: String(Config.options.apps[modelData.key] ?? "")
                textField.onEditingFinished: Config.options.apps[shellAppField.modelData.key]
                    = shellAppField.textField.text
            }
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
        }
    }

    HyprFooter {}

    /// What an app is for, and the app.
    component AppTile: RippleButton {
        id: tile

        property string symbol: ""
        property string role: ""
        property string app: ""
        property string appIcon: ""

        Layout.fillWidth: true
        implicitHeight: 76
        buttonRadius: Appearance.rounding.large
        colBackground: Appearance.colors.colLayer1
        colBackgroundHover: Appearance.colors.colLayer1Hover
        colRipple: Appearance.colors.colLayer1Active
        opacity: tile.enabled ? 1 : 0.45
        Accessible.name: `${tile.role}: ${tile.app}`

        contentItem: RowLayout {
            spacing: 12

            Item {
                Layout.leftMargin: 6
                implicitWidth: 40
                implicitHeight: 40

                IconImage {
                    anchors.fill: parent
                    visible: tile.appIcon !== ""
                    source: tile.appIcon === "" ? "" : Quickshell.iconPath(tile.appIcon, "application-x-executable")
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: tile.appIcon === ""
                    text: tile.symbol
                    iconSize: 28
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: tile.role
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    text: tile.app
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.windows

WindowsSubPage {
    id: windowsRoot
    title: Translation.tr("Window switcher")

    readonly property var switcher: Config.options.windowSwitcher

    WindowsSwitcherPreview {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(Math.max(260, Math.min(400, width / 2.2)))
    }

    NoticeBox {
        Layout.fillWidth: true
        materialIcon: "keyboard_off"
        text: Translation.tr("Alt+Tab is already bound in your Hyprland config, so the switcher stays off. Remove that bind to use it.")
        visible: windowsRoot.switcher.enable && WindowSwitcher.conflict
    }

    NoticeBox {
        Layout.fillWidth: true
        materialIcon: "keyboard"
        text: Translation.tr("The key above Tab already has an Alt bind in your Hyprland config, so switching between one app's windows is left off.")
        visible: windowsRoot.switcher.enable && !WindowSwitcher.conflict && WindowSwitcher.sameAppConflict
    }

    AppToggleRow {
        symbol: "tab"
        title: Translation.tr("Enable Alt+Tab window switcher")
        description: Translation.tr("With the Dynamic Island on, the island becomes the switcher; otherwise a panel opens on the focused monitor")
        checked: windowsRoot.switcher.enable
        onToggled: value => windowsRoot.switcher.enable = value
    }

    // The same choice as the Dynamic Island page's switch, so every switcher setting is here.
    WindowsChoiceCards {
        enabled: windowsRoot.switcher.enable
        opacity: enabled ? 1 : 0.5
        currentValue: !Config.options.bar.floatingNotch.disableWindowSwitcher
        onSelected: value => Config.options.bar.floatingNotch.disableWindowSwitcher = !value
        options: [
            { value: true, title: Translation.tr("Island cover flow"), icon: "view_carousel", shape: MaterialShape.Shape.Pill,
              summary: Translation.tr("The Dynamic Island grows into live window previews") },
            { value: false, title: Translation.tr("Floating panel"), icon: "grid_view", shape: MaterialShape.Shape.Cookie4Sided,
              summary: Translation.tr("A grid of windows in the middle of the focused monitor") }
        ]
    }

    // What it lists and shows, as tiles: 4, 2 or 1 per row, never 3 + 1.
    Item {
        id: switcherTiles
        Layout.fillWidth: true
        Layout.topMargin: 4
        implicitHeight: switcherFlow.implicitHeight
        enabled: windowsRoot.switcher.enable
        opacity: enabled ? 1 : 0.5

        readonly property int gap: 8
        readonly property int fits: Math.max(1, Math.floor((width + gap) / (220 + gap)))
        readonly property int columns: fits >= 4 ? 4 : fits >= 2 ? 2 : 1
        readonly property int tileWidth: Math.floor((width - gap * (columns - 1)) / columns)
        readonly property int tileHeight: 170

        Flow {
            id: switcherFlow
            width: parent.width
            spacing: switcherTiles.gap

            ColorsFeatureTile {
                width: switcherTiles.tileWidth
                height: switcherTiles.tileHeight
                symbol: "workspaces"
                shapeOn: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Every workspace")
                summary: windowsRoot.switcher.includeOtherWorkspaces ? Translation.tr("Windows from all workspaces, special ones too")
                    : Translation.tr("Only this workspace and a special one over it")
                checked: windowsRoot.switcher.includeOtherWorkspaces
                onToggled: value => windowsRoot.switcher.includeOtherWorkspaces = value
            }
            ColorsFeatureTile {
                width: switcherTiles.tileWidth
                height: switcherTiles.tileHeight
                symbol: "monitor"
                shapeOn: MaterialShape.Shape.Square
                title: Translation.tr("This monitor only")
                summary: windowsRoot.switcher.currentMonitorOnly ? Translation.tr("Windows of other monitors are left out")
                    : Translation.tr("Windows of every monitor")
                checked: windowsRoot.switcher.currentMonitorOnly
                onToggled: value => windowsRoot.switcher.currentMonitorOnly = value
            }
            ColorsFeatureTile {
                width: switcherTiles.tileWidth
                height: switcherTiles.tileHeight
                symbol: "photo_library"
                shapeOn: MaterialShape.Shape.Flower
                title: Translation.tr("Live previews")
                summary: windowsRoot.switcher.showThumbnails ? Translation.tr("Each window as it looks right now")
                    : Translation.tr("App icons instead of pictures")
                checked: windowsRoot.switcher.showThumbnails
                onToggled: value => windowsRoot.switcher.showThumbnails = value
            }
            ColorsFeatureTile {
                width: switcherTiles.tileWidth
                height: switcherTiles.tileHeight
                symbol: "keyboard"
                shapeOn: MaterialShape.Shape.SoftBurst
                title: Translation.tr("Key hints")
                summary: Translation.tr("A short line under the switcher with the keys it takes")
                checked: windowsRoot.switcher.showKeyHints
                onToggled: value => windowsRoot.switcher.showKeyHints = value
            }
        }
    }

    AppSettingsSection {
        title: Translation.tr("Shortcuts")
        symbol: "keyboard"
        enabled: windowsRoot.switcher.enable

        AppToggleRow {
            symbol: "bolt"
            title: Translation.tr("Snappy window switch")
            description: Translation.tr("Switches immediately on a quick Alt+Tab tap without UI delay, matching snappy GNOME and Windows behavior")
            checked: windowsRoot.switcher.snappySwitch
            onToggled: value => windowsRoot.switcher.snappySwitch = value
        }
        AppStepperRow {
            symbol: "visibility"
            title: Translation.tr("Peek after holding") + " (ms)"
            description: windowsRoot.switcher.peekDelayMs === 0 ? Translation.tr("Off") : ""
            from: 0
            to: 3000
            stepSize: 100
            value: windowsRoot.switcher.peekDelayMs
            onMoved: n => windowsRoot.switcher.peekDelayMs = n
        }
        AppChoiceRow {
            visible: windowsRoot.switcher.peekDelayMs > 0
            symbol: "select_window"
            title: Translation.tr("Peek at the whole workspace")
            currentValue: windowsRoot.switcher.peekWholeWorkspace
            onSelected: value => windowsRoot.switcher.peekWholeWorkspace = value
            options: [
                { label: Translation.tr("Window only"), value: false, icon: "select_window" },
                { label: Translation.tr("Workspace"), value: true, icon: "space_dashboard" }
            ]
        }
        AppToggleRow {
            symbol: "search"
            title: Translation.tr("Search windows with Alt+letter anywhere")
            checked: windowsRoot.switcher.searchAnywhere
            onToggled: value => windowsRoot.switcher.searchAnywhere = value
            description: Translation.tr("Off: type while holding Alt after Alt+Tab to filter the windows. On: Alt+letter from anywhere opens the switcher already searching, which takes Alt+letter shortcuts away from apps")
        }
    }
    NoticeBox {
        Layout.fillWidth: true
        materialIcon: "keyboard"
        text: Translation.tr("Alt+%1 already have binds in your Hyprland config and are left to them.")
            .arg(WindowSwitcher.searchConflicts.map(key => key.toUpperCase()).join(", "))
        visible: windowsRoot.switcher.enable && windowsRoot.switcher.searchAnywhere
            && WindowSwitcher.searchConflicts.length > 0
    }
    KeyboardShortcutBox {
        Layout.fillWidth: true
        text: Translation.tr("Hold Alt and press Tab to cycle windows; release Alt to switch. Type to search - releasing Alt then keeps the search open until Enter. Alt+1…9 picks a window, Home/End the first or last, Delete closes the selected one")
        keys: ["Alt", "Tab"]
    }

    KeyboardShortcutBox {
        Layout.fillWidth: true
        visible: !WindowSwitcher.sameAppConflict
        text: Translation.tr("The same, through the windows of the app you are in only")
        keys: ["Alt", "`"]
    }
}

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common

/*
    Almost all of the custom color schemes (latte.json, samurai.json etc.) are gotten from https://github.com/snowarch/quickshell-ii-niri/blob/main/modules/common/ThemePresets.qml

    To add a new custom color scheme:

    1. Get a proper color scheme (in the same format as the default ones) and put in to ~/.config/illogical_impulse/themes
    2. Add the exact name of the json file to the config.json - appearance - customColorSchemes
*/

GridLayout {
    id: root
    implicitWidth: parent.width
    columns: 3

    readonly property list<string> builtInColorSchemes: ["samurai", "nothing_os", "thinkpad", "bauhaus", "orng", "braun", "teenage_engineering", "frappe", "macchiato", "flexoki", "open_code", "gruvbox_hard", "vesper", "angel_light", "angel", "ayu", "gruvbox_material", "melange", "amber_crt", "gruvbox", "kodak", "monokai_pro", "hazard", "gruber_darker", "game_boy", "everforest", "gruvbox_soft", "matrix", "poimandres", "osaka_jade", "synthwave84", "zen_burn", "cursor", "nord", "solarized", "one_dark", "cobalt2", "github", "vercel", "legal_pad", "kanagawa", "material_ocean", "tokyo_night", "mercury", "dracula", "latte", "rose_pine", "mocha", "oxocarbon", "sakura", "blueprint", "zen_garden"]
    property list<string> customColorSchemes: Config.options.appearance.customColorSchemes ?? []

    readonly property list<string> wallpaperColorSchemes: ["scheme-auto", "scheme-content", "scheme-tonal-spot", "scheme-fidelity", "scheme-intense", "scheme-vibrant", "scheme-fruit-salad", "scheme-expressive", "scheme-rainbow", "scheme-neutral", "scheme-monochrome"]

    property bool customTheme: false
    property bool builtInTheme: false
    property list<string> colorSchemes: customTheme ? customColorSchemes : builtInTheme ? builtInColorSchemes : root.wallpaperColorSchemes

    function formatText(text) {
        if (customTheme || builtInTheme) {
            const name = text.replace(/_/g, " ");
            return name.charAt(0).toUpperCase() + name.slice(1);
        }
        const sliced = text.split("-").slice(1).join(" ");
        return sliced.charAt(0).toUpperCase() + sliced.slice(1);
    }

    property int loadedCount: 0
    /// Height of every swatch cell; hosts with room give the swatches more.
    property real cellHeight: 64
    /// Display name of the swatch under the pointer, "" when none is.
    property string hoveredName: ""
    property bool showTooltips: true
    /// A host with several grids stacked builds only the one on show; this is
    /// false for the ones it has not shown yet.
    property bool populated: true

    // The list can change under a live grid (Edit Mode swaps the source in
    // place); pick the loading back up for the schemes not yet reached.
    onColorSchemesChanged: {
        if (root.loadedCount < root.colorSchemes.length) loadTimer.start();
    }

    Repeater {
        model: root.populated ? root.colorSchemes : []
        
        delegate: ColorPreviewButton {
            Layout.fillWidth: true
            Layout.preferredHeight: root.cellHeight
            showTooltip: root.showTooltips

            colorScheme: modelData
            colorSchemeDisplayName: formatText(modelData)
            customTheme: root.customTheme
            builtInTheme: root.builtInTheme
            
            shouldLoad: index < root.loadedCount

            onHoveredChanged: {
                if (hovered)
                    root.hoveredName = colorSchemeDisplayName;
                else if (root.hoveredName === colorSchemeDisplayName)
                    root.hoveredName = "";
            }
        }
    }

    Timer {
        id: loadTimer
        interval: 20
        repeat: true
        running: false

        onTriggered: {
            // A few ticks for the whole grid. Swatches read shared caches, so
            // one-per-tick only stretched a cheap load into a second of
            // swatches popping in one after another.
            root.loadedCount += Math.max(1, Math.ceil(root.colorSchemes.length / 3));

            if (root.loadedCount >= root.colorSchemes.length)
                loadTimer.stop();
        }
    }

    Component.onCompleted: {
        Qt.callLater(() => loadTimer.start());
    }
}

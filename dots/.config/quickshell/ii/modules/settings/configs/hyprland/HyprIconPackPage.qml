import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Pick the icon pack.
 *
 * Packs are found the way icon lookup finds them - ~/.icons, then the data home, then
 * /usr/share/icons - and the first pack of a given name wins. Only real icon packs are listed:
 * a theme whose index.theme declares no icon directories is a cursor theme, and has its own
 * page.
 *
 * When themed icons are on, the desktop draws with DynamicTheme, a recolored copy of a base
 * pack. Picking here then changes the base and rebuilds the copy, so the choice still shows -
 * it just arrives wearing the wallpaper's colors.
 */
HyprPickPage {
    id: page

    title: Translation.tr("Icon pack")
    subtitle: IconThemes.themed ? Translation.tr("Becomes the base the shell recolors.")
        : Translation.tr("Changes as soon as you pick one.")
    placeholderText: Translation.tr("Search icon packs")
    emptyText: !IconThemes.packsReady ? ""
        : IconThemes.packs.length === 0
            ? Translation.tr("No icon packs were found. They live in ~/.icons, ~/.local/share/icons or /usr/share/icons, in a folder holding an index.theme that lists icon directories.")
            : Translation.tr("Nothing matches \"%1\".").arg(typed)

    /// Fresh from disk each time the picker opens, so a pack installed since the shell
    /// started still shows up.
    Component.onCompleted: IconThemes.refreshPacks()

    function shortDir(dir: string): string {
        const home = FileUtils.trimFileProtocol(String(Directories.home ?? ""));
        return home !== "" && dir.startsWith(home) ? "~" + dir.slice(home.length) : dir;
    }

    function describe(pack: var): string {
        const parts = [];
        if (pack.title !== pack.name) parts.push(pack.name);
        if (!pack.hasApps) parts.push(Translation.tr("no app icons"));
        if (pack.inherits !== "") parts.push(Translation.tr("based on %1").arg(pack.inherits));
        parts.push(page.shortDir(pack.dir));
        return parts.join(" · ");
    }

    rows: Array.from(IconThemes.packs)
        .filter(pack => page.matches(pack.title) || page.matches(pack.name))
        .map(pack => ({
            "name": pack.name,
            "title": pack.title,
            "detail": page.describe(pack),
            "current": pack.name === IconThemes.currentPack
        }))

    onPicked: row => IconThemes.applyPack(row.name)

    HyprToggle {
        buttonIcon: "magic_button"
        text: Translation.tr("Recolor the pack to match the wallpaper")
        description: Translation.tr("Off, the pack is used exactly as it ships")
        switchOn: IconThemes.themed
        onRequested: wanted => IconThemes.setThemed(wanted)
    }

    HyprOptionNote {
        notes: [{ "icon": "bolt", "text": Translation.tr("Picking one updates GTK, KDE and this shell together. Most running apps follow at once; the stubborn ones keep their old icons until restarted.") }]
    }
}

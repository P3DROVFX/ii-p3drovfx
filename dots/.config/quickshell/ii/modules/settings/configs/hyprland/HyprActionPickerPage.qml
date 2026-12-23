import QtQuick
import qs.services

/**
 * What a shortcut should do.
 *
 * Two lists in one: things the compositor does, and things this shell does. The shell half is
 * read from `hyprctl globalshortcuts`, so it is whatever is really registered right now rather
 * than a list in this file that goes stale the first time a panel is renamed.
 */
HyprPickPage {
    id: page

    title: Translation.tr("What should it do?")
    subtitle: Translation.tr("Or choose \"Run a command\" and write your own.")
    placeholderText: Translation.tr("Search actions")

    readonly property var compositorRows: HyprlandBinds.actionCatalogue
        .filter(entry => entry.id !== "global")
        .filter(entry => page.matches(entry.label) || page.matches(entry.id))
        .map(entry => ({ "kind": "catalogue", "id": entry.id, "symbol": entry.icon,
            "title": entry.label, "detail": entry.hint ?? "",
            "current": HyprlandBinds.draft.actionId === entry.id }))

    readonly property var shellRows: Array.from(HyprlandBinds.globals ?? [])
        .filter(shortcut => page.matches(shortcut.name) || page.matches(shortcut.description))
        .map(shortcut => ({ "kind": "global", "id": shortcut.name, "symbol": "widgets",
            "title": shortcut.description !== "" ? shortcut.description : shortcut.name,
            "detail": shortcut.name,
            "current": HyprlandBinds.draft.actionId === "global"
                && HyprlandBinds.draft.actionValue === shortcut.name }))
        .sort((left, right) => left.title.localeCompare(right.title))

    rows: {
        let out = [];
        if (page.shellRows.length > 0)
            out = out.concat([{ "header": Translation.tr("This shell") }], page.shellRows);
        if (page.compositorRows.length > 0)
            out = out.concat([{ "header": Translation.tr("Windows and workspaces") }], page.compositorRows);
        return out;
    }

    onPicked: row => {
        if (row.kind === "global") {
            HyprlandBinds.putDraft("actionId", "global");
            HyprlandBinds.putDraft("actionValue", row.id);
        } else {
            HyprlandBinds.putDraft("actionId", row.id);
            // A different action rarely wants the previous one's parameter, and a stale
            // direction silently produces a bind that points the wrong way.
            const entry = HyprlandBinds.catalogueEntry(row.id);
            HyprlandBinds.putDraft("actionValue", entry?.param === "direction" ? "l" : "");
        }
        page.goBack();
    }
}

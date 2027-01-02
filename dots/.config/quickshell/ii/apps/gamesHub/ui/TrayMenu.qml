import QtQuick
import Quickshell
import qs.services

/**
 * The menu of a program of the tray, with the rows of the other sheets: one of Qt's own would
 * need QtWidgets, and could not be reached with a controller.
 */
HubSheet {
    id: root

    property var item: null
    /// The menus inside menus that were opened, the last one in front.
    property var path: []
    readonly property var entries: opener.children?.values ?? []

    title: HubTray.name(root.item)
    subtitle: root.path.map(entry => root.plain(entry.text)).join("  ›  ")

    QsMenuOpener {
        id: opener
        menu: root.path[root.path.length - 1] ?? root.item?.menu ?? null
    }

    // A menu is forgotten when nobody has its first level open, with all that is inside.
    QsMenuOpener {
        menu: root.item?.menu ?? null
    }

    /// Without the mark of the letter that chooses it with Alt.
    function plain(text: string): string {
        return text.replace(/_(?=\S)/, "").replace(/&(?=\S)/, "").trim();
    }

    function into(path: var): void {
        root.path = path;
        root.index = 0;
    }

    rows: {
        const out = root.entries.filter(e => e && !e.isSeparator && e.text.trim() !== "").map(entry => {
            const row = { icon: "", text: root.plain(entry.text), off: !entry.enabled };
            if (entry.hasChildren)
                return Object.assign(row, { icon: "chevron_right", act: () => root.into(root.path.concat([entry])) });
            row.act = () => entry.triggered();
            if (entry.buttonType === QsMenuButtonType.CheckBox)
                row.on = entry.checkState === Qt.Checked;
            else
                row.close = true;
            if (entry.buttonType === QsMenuButtonType.RadioButton)
                row.icon = entry.checkState === Qt.Checked ? "radio_button_checked" : "radio_button_unchecked";
            return row;
        });
        if (root.path.length > 0)
            out.unshift({ icon: "arrow_back", text: HubText.tr("Back"), act: () => root.into(root.path.slice(0, -1)) });
        return out;
    }
}

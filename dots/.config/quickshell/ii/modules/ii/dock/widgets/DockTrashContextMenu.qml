import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import qs
import ".."

DockContextMenuBase {
    id: root

    property int trashCount: 0

    // The question is not one of the entries the user arranges.
    menuId: root.confirming ? "" : "dockTrash"
    headerText: Translation.tr("Trash")
    headerSubtitle: root.trashCount === 1 ? Translation.tr("1 item")
        : root.trashCount > 0 ? Translation.tr("%1 items").arg(root.trashCount)
        : Translation.tr("Empty")
    headerSymbol: root.trashCount > 0 ? "delete" : "delete_outline"
    headerIcon: trashIcon

    property real level: 0
    Component {
        id: trashIcon
        DockTrashIcon {
            level: root.level
        }
    }

    // Emptying cannot be undone: the menu asks before it does it.
    property bool confirming: false
    onMenuOpenChanged: {
        root.confirming = false;
        if (root.menuOpen)
            TrashService.refresh();
    }

    menuGroups: !root.menuOpen ? [] : root.confirming ? [
        [
            { id: "confirm", icon: "delete_forever", destructive: true, text: root.trashCount === 1
                ? Translation.tr("Delete 1 item forever") : Translation.tr("Delete %1 items forever").arg(root.trashCount) },
            { id: "cancel", icon: "undo", text: Translation.tr("Keep") }
        ]
    ] : [
        [
            { id: "open", icon: "folder_open", text: Translation.tr("Open Trash") }
        ],
        [
            { id: "empty", icon: "delete_sweep", text: Translation.tr("Empty Trash"), destructive: true, visible: root.trashCount > 0 }
        ]
    ]

    onActionTriggered: actionId => {
        if (actionId === "empty") {
            root.confirming = true;
            return;
        }
        if (actionId === "open")
            TrashService.open();
        else if (actionId === "confirm")
            TrashService.empty();
        root.close();
    }
}

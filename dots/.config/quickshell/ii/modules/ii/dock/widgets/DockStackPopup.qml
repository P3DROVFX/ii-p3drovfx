import QtQuick
import Qt.labs.folderlistmodel
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import qs
import ".."

// A pinned folder's recent contents: the folder's icon grows into the list.
DockMorphPopup {
    id: root

    property string folderPath: ""
    property int maxItems: 6

    readonly property string folderName: {
        if (!folderPath) return "";
        const parts = folderPath.split("/").filter(s => s.length > 0);
        return parts[parts.length - 1] ?? folderPath;
    }

    scalesContent: true
    contentComponent: DockMorphPanel {
        popup: root
        title: root.folderName
        subtitle: root.folderPath
        symbol: "folder_open"
        bodyWidth: 272
        body: DockMenuGroups {
            groups: root.menuGroups
            hostRadius: root.cardRadius
            hostPadding: root.cardPadding
            onTriggered: actionId => root.trigger(actionId)
        }
    }

    // Lives beside the popup, not inside it: the listing is ready by the time
    // the folder is clicked instead of arriving row by row after the surface
    // has mapped (which also resized the popup under the pointer).
    FolderListModel {
        id: folderModel
        folder: root.folderPath ? ("file://" + root.folderPath) : ""
        showDirs: true
        showFiles: true
        showHidden: false
        showDotAndDotDot: false
        sortField: FolderListModel.Time
        sortReversed: true
    }

    readonly property var menuGroups: {
        if (!root.item)
            return [];
        const files = [];
        const count = Math.min(folderModel.count, root.maxItems);
        for (let i = 0; i < count; i++) {
            const isDir = folderModel.get(i, "fileIsDir") ?? false;
            files.push({
                id: "file:" + i,
                icon: isDir ? "folder" : (root.anchorItem?.dockContent?.mimeIconFromPath(folderModel.get(i, "filePath") ?? "") ?? "insert_drive_file"),
                text: folderModel.get(i, "fileName") || ""
            });
        }
        return [files, [{ id: "openFolder", icon: "open_in_new", text: Translation.tr("Open in File Manager") }]];
    }

    function trigger(actionId) {
        root.close();
        if (actionId === "openFolder") {
            Quickshell.execDetached(["xdg-open", root.folderPath]);
            return;
        }
        const index = parseInt(actionId.substring(5));
        const path = folderModel.get(index, "filePath")
            || (root.folderPath + "/" + (folderModel.get(index, "fileName") || ""));
        if (path)
            Quickshell.execDetached(["xdg-open", path]);
    }
}

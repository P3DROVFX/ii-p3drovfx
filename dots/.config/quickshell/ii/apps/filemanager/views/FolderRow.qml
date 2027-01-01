import QtQuick
import qs.services

/// A file of a FolderView as a line, in its list and in its date groups.
FileListDelegate {
    id: root
    required property var view // the FolderView it belongs to

    tileSize: root.view.tileSize
    selected: !!root.view.selMap[root.item.path]
    cut: !!root.view.cutMap[root.item.path]
    dropOver: root.view.overFolderPath === root.item.path
    renaming: root.view.renamingPath === root.item.path
    starred: root.view.store.isStarred(root.item.path)
    subText: root.view.isTrash && root.item.origDir ? ("from " + root.item.origDir.split("/").pop()) : ""
    customIcon: String(root.view.store?.folderIcons?.[root.item.path]?.icon ?? "")
    customHue: String(root.view.store?.folderIcons?.[root.item.path]?.hue ?? "")
    gitState: root.view.searchQuery.length > 0 ? "" : String(root.view.gitStates[root.item.path] ?? "")
    fromPhone: {
        const p = String(root.item.path ?? "");
        return String(root.item.origin ?? "") === "phone" ||
               p.indexOf("/Received/") >= 0 || p.endsWith("/Received") ||
               p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("iilink") >= 0;
    }
    tags: root.view.store.tagsFor(root.item.path)
    dragSurface: root.view.dragSurface
    dragEnabled: !root.view.isTrash

    onClicked: mouse => root.view.selectItem(root.item, mouse)
    onDoubleClicked: root.view.openItem(root.item)
    onContextMenuRequested: (gx, gy) => root.view.openItemContextMenu(root.item, gx, gy)
    onRenameCommitted: newName => root.view.commitRename(root.item, newName)
    onRenameCancelled: {
        root.view.store.activeRenameInput = null;
        root.view.store.setPane({ renaming: "" }, root.view.paneIndex);
    }
    onRenameInputActivated: input => root.view.store.activeRenameInput = input
    onDragPrepared: copyMode => root.view.prepareItemDrag(root.item, copyMode)
    onDragStarted: copyMode => root.view.startItemDrag(root.item, copyMode)
}

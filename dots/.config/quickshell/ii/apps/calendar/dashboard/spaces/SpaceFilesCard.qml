pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../links/LinkTypes.js" as Types

/**
 * Space › Files: the space folder's subfolders (first level, with a file
 * count each) and the pinned or linked files. Folders open in Files, files
 * in their default app.
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    property int limit: 4
    readonly property string folder: String(card.space.folder ?? "")
    readonly property string home: Directories.home
    readonly property var files: {
        void StudyService.revision;
        const pinned = (card.space.pinnedFiles ?? []).map(path => ({ path: path, pinned: true }));
        const linked = StudyService.linksOfType({ type: "space", id: card.space.id }, "file")
            .filter(ref => !card.space.pinnedFiles.includes(ref.id)).map(ref => ({ path: ref.id, pinned: false }));
        return pinned.concat(linked);
    }
    readonly property int folderRows: !card.folder ? 0 : Math.min(subfolders.count, Math.max(card.limit - card.files.length, Math.min(2, subfolders.count)))
    readonly property int fileRows: Math.min(card.files.length, card.limit - card.folderRows)
    readonly property int rows: card.folderRows + card.fileRows

    function prettyPath(path: string): string {
        return card.home && path.startsWith(card.home) ? "~" + path.slice(card.home.length) : path;
    }

    // The task a file is linked to, for "Linked to “Lista 5”".
    function linkedTask(path: string): string {
        const task = StudyService.linksOfType({ type: "file", id: path }, "task")[0];
        return task ? LinkResolver.resolve(task).title : "";
    }

    shape: DashboardStyle.shapeFiles
    icon: "folder_open"
    title: Translation.tr("Files")
    subtitle: card.folder ? card.prettyPath(card.folder) : Translation.tr("No folder yet")
    showOpen: card.folder.length > 0
    openTooltip: Translation.tr("Open in Files")
    onOpenRequested: LinkOpener.open({ type: "folder", id: card.folder })

    FolderListModel {
        id: subfolders
        folder: card.folder ? "file://" + card.folder : ""
        showFiles: false
        showDirs: true
        showDotAndDotDot: false
        showHidden: false
        sortField: FolderListModel.Time
    }


    ColumnLayout {
        width: parent.width
        spacing: 4

        Repeater {
            // An empty `folder` makes FolderListModel list the app's own directory.
            model: card.folder ? subfolders : 0

            SpaceListRow {
                id: folderRow
                required property int index
                required property string fileName
                required property string filePath
                required property var fileModified
                visible: folderRow.index < card.folderRows
                position: folderRow.index
                count: card.rows
                symbol: "folder"
                title: folderRow.fileName
                subtitle: {
                    const parts = [DashboardFormat.plural(inner.count, "%1 file", "%1 files")];
                    if (folderRow.fileModified && DashboardFormat.dayDiff(folderRow.fileModified, card.host.dash.now) <= 1)
                        parts.push(Translation.tr("updated %1").arg(DashboardFormat.relativeDay(folderRow.fileModified, card.host.dash.now).toLowerCase()));
                    return parts.join(" · ");
                }
                trailing: "chevron_right"
                onClicked: LinkOpener.open({ type: "folder", id: folderRow.filePath })

                FolderListModel {
                    id: inner
                    folder: folderRow.visible && folderRow.filePath ? "file://" + folderRow.filePath : ""
                    showDirs: false
                    showHidden: false
                }
            }
        }

        Repeater {
            model: card.files.slice(0, card.fileRows)

            SpaceListRow {
                id: fileRow
                required property var modelData
                required property int index
                readonly property string task: card.linkedTask(fileRow.modelData.path)
                position: card.folderRows + fileRow.index
                count: card.rows
                symbol: fileRow.modelData.path.toLowerCase().endsWith(".pdf") ? "picture_as_pdf" : "draft"
                shape: fileRow.modelData.pinned ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                shapeColor: fileRow.modelData.pinned ? DashboardStyle.tc : DashboardStyle.hst
                iconColor: fileRow.modelData.pinned ? DashboardStyle.ontc : DashboardStyle.sub
                title: Types.baseName(fileRow.modelData.path)
                subtitle: [fileRow.task ? Translation.tr("Linked to “%1”").arg(fileRow.task) : Types.shortFolder(fileRow.modelData.path.slice(0, fileRow.modelData.path.lastIndexOf("/"))),
                    fileRow.modelData.pinned ? Translation.tr("pinned") : ""].filter(part => part).join(" · ")
                trailing: fileRow.modelData.pinned ? "push_pin" : ""
                trailingColor: DashboardStyle.p
                trailingFill: 1
                onClicked: LinkOpener.open({ type: "file", id: fileRow.modelData.path })
            }
        }

        CardEmpty {
            Layout.fillWidth: true
            visible: card.rows === 0
            shape: DashboardStyle.shapeFiles
            symbol: "folder_open"
            title: card.folder ? Translation.tr("Empty folder") : Translation.tr("No folder")
            body: card.folder ? Translation.tr("Subfolders and pinned files show here.") : Translation.tr("Pick the folder where this subject's files live.")
            actionLabel: card.folder ? "" : Translation.tr("Choose folder")
            actionSymbol: "folder"
            onActionTriggered: card.host.filePicker.pickFolder(Translation.tr("Choose the space folder"), "", path => StudyService.updateSpace(card.space.id, { folder: path }))
        }
    }
}

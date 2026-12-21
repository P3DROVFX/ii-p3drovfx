pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell.Io
import qs.filemanager.views as Files
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../links/LinkTypes.js" as Types

/**
 * Space › Files: the space folder's first-level subfolders and the pinned or linked files. Folders open in Files, files
 * in their default app.
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    property var metadata: ({})
    readonly property string folder: String(card.space.folder ?? "")
    readonly property string home: Directories.home
    readonly property var files: {
        void StudyService.revision;
        const rows = (card.space.pinnedFiles ?? []).map(path => ({ path: path, pinned: true }));
        for (const ref of StudyService.linksOf({ type: "space", id: card.space.id }))
            if (["folder", "file"].includes(ref.type) && !rows.some(item => item.path === ref.id))
                rows.push({ path: ref.id, folder: ref.type === "folder" });
        return rows;
    }

    FileView {
        id: stateFile
        path: Directories.appsState + "/filemanager.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const state = JSON.parse(stateFile.text());
                card.metadata = { tags: state.fileTags, icons: state.folderIcons };
            } catch (e) {
                card.metadata = {};
            }
        }
    }

    function kind(path: string): string {
        const ext = path.split(".").pop().toLowerCase();
        const kinds = { slides: "ppt pptx odp key", doc: "doc docx odt rtf", sheet: "xls xlsx ods csv",
            pdf: "pdf", image: "png jpg jpeg webp gif", video: "mp4 mkv webm", archive: "zip rar tar gz 7z",
            markdown: "md markdown", audio: "mp3 wav flac ogg", code: "py js ts cpp c java qml html css" };
        return Object.keys(kinds).find(k => kinds[k].split(" ").includes(ext)) || "text";
    }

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
        anchors.fill: parent
        spacing: 6

        StyledFlickable {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: rows.implicitHeight
            clip: true

            ColumnLayout {
                id: rows
                width: list.width
                spacing: 4

                Repeater {
                    model: card.files
                    FileRow {
                        required property var modelData
                        path: modelData.path
                        folder: !!modelData.folder
                        pinned: !!modelData.pinned
                    }
                }

                Repeater {
                    model: card.folder ? Math.min(12, subfolders.count) : 0
                    FileRow {
                        required property int index
                        path: subfolders.get(index, "filePath") ?? ""
                        visible: !!path && !card.files.some(item => item.path === path)
                        folder: true
                    }
                }

                CardEmpty {
                    Layout.fillWidth: true
                    visible: card.files.length === 0 && (!card.folder || !subfolders.count)
                    shape: DashboardStyle.shapeFiles
                    symbol: "folder_open"
                    title: card.folder ? Translation.tr("Empty folder") : Translation.tr("No folder")
                    body: card.folder ? Translation.tr("Subfolders and pinned files show here.") : Translation.tr("Pick the folder where this space's files live.")
                    actionLabel: card.folder ? "" : Translation.tr("Choose folder")
                    actionSymbol: "folder"
                    onActionTriggered: card.host.filePicker.pickFolder(Translation.tr("Choose the space folder"), "", path => StudyService.updateSpace(card.space.id, { folder: path }))
                }
            }
        }
        DButton {
            Layout.fillWidth: true
            label: Translation.tr("Add file or folder")
            symbol: "attach_file"
            onClicked: card.host.openLinkPicker({ source: { type: "space", id: card.space.id }, sourceTitle: card.space.name, typeFilter: "file" })
        }
    }

    component FileRow: SpaceListRow {
        id: file
        required property string path
        property bool folder: false
        property bool pinned: false
        readonly property var custom: card.metadata.icons?.[file.path]
        readonly property var tags: card.metadata.tags?.[file.path] ?? []
        readonly property string task: file.folder ? "" : card.linkedTask(file.path)
        title: Types.baseName(file.path)
        subtitle: [file.tags.map(tag => "#" + tag).join(" "), file.task || Types.shortFolder(file.path.slice(0, file.path.lastIndexOf("/")))].filter(Boolean).join(" · ")
        trailing: file.folder ? "chevron_right" : file.pinned ? "push_pin" : ""
        onClicked: LinkOpener.open({ type: file.folder ? "folder" : "file", id: file.path })
        artwork: file.folder ? folderArt : fileArt

        Component {
            id: folderArt
            Files.FolderArt {
                item: ({ name: file.title, path: file.path, isDir: true, kind: "folder" })
                customIcon: file.custom?.icon ?? ""
                customHue: file.custom?.hue ?? ""
            }
        }
        Component {
            id: fileArt
            Files.FileThumb {
                item: ({ name: file.title, path: file.path, kind: card.kind(file.path) })
                listMode: true
                radius: 8
            }
        }
    }
}

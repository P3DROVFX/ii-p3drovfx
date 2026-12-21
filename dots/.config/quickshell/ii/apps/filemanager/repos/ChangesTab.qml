pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Working tree Changes tab (staged & unstaged lists + centered clean empty state).
 * The sticky Commit Composer lives at the bottom of RepoPage.qml.
 */
ColumnLayout {
    id: root

    required property var store
    required property var repo

    readonly property var allChanges: repo?.changes ?? []
    readonly property var staged: {
        const out = [];
        for (let i = 0; i < allChanges.length; i++)
            if (allChanges[i].staged) out.push(allChanges[i]);
        return out;
    }
    readonly property var unstaged: {
        const out = [];
        for (let i = 0; i < allChanges.length; i++)
            if (!allChanges[i].staged) out.push(allChanges[i]);
        return out;
    }

    function statusMeta(st: string): var {
        if (st === "M") return { l: "M", bg: FileManagerStyle.colAmberContainer, fg: FileManagerStyle.colOnAmberContainer };
        if (st === "A") return { l: "A", bg: FileManagerStyle.colPrimaryContainer, fg: FileManagerStyle.colOnPrimaryContainer };
        if (st === "D") return { l: "D", bg: FileManagerStyle.colRoseContainer, fg: FileManagerStyle.colOnRoseContainer };
        return { l: "U", bg: FileManagerStyle.colTertiaryContainer, fg: FileManagerStyle.colOnTertiaryContainer };
    }

    spacing: 20

    // Clean working tree empty state (centered)
    Item {
        visible: root.allChanges.length === 0
        Layout.fillWidth: true
        implicitHeight: cleanEmpty.implicitHeight + 64
        M3EEmptyState {
            id: cleanEmpty
            anchors.centerIn: parent
            width: Math.min(parent.width - 32, 420)
            shape: MaterialShape.Shape.SoftBurst
            icon: "task_alt"
            title: Translation.tr("Working tree clean")
            subtitle: Translation.tr("Nothing to commit on %1. Edit files in this folder and they show up here.").arg(root.repo?.branch || "main")
        }
    }

    // Staged & Unstaged groups
    Repeater {
        model: [
            { title: Translation.tr("Staged"), list: root.staged, isStaged: true },
            { title: Translation.tr("Changes"), list: root.unstaged, isStaged: false }
        ]
        delegate: ColumnLayout {
            id: grp
            required property var modelData
            visible: modelData.list.length > 0
            Layout.fillWidth: true
            spacing: 3

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.bottomMargin: 4

                StyledText {
                    Layout.fillWidth: true
                    text: `${grp.modelData.title.toUpperCase()} · ${grp.modelData.list.length}`
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: FileManagerStyle.colOnSurfaceVariant
                }

                RippleButton {
                    implicitHeight: 28
                    implicitWidth: allLbl.implicitWidth + 20
                    buttonRadius: 14
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.rgba(FileManagerStyle.colPrimary.r, FileManagerStyle.colPrimary.g, FileManagerStyle.colPrimary.b, 0.1)
                    onClicked: GitService.stage(root.repo.id, "", !grp.modelData.isStaged, null)
                    contentItem: Item {
                        anchors.fill: parent
                        StyledText {
                            id: allLbl
                            anchors.centerIn: parent
                            text: grp.modelData.isStaged ? Translation.tr("Unstage all") : Translation.tr("Stage all")
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colPrimary
                        }
                    }
                }
            }

            Repeater {
                model: grp.modelData.list
                delegate: Rectangle {
                    id: chRow
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === grp.modelData.list.length - 1
                    readonly property var meta: root.statusMeta(modelData.status)
                    readonly property string dirPart: {
                        const p = String(modelData.path || "");
                        const idx = p.lastIndexOf("/");
                        return idx >= 0 ? p.slice(0, idx + 1) : "";
                    }
                    readonly property string filePart: String(modelData.path || "").slice(dirPart.length)

                    Layout.fillWidth: true
                    implicitHeight: 48
                    topLeftRadius: isFirst ? 18 : 5
                    topRightRadius: isFirst ? 18 : 5
                    bottomLeftRadius: isLast ? 18 : 5
                    bottomRightRadius: isLast ? 18 : 5
                    color: FileManagerStyle.colSurfaceContainer

                    HoverHandler { id: chHover }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 10

                        Rectangle {
                            implicitWidth: 24
                            implicitHeight: 24
                            radius: 8
                            color: chRow.meta.bg
                            StyledText {
                                anchors.centerIn: parent
                                text: chRow.meta.l
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: chRow.meta.fg
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                visible: chRow.dirPart.length > 0
                                text: chRow.dirPart
                                font.pixelSize: 13
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colSubtext
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: chRow.filePart
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        StyledText {
                            visible: Number(chRow.modelData.add || 0) > 0
                            text: `+${chRow.modelData.add}`
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colPrimary
                        }

                        StyledText {
                            visible: Number(chRow.modelData.del || 0) > 0
                            text: `−${chRow.modelData.del}`
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colRose
                        }

                        RippleButton {
                            opacity: chHover.hovered ? 1.0 : 0.0
                            implicitWidth: 32; implicitHeight: 32; buttonRadius: 16; padding: 0
                            colBackground: "transparent"; colBackgroundHover: FileManagerStyle.colLayer2Hover
                            onClicked: GitService.discard(root.repo.id, chRow.modelData.path, null)
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "undo"; iconSize: 17; color: FileManagerStyle.colOnSurface }
                            StyledToolTip { requireOverlay: false; text: Translation.tr("Discard changes") }
                        }

                        RippleButton {
                            implicitWidth: 32; implicitHeight: 32; buttonRadius: 16; padding: 0
                            colBackground: grp.modelData.isStaged ? "transparent" : FileManagerStyle.colSecondaryContainer
                            colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                            onClicked: GitService.stage(root.repo.id, chRow.modelData.path, !grp.modelData.isStaged, null)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: grp.modelData.isStaged ? "remove" : "add"
                                iconSize: 18
                                color: grp.modelData.isStaged ? FileManagerStyle.colOnSurface : FileManagerStyle.colOnSecondaryContainer
                            }
                            StyledToolTip { requireOverlay: false; text: grp.modelData.isStaged ? Translation.tr("Unstage") : Translation.tr("Stage") }
                        }
                    }
                }
            }
        }
    }
}

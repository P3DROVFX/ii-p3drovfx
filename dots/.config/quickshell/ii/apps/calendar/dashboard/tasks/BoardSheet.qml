pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** New board, or rename a board and its four columns. */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "new"
    property string boardId: ""
    readonly property var board: sheet.boardId ? StudyService.boardById(sheet.boardId) : null
    readonly property bool creating: sheet.board === null

    property string name: sheet.board?.name ?? ""
    property var columnNames: ["todo", "doing", "review", "done"].map(status => {
        const column = (sheet.board?.columns ?? []).find(item => item.id === status);
        return column?.name ?? "";
    })
    property string spaceId: sheet.board?.spaceId ?? ""

    function handleEscape(): bool {
        return false;
    }

    function save(): void {
        const name = sheet.name.trim();
        if (name.length === 0)
            return;
        if (sheet.creating) {
            const id = StudyService.createBoard(name, sheet.spaceId);
            StudyService.updateBoard(id, { columnNames: sheet.columnNames });
            StudyService.setUi("boardId", id);
            sheet.host.toast(Translation.tr("Board created"), null, "view_kanban");
        } else {
            StudyService.updateBoard(sheet.boardId, { name: name, columnNames: sheet.columnNames, spaceId: sheet.spaceId || null });
        }
        sheet.host.closeSheet();
    }

    shape: MaterialShape.Shape.Cookie6Sided
    symbol: "view_kanban"
    title: sheet.creating ? Translation.tr("New board") : sheet.board.name
    subtitle: Translation.tr("A board sorts tasks by stage")
    onCloseRequested: sheet.host.closeSheet()

    SheetTextField {
        id: nameField
        Layout.fillWidth: true
        caption: Translation.tr("Name")
        placeholder: Translation.tr("Team, personal projects…")
        text: sheet.name
        onEdited: text => sheet.name = text
        onSubmitted: sheet.save()
        Component.onCompleted: Qt.callLater(() => nameField.input.forceActiveFocus())
    }

    SheetField {
        id: spaceField
        Layout.fillWidth: true
        caption: Translation.tr("Space")
        value: StudyService.spaceById(sheet.spaceId)?.name ?? Translation.tr("None")
        onClicked: sheet.host.menu.openAtItem(spaceField, [
            StudyService.activeSpaces.map(space => ({ icon: space.icon, label: space.name, checked: space.id === sheet.spaceId, onClick: () => sheet.spaceId = space.id })),
            [{ icon: "block", label: Translation.tr("None"), checked: !sheet.spaceId, onClick: () => sheet.spaceId = "" }]
        ], { width: 240 })
    }

    SectionCaption {
        caption: Translation.tr("Columns")
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 2
        rowSpacing: 8
        columnSpacing: 8

        Repeater {
            model: ["todo", "doing", "review", "done"]

            SheetTextField {
                required property string modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                caption: DashboardFormat.statusName(modelData)
                placeholder: DashboardFormat.statusName(modelData)
                text: sheet.columnNames[index]
                onEdited: text => {
                    const names = sheet.columnNames.slice();
                    names[index] = text;
                    sheet.columnNames = names;
                }
            }
        }
    }

    footer: [
        SheetFooter {
            width: parent.width
            destructive: !sheet.creating
            secondaryText: sheet.creating ? Translation.tr("Cancel") : Translation.tr("Delete board")
            secondarySymbol: sheet.creating ? "" : "delete"
            primaryText: sheet.creating ? Translation.tr("Create board") : Translation.tr("Save")
            primarySymbol: sheet.creating ? "add" : "check"
            primaryEnabled: sheet.name.trim().length > 0
            onSecondaryClicked: {
                if (!sheet.creating) {
                    StudyService.deleteBoard(sheet.boardId);
                    sheet.host.toast(Translation.tr("Board deleted"), null, "delete");
                }
                sheet.host.closeSheet();
            }
            onPrimaryClicked: sheet.save()
        }
    ]
}

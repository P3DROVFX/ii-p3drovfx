pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.tasks

/** Dashboard › Tasks: List | Board | By date, with board or space chips. */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property var dash: page.host.dash

    readonly property var views: ["list", "board", "date"]
    readonly property string view: page.views.indexOf(page.params.view) >= 0 && !page.viewChosen ? page.params.view
        : (page.views.indexOf(StudyService.ui.tasksView) >= 0 ? StudyService.ui.tasksView : "board")
    property bool viewChosen: false
    property string spaceFilter: page.params.spaceId ?? ""

    function setView(view: string): void {
        page.viewChosen = true;
        StudyService.setUi("tasksView", view);
    }

    readonly property string pageTitle: Translation.tr("Tasks")
    readonly property string pageSubtitle: {
        const overdue = page.dash.overdueCount > 0 ? DashboardFormat.plural(page.dash.overdueCount, "%1 overdue", "%1 overdue") : "";
        if (page.view === "board") {
            const board = page.dash.board;
            return [board?.name ?? Translation.tr("No board"), DashboardFormat.plural(page.dash.boardCount, "%1 card", "%1 cards"),
                DashboardFormat.plural(page.dash.columns.doing.length, "%1 in progress", "%1 in progress"), overdue].filter(part => part).join(" · ");
        }
        return [DashboardFormat.plural(page.dash.openCount, "%1 open", "%1 open"),
            DashboardFormat.plural(page.dash.todayOpenCount, "%1 for today", "%1 for today"), overdue].filter(part => part).join(" · ");
    }

    function handleKey(event): bool {
        if (event.modifiers === Qt.ControlModifier && (event.key === Qt.Key_Left || event.key === Qt.Key_Right) && page.view === "board" && viewLoader.item)
            return viewLoader.item.moveSelected(event.key === Qt.Key_Left ? -1 : 1);
        if (event.modifiers !== Qt.NoModifier || page.host.sheetOpen || page.host.textFieldFocused())
            return false;
        const index = [Qt.Key_1, Qt.Key_2, Qt.Key_3].indexOf(event.key);
        if (index >= 0) {
            page.setView(page.views[index]);
            return true;
        }
        return false;
    }

    function createDefault(fromButton): bool {
        page.host.openSheet("task", { mode: "new", status: "todo", boardId: page.view === "board" && page.dash.boardId !== "none" ? page.dash.boardId : "", spaceId: page.spaceFilter });
        return true;
    }

    // Board chips (board view) or space chips (list and date views).
    readonly property var chips: page.view === "board"
        ? page.dash.boards.map(board => ({ id: board.id, label: board.name, count: page.dash.boardTaskCount(board.id) }))
            .concat(page.dash.tasks.some(task => !task.boardId) ? [{ id: "none", label: Translation.tr("No board"), count: page.dash.tasks.filter(task => !task.boardId).length }] : [])
        : [{ id: "", label: Translation.tr("All"), count: page.dash.openCount }].concat(StudyService.activeSpaces.map(space => ({
            id: space.id, label: space.name, icon: space.icon, count: page.dash.spaceTasks(space.id).filter(task => !task.done).length
        })))

    ColumnLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            SegmentedToggle {
                iconsOnly: page.host.settledWidth < 900
                showShortcutHints: page.host.showShortcutHints
                currentId: page.view
                model: [
                    { id: "list", label: Translation.tr("List"), icon: "checklist", shortcut: "1" },
                    { id: "board", label: Translation.tr("Board"), icon: "view_kanban", shortcut: "2" },
                    { id: "date", label: Translation.tr("By date"), icon: "event_note", shortcut: "3" }
                ]
                onSelected: id => page.setView(id)
            }

            Item {
                implicitWidth: 32
            }

            FilterChipRow {
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                model: page.chips
                currentId: page.view === "board" ? page.dash.boardId : page.spaceFilter
                onSelected: id => {
                    if (page.view === "board")
                        StudyService.setUi("boardId", id);
                    else
                        page.spaceFilter = id;
                }
            }

            Item {
                Layout.fillWidth: true
            }

            IconButton {
                id: filterButton
                symbol: "filter_list"
                bg: DashboardStyle.sc
                fg: DashboardStyle.onsc
                tooltip: Translation.tr("Boards and filters")
                onClicked: page.host.menu.openAtItem(filterButton, [[
                    { icon: "add", label: Translation.tr("New board"), onClick: () => page.host.openSheet("board", { mode: "new" }) },
                    { icon: "edit", label: Translation.tr("Edit board…"), disabled: !page.dash.board, onClick: () => page.host.openSheet("board", { mode: "edit", boardId: page.dash.boardId }) }
                ]], { align: "right", width: 220 })
            }
        }

        Loader {
            id: viewLoader
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: page.view === "list" ? listView : page.view === "date" ? dateView : boardView
        }
    }

    Component {
        id: boardView

        Item {
            function moveSelected(step) {
                return board.moveSelected(step);
            }

            TaskBoardView {
                id: board
                anchors.fill: parent
                visible: page.dash.board !== null || page.dash.boardId === "none"
                host: page.host
            }

            CardEmpty {
                anchors.fill: parent
                visible: !board.visible
                shape: DashboardStyle.shapeBoard
                symbol: "view_kanban"
                title: Translation.tr("No board yet")
                body: Translation.tr("A board sorts tasks by stage: To do, Doing, Review and Done.")
                actionLabel: Translation.tr("Create board")
                onActionTriggered: page.host.openSheet("board", { mode: "new" })
            }
        }
    }

    Component {
        id: listView

        TaskListView {
            host: page.host
            spaceFilter: page.spaceFilter
        }
    }

    Component {
        id: dateView

        TaskByDateView {
            spaceFilter: page.spaceFilter
            host: page.host
        }
    }
}

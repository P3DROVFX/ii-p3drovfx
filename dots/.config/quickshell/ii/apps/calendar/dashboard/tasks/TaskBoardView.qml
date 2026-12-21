pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * Tasks › Board: four columns of equal width. A dragged card follows the
 * pointer as a lifted pc copy; dropping it in a column sets its status (and
 * done) and its place in the board's order.
 */
Item {
    id: view

    required property var host
    readonly property var dash: view.host.dash
    readonly property string selectedId: view.host.sheetKind === "task" ? String(view.host.sheetProps.taskId ?? "") : ""

    property var dragTask: null
    property real dragHeight: 0
    property point dragPos: Qt.point(0, 0)
    property point grabOffset: Qt.point(0, 0)
    property string dropColumn: ""
    property int dropIndex: -1

    function startDrag(card): void {
        view.dragTask = card.task;
        view.dragHeight = card.height;
        const origin = card.mapToItem(view, 0, 0);
        view.grabOffset = Qt.point(card.width / 2, 24);
        proxy.width = card.width;
        view.dragPos = Qt.point(origin.x + card.width / 2, origin.y + 24);
    }

    function moveDrag(scenePos): void {
        if (!view.dragTask)
            return;
        view.dragPos = view.mapFromItem(null, scenePos.x, scenePos.y);
        for (let i = 0; i < columns.count; i++) {
            const column = columns.itemAt(i);
            if (column && column.containsScene(scenePos)) {
                view.dropColumn = column.columnId;
                view.dropIndex = column.indexAt(scenePos.y);
                return;
            }
        }
        view.dropColumn = "";
        view.dropIndex = -1;
    }

    function endDrag(scenePos): void {
        view.moveDrag(scenePos);
        const task = view.dragTask;
        const status = view.dropColumn;
        const index = view.dropIndex;
        view.dragTask = null;
        view.dropColumn = "";
        view.dropIndex = -1;
        if (task && status.length > 0)
            view.dash.moveTask(task.id, status, index);
    }

    // Ctrl+←/→ on the selected card.
    function moveSelected(step: int): bool {
        const task = view.dash.task(view.selectedId);
        if (!task)
            return false;
        const statuses = view.dash.statuses;
        const next = statuses.indexOf(task.status) + step;
        if (next < 0 || next >= statuses.length)
            return true;
        view.dash.moveTask(task.id, statuses[next], 0);
        return true;
    }

    RowLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        Repeater {
            id: columns
            model: view.dash.statuses

            KanbanColumn {
                required property string modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                columnId: modelData
                title: view.dash.columnName(view.dash.board, modelData)
                tasks: view.dash.columns[modelData] ?? []
                dash: view.dash
                selectedId: view.selectedId
                draggingId: view.dragTask?.id ?? ""
                dropIndex: view.dropColumn === modelData ? view.dropIndex : -1
                dropHeight: view.dragHeight
                onOpenRequested: id => view.host.openSheet("task", { taskId: id })
                onAddRequested: view.host.openSheet("task", { mode: "new", status: modelData, boardId: view.dash.boardId === "none" ? "" : view.dash.boardId })
                onCardDragStarted: card => view.startDrag(card)
                onCardDragMoved: pos => view.moveDrag(pos)
                onCardDragEnded: pos => view.endDrag(pos)
            }
        }
    }

    // The lifted card.
    Item {
        id: proxy
        visible: view.dragTask !== null
        x: view.dragPos.x - view.grabOffset.x
        y: view.dragPos.y - view.grabOffset.y
        height: proxyCard.height
        z: 10

        StyledRectangularShadow {
            target: proxyCard
        }

        KanbanCard {
            id: proxyCard
            width: proxy.width
            full: true
            dragging: true
            task: view.dragTask ?? ({ id: "", content: "", status: "todo", subtasks: [] })
            dash: view.dash
            enabled: false
            opacity: 1
        }
    }
}

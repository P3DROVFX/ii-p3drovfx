pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.tasks

/** Mini Kanban: board chips, four columns with their count, the nearest card and "+N cards". */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    readonly property var board: card.dash.board
    readonly property int doing: card.dash.columns.doing.length

    shape: DashboardStyle.shapeBoard
    icon: "view_kanban"
    title: Translation.tr("Board")
    subtitle: card.board ? [card.board.name, DashboardFormat.plural(card.dash.boardCount, "%1 card", "%1 cards"),
        DashboardFormat.plural(card.doing, "%1 in progress", "%1 in progress")].join(" · ") : Translation.tr("No boards")
    openTooltip: Translation.tr("Open board")
    onOpenRequested: card.host.openPage("tasks", { view: "board" })

    headerExtra: [
        FilterChipRow {
            Layout.maximumWidth: Math.max(0, card.width - 360)
            visible: card.dash.boards.length > 1
            chipHeight: DashboardStyle.chipHeight
            fontSize: 14
            model: card.dash.boards.slice(0, 4).map(board => ({ id: board.id, label: board.name }))
            currentId: card.dash.boardId
            onSelected: id => StudyService.setUi("boardId", id)
        }
    ]

    RowLayout {
        anchors.fill: parent
        visible: card.board !== null
        spacing: 12

        Repeater {
            model: card.dash.statuses

            ColumnLayout {
                id: column
                required property string modelData
                readonly property var tasks: card.dash.columns[column.modelData] ?? []
                readonly property var nearest: column.tasks.slice().sort((a, b) => (a.due ? a.due.getTime() : Infinity) - (b.due ? b.due.getTime() : Infinity))[0] ?? null

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                spacing: 8

                RowLayout {
                    Layout.preferredHeight: 24
                    spacing: 6

                    DText {
                        text: card.dash.columnName(card.board, column.modelData)
                        size: DashboardStyle.metaSize
                        weight: DashboardStyle.weightBold
                        elide: Text.ElideNone
                    }

                    Rectangle {
                        implicitHeight: 22
                        implicitWidth: Math.max(22, countText.implicitWidth + 12)
                        radius: 11
                        color: DashboardStyle.l2

                        DText {
                            id: countText
                            anchors.centerIn: parent
                            text: String(column.tasks.length)
                            size: DashboardStyle.smallSize
                            weight: DashboardStyle.weightBold
                            color: DashboardStyle.sub
                            elide: Text.ElideNone
                        }
                    }
                }

                KanbanCard {
                    Layout.fillWidth: true
                    visible: column.nearest !== null
                    task: column.nearest ?? ({ id: "", content: "", status: column.modelData, subtasks: [] })
                    dash: card.dash
                    onOpenRequested: id => {
                        card.host.openPage("tasks", { view: "board" });
                        card.host.openSheet("task", { taskId: id });
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    visible: column.tasks.length > 1
                    implicitHeight: 36
                    buttonRadius: 18
                    colBackground: DashboardStyle.l2
                    colBackgroundHover: DashboardStyle.l2Hover
                    colRipple: DashboardStyle.l2Active
                    onClicked: card.host.openPage("tasks", { view: "board" })

                    contentItem: DText {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: DashboardFormat.plural(column.tasks.length - 1, "+%1 card", "+%1 cards")
                        size: DashboardStyle.metaSize
                        weight: DashboardStyle.weightSemi
                        color: DashboardStyle.sub
                    }
                }

                Item {
                    Layout.fillHeight: true
                }
            }
        }
    }

    CardEmpty {
        anchors.fill: parent
        visible: card.board === null
        shape: DashboardStyle.shapeBoard
        symbol: "view_kanban"
        title: Translation.tr("No board yet")
        body: Translation.tr("A board sorts tasks by stage: To do, Doing, Review and Done.")
        actionLabel: Translation.tr("Create board")
        onActionTriggered: card.host.openSheet("board", { mode: "new" })
    }
}

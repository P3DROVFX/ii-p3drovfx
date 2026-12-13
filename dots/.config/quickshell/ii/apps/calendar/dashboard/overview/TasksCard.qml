pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.tasks

/** Today's tasks, then overdue, then done today: four at most. */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    readonly property var rows: card.dash.overviewTasks

    shape: DashboardStyle.shapeTasks
    icon: "checklist"
    title: Translation.tr("Tasks")
    subtitle: card.rows.length === 0 ? Translation.tr("Nothing for today")
        : card.dash.todayOpenCount === 0 && card.dash.overdueCount === 0 ? Translation.tr("Nothing for today · %1").arg(DashboardFormat.plural(card.dash.openCount, "%1 open", "%1 open"))
        : [DashboardFormat.plural(card.dash.todayOpenCount, "%1 for today", "%1 for today"),
           card.dash.overdueCount > 0 ? DashboardFormat.plural(card.dash.overdueCount, "%1 overdue", "%1 overdue") : ""].filter(part => part).join(" · ")
    openTooltip: Translation.tr("Open tasks")
    onOpenRequested: card.host.openPage("tasks", { view: "list" })

    ColumnLayout {
        width: parent.width
        spacing: DashboardStyle.groupGap
        visible: card.rows.length > 0

        Repeater {
            model: card.rows

            TaskRow {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                task: modelData
                dash: card.dash
                position: index
                count: card.rows.length
                onOpenRequested: id => card.host.openTask(id)
            }
        }
    }

    CardEmpty {
        anchors.fill: parent
        visible: card.rows.length === 0
        shape: DashboardStyle.shapeTasks
        symbol: "checklist"
        title: Translation.tr("No tasks for today")
        body: Translation.tr("Create a task or connect Google Tasks or TickTick in the settings.")
        actionLabel: Translation.tr("New task")
        onActionTriggered: card.host.openSheet("task", { mode: "new" })
    }
}

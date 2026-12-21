pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * Tasks › List: Overdue, Today (with quick add), This week, Later and No date;
 * empty groups are left out. `spaceFilter` "" shows every space.
 */
Rectangle {
    id: view

    required property var host
    property string spaceFilter: ""
    readonly property var dash: view.host.dash
    readonly property string selectedId: view.host.sheetKind === "task" ? String(view.host.sheetProps.taskId ?? "") : ""

    readonly property var members: view.spaceFilter ? new Set(view.dash.spaceTasks(view.spaceFilter).map(item => item.id)) : null

    function keep(task): bool {
        return !view.members || view.members.has(task.id);
    }

    readonly property var groups: {
        const g = view.dash.taskGroups;
        return [
            { id: "overdue", caption: Translation.tr("Overdue"), tasks: g.overdue.filter(view.keep), error: true },
            { id: "today", caption: Translation.tr("Today"), tasks: g.today.filter(view.keep) },
            { id: "week", caption: Translation.tr("This week"), tasks: g.week.filter(view.keep) },
            { id: "later", caption: Translation.tr("Later"), tasks: g.later.filter(view.keep) },
            { id: "undated", caption: Translation.tr("No date"), tasks: g.undated.filter(view.keep) }
        ].filter(group => group.tasks.length > 0 || group.id === "today");
    }

    radius: DashboardStyle.radiusCard
    color: DashboardStyle.l1

    StyledFlickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 16
        contentWidth: width
        contentHeight: body.implicitHeight
        clip: true

        ColumnLayout {
            id: body
            width: flick.width
            spacing: 14

            Repeater {
                model: view.groups

                ColumnLayout {
                    id: group
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.leftMargin: 6
                        spacing: 8

                        DText {
                            text: group.modelData.caption.toUpperCase()
                            size: 14
                            weight: DashboardStyle.weightBold
                            tracking: 0.2
                            color: group.modelData.error ? DashboardStyle.er : DashboardStyle.sub
                            elide: Text.ElideNone
                            Accessible.role: Accessible.Heading
                        }

                        DText {
                            text: String(group.modelData.tasks.length)
                            size: DashboardStyle.smallSize
                            weight: DashboardStyle.weightBold
                            color: DashboardStyle.sub
                            elide: Text.ElideNone
                        }
                    }

                    QuickAddRow {
                        Layout.fillWidth: true
                        visible: group.modelData.id === "today"
                        onSubmitted: (text, open) => {
                            const id = view.dash.createTask({ content: text, due: view.dash.todayKey, spaceId: view.spaceFilter || null });
                            if (open && id)
                                view.host.openSheet("task", { taskId: id });
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: DashboardStyle.groupGap

                        Repeater {
                            model: group.modelData.tasks

                            TaskListRow {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                task: modelData
                                host: view.host
                                position: index
                                count: group.modelData.tasks.length
                                selected: view.selectedId === modelData.id
                            }
                        }
                    }
                }
            }
        }
    }
}

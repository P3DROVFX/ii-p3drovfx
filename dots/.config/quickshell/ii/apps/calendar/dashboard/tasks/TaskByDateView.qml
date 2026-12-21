pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "../DashboardLogic.js" as Logic

/**
 * Tasks › By date: the days of a week (three below 1100 px) with compact
 * task rows, today's header on pc, and a "No date" band. Dropping a row on
 * another day changes its due date.
 */
Item {
    id: view

    required property var host
    readonly property var dash: view.host.dash
    readonly property bool three: view.host.width < DashboardStyle.mediumMin
    property string spaceFilter: ""
    readonly property var filtered: view.spaceFilter ? view.dash.spaceTasks(view.spaceFilter) : view.dash.tasks
    property int offset: 0   // weeks (or 3-day pages) from the current one

    readonly property var days: {
        const out = [];
        if (view.three) {
            const start = Logic.addDays(view.dash.today, -1 + view.offset * 3);
            for (let i = 0; i < 3; i++)
                out.push(Logic.addDays(start, i));
        } else {
            const start = Logic.addDays(Logic.weekStart(view.dash.today, view.dash.firstDay), view.offset * 7);
            for (let i = 0; i < 7; i++)
                out.push(Logic.addDays(start, i));
        }
        return out;
    }

    property var dragTask: null
    property point dragPos: Qt.point(0, 0)
    property string dropDay: ""

    function tasksOn(day): var {
        const key = Logic.dateKey(day);
        return view.filtered.filter(task => task.dueKey === key && (!task.done || task.dueKey === view.dash.todayKey));
    }

    function dayAt(scenePos): string {
        for (let i = 0; i < dayRepeater.count; i++) {
            const item = dayRepeater.itemAt(i);
            const p = item.mapFromItem(null, scenePos.x, scenePos.y);
            if (p.x >= 0 && p.x <= item.width && p.y >= 0 && p.y <= item.height)
                return item.key;
        }
        const p = undated.mapFromItem(null, scenePos.x, scenePos.y);
        if (p.x >= 0 && p.x <= undated.width && p.y >= 0 && p.y <= undated.height)
            return "none";
        return "";
    }

    function handleKey(event): bool {
        return false;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            IconButton {
                symbol: "chevron_left"
                bg: DashboardStyle.l1
                tooltip: view.three ? Translation.tr("Previous days") : Translation.tr("Previous week")
                onClicked: view.offset--
            }

            IconButton {
                symbol: "chevron_right"
                bg: DashboardStyle.l1
                tooltip: view.three ? Translation.tr("Next days") : Translation.tr("Next week")
                onClicked: view.offset++
            }

            DButton {
                variant: "tonal"
                label: Translation.tr("Today")
                enabled: view.offset !== 0
                onClicked: view.offset = 0
            }

            DText {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                text: DashboardFormat.dayMonth(view.days[0]) + " – " + DashboardFormat.dayMonth(view.days[view.days.length - 1])
                size: 16
                weight: DashboardStyle.weightTitle
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            Repeater {
                id: dayRepeater
                model: view.days

                Rectangle {
                    id: dayColumn
                    required property var modelData
                    readonly property string key: Logic.dateKey(dayColumn.modelData)
                    readonly property bool isToday: dayColumn.key === view.dash.todayKey
                    readonly property var tasks: view.tasksOn(dayColumn.modelData)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    radius: DashboardStyle.radiusColumn
                    color: view.dropDay === dayColumn.key ? DashboardStyle.l2 : DashboardStyle.l1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 52
                            radius: 18
                            color: dayColumn.isToday ? DashboardStyle.pc : "transparent"

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 0

                                DText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: DashboardFormat.capitalize(DashboardFormat.weekdayShort(dayColumn.modelData))
                                    size: DashboardStyle.smallSize
                                    weight: DashboardStyle.weightBold
                                    color: dayColumn.isToday ? DashboardStyle.onpc : DashboardStyle.sub
                                    elide: Text.ElideNone
                                }

                                DText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: String(dayColumn.modelData.getDate())
                                    size: 20
                                    weight: DashboardStyle.weightTitle
                                    color: dayColumn.isToday ? DashboardStyle.onpc : DashboardStyle.tx
                                    elide: Text.ElideNone
                                }
                            }
                        }

                        StyledFlickable {
                            id: dayFlick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: dayList.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: dayList
                                width: dayFlick.width
                                spacing: DashboardStyle.groupGap

                                Repeater {
                                    model: dayColumn.tasks

                                    DayTaskChip {
                                        required property var modelData
                                        required property int index
                                        task: modelData
                                        position: index
                                        count: dayColumn.tasks.length
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // "No date" band.
        Rectangle {
            id: undated
            readonly property var tasks: view.filtered.filter(task => !task.done && !task.dueKey)
            Layout.fillWidth: true
            implicitHeight: 64
            radius: DashboardStyle.radiusColumn
            color: view.dropDay === "none" ? DashboardStyle.l2 : DashboardStyle.l1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 8
                spacing: 12

                DText {
                    text: Translation.tr("No date").toUpperCase()
                    size: DashboardStyle.metaSize
                    weight: DashboardStyle.weightBold
                    tracking: 0.2
                    color: DashboardStyle.sub
                    elide: Text.ElideNone
                }

                HorizontalStrip {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    rowWidth: undatedRow.implicitWidth
                    increment: 226

                    Row {
                        id: undatedRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Repeater {
                            model: undated.tasks

                            DayTaskChip {
                                required property var modelData
                                width: 220
                                task: modelData
                            }
                        }
                    }
                }
            }
        }
    }

    // The lifted row.
    Rectangle {
        visible: view.dragTask !== null
        x: view.dragPos.x - width / 2
        y: view.dragPos.y - height / 2
        z: 10
        width: 200
        height: 44
        radius: 22
        color: DashboardStyle.pc
        scale: 1.02

        DText {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            verticalAlignment: Text.AlignVCenter
            text: view.dragTask?.content ?? ""
            size: 14
            weight: DashboardStyle.weightSemi
            color: DashboardStyle.onpc
        }
    }

    component DayTaskChip: RippleButton {
        id: chip
        required property var task
        property int position: 0
        property int count: 1
        readonly property real topR: chip.position === 0 ? 16 : DashboardStyle.radiusGroupInner
        readonly property real bottomR: chip.position === chip.count - 1 ? 16 : DashboardStyle.radiusGroupInner

        Layout.fillWidth: true
        implicitHeight: Math.max(44, chipText.implicitHeight + 16)
        opacity: view.dragTask?.id === chip.task.id ? 0.35 : 1
        topLeftRadius: chip.topR
        topRightRadius: chip.topR
        bottomLeftRadius: chip.bottomR
        bottomRightRadius: chip.bottomR
        colBackground: DashboardStyle.l2
        colBackgroundHover: DashboardStyle.l2Hover
        colRipple: DashboardStyle.l2Active
        Accessible.name: chip.task.content
        onClicked: view.host.openSheet("task", { taskId: chip.task.id })

        DragHandler {
            id: chipDrag
            target: null
            dragThreshold: 8
            onActiveChanged: {
                if (chipDrag.active) {
                    view.dragTask = chip.task;
                } else {
                    const target = view.dropDay;
                    const task = view.dragTask;
                    view.dragTask = null;
                    view.dropDay = "";
                    if (task && target.length > 0)
                        view.dash.updateTask(task.id, { due: target === "none" ? null : target });
                }
            }
            onCentroidChanged: {
                if (!chipDrag.active)
                    return;
                const p = chipDrag.centroid.scenePosition;
                view.dragPos = view.mapFromItem(null, p.x, p.y);
                view.dropDay = view.dayAt(p);
            }
        }

        contentItem: RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 10
            spacing: 6

            Rectangle {
                implicitWidth: 20
                implicitHeight: 20
                radius: 10
                color: chip.task.done ? DashboardStyle.p : DashboardStyle.hst

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: chip.task.done
                    text: "check"
                    iconSize: 15
                    color: DashboardStyle.onp
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.dash.toggleDone(chip.task.id)
                }
            }

            DText {
                id: chipText
                Layout.fillWidth: true
                text: chip.task.content
                size: 13
                lineHeightPx: 17
                weight: DashboardStyle.weightSemi
                color: chip.task.done ? DashboardStyle.sub : DashboardStyle.tx
                font.strikeout: chip.task.done
                wrapMode: Text.Wrap
                maximumLineCount: 2
            }
        }
    }
}

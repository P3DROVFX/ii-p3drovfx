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
 * A habit row (62 high, grouped corners 23/6): shape + icon, name, metas,
 * the last 14 days and a 44 check for today. The selected row (the hero's
 * habit) is on pc.
 */
RippleButton {
    id: row

    required property var habit
    required property var host
    property int position: 0
    property int count: 1
    property bool selected: false
    property int days: 14
    readonly property var dash: row.host.dash
    readonly property bool doneToday: Logic.isDone(row.habit, row.dash.today)
    readonly property color fg: row.selected ? DashboardStyle.onpc : DashboardStyle.tx
    readonly property real topR: row.position === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property real bottomR: row.position === row.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property var space: row.habit.spaceId ? StudyService.spaceById(row.habit.spaceId) : null

    readonly property var metas: {
        const out = [];
        const habit = row.habit;
        if (habit.schedule.everyHours)
            out.push({ icon: "notifications", text: Translation.tr("every %1 h").arg(habit.schedule.everyHours) });
        else if (habit.schedule.time)
            out.push({ icon: habit.automations.calendar ? "event" : "schedule", text: habit.schedule.time });
        else
            out.push({ icon: "schedule", text: Translation.tr("Any time") });
        if (habit.automations.pomodoro) {
            const plan = Logic.focusPlan(habit.schedule.durationMin, TimerService.focusTime, TimerService.breakTime);
            out.push({ icon: "timer", text: plan.cycles + "×" + plan.focusMin });
        }
        if (habit.automations.reminderMin)
            out.push({ icon: "notifications", text: Translation.tr("%1 min before").arg(habit.automations.reminderMin) });
        if (row.space)
            out.push({ icon: "auto_stories", text: row.space.name });
        return out;
    }

    signal selectRequested()

    Layout.fillWidth: true
    implicitHeight: 62
    topLeftRadius: row.topR
    topRightRadius: row.topR
    bottomLeftRadius: row.bottomR
    bottomRightRadius: row.bottomR
    toggled: row.selected
    colBackground: DashboardStyle.l1
    colBackgroundHover: DashboardStyle.l1Hover
    colBackgroundToggled: DashboardStyle.pc
    colBackgroundToggledHover: DashboardStyle.pcHover
    colRipple: DashboardStyle.l1Active
    Accessible.name: row.habit.name
    onClicked: row.selectRequested()
    onDoubleClicked: row.host.openSheet("habit", { mode: "edit", habitId: row.habit.id })
    altAction: () => row.host.menu.openAtItem(row, [[
        { icon: "edit", label: Translation.tr("Edit"), onClick: () => row.host.openSheet("habit", { mode: "edit", habitId: row.habit.id }) },
        { icon: "archive", label: Translation.tr("Archive"), onClick: () => StudyService.updateHabit(row.habit.id, { archived: true }) }
    ]], { align: "right", width: 200 })

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 12

        ShapeIcon {
            size: 42
            shape: DashboardStyle.shapeByName(row.habit.shape, MaterialShape.Shape.Cookie9Sided)
            color: row.selected ? DashboardStyle.onpc : DashboardStyle.tc
            symbol: row.habit.icon
            iconSize: 21
            iconColor: row.selected ? DashboardStyle.pc : DashboardStyle.ontc
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            DText {
                Layout.fillWidth: true
                text: row.habit.name
                size: 16
                lineHeightPx: 21
                weight: DashboardStyle.weightTitle
                color: row.fg
            }

            Row {
                spacing: 10
                opacity: 0.85

                Repeater {
                    model: row.metas

                    Row {
                        id: meta
                        required property var modelData
                        spacing: 3

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: meta.modelData.icon
                            iconSize: 15
                            color: row.selected ? DashboardStyle.onpc : DashboardStyle.sub
                        }

                        DText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: meta.modelData.text
                            size: 12
                            weight: DashboardStyle.weightSemi
                            color: row.selected ? DashboardStyle.onpc : DashboardStyle.sub
                            elide: Text.ElideNone
                        }
                    }
                }
            }
        }

        Row {
            visible: row.width > 520
            spacing: 3
            Accessible.name: Translation.tr("Last %1 days").arg(row.days)

            Repeater {
                model: row.dash.habitDays(row.days)

                HabitDot {
                    required property var modelData
                    size: 14
                    cornerRadius: 4
                    dotState: row.dash.dotState(row.habit, modelData)
                    dayLabel: DashboardFormat.dayMonth(modelData)
                    colDone: row.selected ? DashboardStyle.onpc : DashboardStyle.p
                    colMissed: row.selected ? DashboardStyle.tint(DashboardStyle.onpc, 18) : DashboardStyle.hst
                    colPending: row.selected ? DashboardStyle.tint(DashboardStyle.onpc, 30) : DashboardStyle.sc
                    colOff: row.selected ? DashboardStyle.tint(DashboardStyle.onpc, 8) : DashboardStyle.tint(DashboardStyle.hst, 50)
                }
            }
        }

        IconButton {
            size: 44
            symbol: row.doneToday ? "check" : "add"
            iconFill: row.doneToday ? 1 : 0
            bg: row.doneToday ? (row.selected ? DashboardStyle.onpc : DashboardStyle.p) : (row.selected ? DashboardStyle.tint(DashboardStyle.onpc, 18) : DashboardStyle.sc)
            fg: row.doneToday ? (row.selected ? DashboardStyle.pc : DashboardStyle.onp) : (row.selected ? DashboardStyle.onpc : DashboardStyle.onsc)
            tooltip: row.doneToday ? Translation.tr("Undo %1").arg(row.habit.name) : Translation.tr("Check %1 today").arg(row.habit.name)
            Accessible.role: Accessible.CheckBox
            Accessible.checkable: true
            Accessible.checked: row.doneToday
            onClicked: row.dash.toggleCheckIn(row.habit.id, row.dash.today)
        }
    }
}

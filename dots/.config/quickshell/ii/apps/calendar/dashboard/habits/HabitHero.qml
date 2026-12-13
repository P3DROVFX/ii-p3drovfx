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
 * Habits › hero (colTertiaryContainer, 400 wide): the featured habit's
 * streak, best streak, this month, the month heatmap, its links and the
 * "Mark done today" / "Edit" buttons.
 */
Rectangle {
    id: root

    required property var host
    property var habit: null
    readonly property var dash: root.host.dash
    readonly property var today: root.dash.today
    readonly property int streak: root.habit ? Logic.streak(root.habit, root.today) : 0
    readonly property int best: root.habit ? Logic.bestStreak(root.habit, root.today) : 0
    readonly property var month: root.habit ? Logic.monthCheckins(root.habit, root.today) : { done: 0, total: 0 }
    readonly property bool doneToday: root.habit ? Logic.isDone(root.habit, root.today) : false
    readonly property color fg: DashboardStyle.ontc
    readonly property var space: root.habit?.spaceId ? StudyService.spaceById(root.habit.spaceId) : null

    readonly property var chips: {
        const out = [];
        const habit = root.habit;
        if (!habit)
            return out;
        if (habit.automations.calendar && habit.schedule.time)
            out.push({ icon: "event", label: Translation.tr("Event %1").arg(habit.schedule.time) });
        if (habit.automations.pomodoro) {
            const plan = Logic.focusPlan(habit.schedule.durationMin, TimerService.focusTime, TimerService.breakTime);
            out.push({ icon: "timer", label: Translation.tr("Pomodoro %1 × %2").arg(plan.cycles).arg(plan.focusMin) });
        }
        if (habit.automations.reminderMin)
            out.push({ icon: "notifications", label: Translation.tr("Reminder %1 min before").arg(habit.automations.reminderMin) });
        if (root.space)
            out.push({ icon: "auto_stories", label: Translation.tr("Space %1").arg(root.space.name) });
        return out;
    }

    // The month as weeks of 7 cells, padded at the start.
    readonly property var cells: {
        const first = new Date(root.today.getFullYear(), root.today.getMonth(), 1);
        const offset = (first.getDay() - root.dash.firstDay + 7) % 7;
        const days = new Date(root.today.getFullYear(), root.today.getMonth() + 1, 0).getDate();
        const out = [];
        for (let i = 0; i < offset; i++)
            out.push(null);
        for (let d = 1; d <= days; d++)
            out.push(new Date(root.today.getFullYear(), root.today.getMonth(), d));
        return out;
    }

    radius: DashboardStyle.radiusCard
    color: DashboardStyle.tc
    clip: true

    MaterialShape {
        x: root.width - 300
        y: root.height - 470
        width: 560
        height: 560
        implicitSize: 560
        shape: MaterialShape.Shape.Sunny
        color: DashboardStyle.tint(root.fg, 7)
        enabled: false
    }

    CardEmpty {
        anchors.centerIn: parent
        width: parent.width - 48
        visible: root.habit === null
        shape: DashboardStyle.shapeHabits
        symbol: "local_fire_department"
        title: Translation.tr("No habits yet")
        body: Translation.tr("A habit can become a recurring event with focus sessions.")
        actionLabel: Translation.tr("New habit")
        onActionTriggered: root.host.openSheet("habit", { mode: "new" })
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        visible: root.habit !== null
        spacing: 0

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Pill {
                symbol: "local_fire_department"
                label: root.streak > 0 ? Translation.tr("Active streak") : Translation.tr("No streak yet")
                bg: DashboardStyle.tint(root.fg, 16)
                fg: root.fg
            }

            Pill {
                symbol: "event_repeat"
                label: root.habit ? root.dash.habitSchedule(root.habit) : ""
                bg: DashboardStyle.tint(root.fg, 16)
                fg: root.fg
            }
        }

        RowLayout {
            Layout.topMargin: 20
            spacing: 18

            Item {
                implicitWidth: 112
                implicitHeight: 112

                MaterialShape {
                    anchors.fill: parent
                    implicitSize: 112
                    shape: MaterialShape.Shape.Sunny
                    color: DashboardStyle.tint(root.fg, 14)
                }

                ShapeIcon {
                    x: 18
                    y: 18
                    size: 76
                    shape: DashboardStyle.shapeByName(root.habit?.shape, MaterialShape.Shape.Cookie9Sided)
                    color: root.fg
                    symbol: root.habit?.icon ?? ""
                    iconSize: 38
                    iconColor: DashboardStyle.tc
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                DText {
                    text: Translation.tr("Best streak")
                    size: 14
                    weight: DashboardStyle.weightMedium
                    color: root.fg
                    opacity: 0.8
                }

                DText {
                    Layout.fillWidth: true
                    text: DashboardFormat.daysText(root.best)
                    size: DashboardStyle.heroCountdownSize
                    lineHeightPx: DashboardStyle.heroCountdownLine
                    weight: DashboardStyle.weightTitle
                    tracking: -0.3
                    color: root.fg
                }

                DText {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    text: Translation.tr("This month: %1 of %2 days").arg(root.month.done).arg(root.month.total)
                    size: 13
                    color: root.fg
                    opacity: 0.8
                }
            }
        }

        DText {
            Layout.fillWidth: true
            Layout.topMargin: 14
            text: Translation.tr("%1 · current streak").arg(root.habit?.name ?? "")
            size: 14
            weight: DashboardStyle.weightMedium
            color: root.fg
            opacity: 0.8
        }

        DText {
            Layout.fillWidth: true
            text: DashboardFormat.daysText(root.streak)
            size: DashboardStyle.heroTitleSize
            lineHeightPx: DashboardStyle.heroTitleLine
            weight: DashboardStyle.weightBold
            tracking: -1.2
            color: root.fg
            Accessible.role: Accessible.Heading
        }

        DText {
            Layout.topMargin: 14
            Layout.bottomMargin: 8
            text: DashboardFormat.monthName(root.today).toUpperCase()
            size: DashboardStyle.captionSize
            weight: DashboardStyle.weightBold
            tracking: 0.2
            color: root.fg
            opacity: 0.8
        }

        // Heatmap.
        Grid {
            columns: 7
            spacing: 6

            Repeater {
                model: root.cells

                HabitDot {
                    required property var modelData
                    visible: true
                    opacity: modelData === null ? 0 : 1
                    size: 22
                    cornerRadius: 6
                    dotState: modelData === null || !root.habit ? "off" : Logic.dotState(root.habit, modelData, root.today)
                    dayLabel: modelData ? DashboardFormat.dayMonth(modelData) : ""
                    colDone: root.fg
                    colMissed: DashboardStyle.tint(root.fg, 14)
                    colPending: DashboardStyle.tint(root.fg, 14)
                    colOff: DashboardStyle.tint(root.fg, 7)
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 14
            visible: root.chips.length > 0
            spacing: 6

            Repeater {
                model: root.chips

                Pill {
                    required property var modelData
                    symbol: modelData.icon
                    label: modelData.label
                    bg: DashboardStyle.tint(root.fg, 16)
                    fg: root.fg
                }
            }
        }

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: 14
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: "custom"
                bg: root.fg
                fg: DashboardStyle.tc
                symbol: root.doneToday ? "undo" : "check"
                iconFill: 1
                fontSize: 16
                label: root.doneToday ? Translation.tr("Undo today") : Translation.tr("Mark done today")
                Accessible.role: Accessible.CheckBox
                Accessible.checkable: true
                Accessible.checked: root.doneToday
                onClicked: root.dash.toggleCheckIn(root.habit.id, root.today)
            }

            DButton {
                implicitHeight: 52
                variant: "custom"
                bg: DashboardStyle.tint(root.fg, 16)
                fg: root.fg
                symbol: "edit"
                fontSize: 16
                label: Translation.tr("Edit")
                onClicked: root.host.openSheet("habit", { mode: "edit", habitId: root.habit.id })
            }
        }
    }
}

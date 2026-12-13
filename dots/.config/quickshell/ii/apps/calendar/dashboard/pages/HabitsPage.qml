pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.habits
import "../DashboardLogic.js" as Logic

/**
 * Dashboard › Habits: the featured habit's hero on the left; on the right
 * the category chips, "This week" and the habit rows with 14 days each.
 * Below 1100 px (or 1400 with a sheet) the hero joins one scrolling column.
 */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property var dash: page.host.dash
    property string selectedId: String(page.params.habitId ?? "")
    property string category: ""
    readonly property var selected: (page.selectedId ? StudyService.habitById(page.selectedId) : null) ?? page.dash.featuredHabit
    readonly property var shown: page.category ? page.dash.habits.filter(habit => page.dash.habitCategory(habit) === page.category) : page.dash.habits
    readonly property real layoutWidth: page.host.sheetOpen ? page.host.settledWidth : page.width
    readonly property bool sideBySide: page.layoutWidth >= DashboardStyle.mediumMin - DashboardStyle.pagePadding * 2

    readonly property string pageTitle: Translation.tr("Habits")
    readonly property string pageSubtitle: {
        const parts = [DashboardFormat.capitalize(DashboardFormat.weekdayShort(page.dash.today)) + ", " + DashboardFormat.dayMonth(page.dash.today)];
        if (page.dash.habitsToday.length > 0)
            parts.push(Translation.tr("%1 of %2 done today").arg(page.dash.habitsDoneToday).arg(page.dash.habitsToday.length));
        const now = page.dash.now;
        const next = page.dash.habitsToday.filter(habit => habit.schedule.time && !Logic.isDone(habit, page.dash.today))
            .map(habit => ({ habit: habit, at: new Date(now.getFullYear(), now.getMonth(), now.getDate(), Number(habit.schedule.time.slice(0, 2)), Number(habit.schedule.time.slice(3, 5))) }))
            .filter(item => item.at >= now).sort((a, b) => a.at - b.at)[0];
        if (next)
            parts.push(Translation.tr("next: %1 %2").arg(next.habit.name).arg(next.habit.schedule.time));
        return parts.join(" · ");
    }

    function handleKey(event): bool {
        return false;
    }

    function createDefault(fromButton): bool {
        page.host.openSheet("habit", { mode: "new" });
        return true;
    }

    readonly property var chips: {
        const count = id => page.dash.habits.filter(habit => page.dash.habitCategory(habit) === id).length;
        const out = [{ id: "", label: Translation.tr("All"), count: page.dash.habits.length }];
        if (count("study") > 0)
            out.push({ id: "study", label: Translation.tr("Studies"), icon: "school", count: count("study") });
        if (count("health") > 0)
            out.push({ id: "health", label: Translation.tr("Health"), icon: "favorite", count: count("health") });
        if (count("other") > 0 && out.length > 1)
            out.push({ id: "other", label: Translation.tr("Other"), icon: "category", count: count("other") });
        return out;
    }

    RowLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        HabitHero {
            visible: page.sideBySide
            Layout.preferredWidth: DashboardStyle.heroWidth
            Layout.fillHeight: true
            host: page.host
            habit: page.selected
        }

        StyledFlickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: column.implicitHeight
            clip: true

            ColumnLayout {
                id: column
                width: flick.width
                spacing: DashboardStyle.gap

                HabitHero {
                    visible: !page.sideBySide
                    Layout.fillWidth: true
                    Layout.preferredHeight: 700
                    host: page.host
                    habit: page.selected
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    FilterChipRow {
                        Layout.fillWidth: true
                        Layout.maximumWidth: implicitWidth
                        model: page.chips
                        currentId: page.category
                        onSelected: id => page.category = id
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    DText {
                        text: Translation.tr("Last %1 days").arg(14)
                        size: 13
                        weight: DashboardStyle.weightSemi
                        color: DashboardStyle.sub
                        elide: Text.ElideNone
                    }
                }

                HabitWeekChart {
                    Layout.fillWidth: true
                    Layout.preferredHeight: implicitHeight
                    host: page.host
                    habits: page.shown
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: DashboardStyle.groupGap

                    Repeater {
                        model: page.shown

                        HabitRow {
                            required property var modelData
                            required property int index
                            habit: modelData
                            host: page.host
                            position: index
                            count: page.shown.length
                            selected: page.selected?.id === modelData.id
                            onSelectRequested: page.selectedId = modelData.id
                        }
                    }
                }

                CardEmpty {
                    Layout.fillWidth: true
                    visible: page.dash.habits.length === 0
                    shape: DashboardStyle.shapeHabits
                    symbol: "local_fire_department"
                    title: Translation.tr("No habits yet")
                    body: Translation.tr("Habits become recurring events, with a focus session if you want.")
                    actionLabel: Translation.tr("New habit")
                    onActionTriggered: page.host.openSheet("habit", { mode: "new" })
                }
            }
        }
    }
}

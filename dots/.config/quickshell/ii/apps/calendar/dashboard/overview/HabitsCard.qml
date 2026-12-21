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

/** This week of up to four habits, a dot per day; today's dot checks in. */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    readonly property var habits: card.dash.habits.slice(0, 4)
    readonly property var weekDays: {
        const start = Logic.weekStart(card.dash.today, card.dash.firstDay);
        const days = [];
        for (let i = 0; i < 7; i++)
            days.push(Logic.addDays(start, i));
        return days;
    }

    contentGap: 10
    shape: DashboardStyle.shapeHabits
    icon: "local_fire_department"
    title: Translation.tr("Habits")
    subtitle: card.habits.length === 0 ? Translation.tr("No habits")
        : [Translation.tr("%1 of %2 today").arg(card.dash.habitsDoneToday).arg(card.dash.habitsToday.length),
           card.dash.bestCurrentStreak > 1 ? DashboardFormat.plural(card.dash.bestCurrentStreak, "%1-day streak", "%1-day streak") : ""].filter(part => part).join(" · ")
    openTooltip: Translation.tr("Open habits")
    onOpenRequested: card.host.openPage("habits", {})

    ColumnLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        visible: card.habits.length > 0
        spacing: 0

        Row {
            Layout.alignment: Qt.AlignRight
            Layout.rightMargin: 12
            spacing: 4

            Repeater {
                model: card.weekDays

                DText {
                    required property var modelData
                    width: 14
                    horizontalAlignment: Text.AlignHCenter
                    text: DashboardFormat.weekdayNarrow(modelData)
                    size: 11
                    weight: DashboardStyle.weightBold
                    color: Logic.sameDay(modelData, card.dash.today) ? DashboardStyle.tx : DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: DashboardStyle.groupGap

            Repeater {
                model: card.habits

                Rectangle {
                    id: habitRow
                    required property var modelData
                    required property int index
                    readonly property bool automated: card.dash.habitAutomated(habitRow.modelData)
                    readonly property real topR: habitRow.index === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
                    readonly property real bottomR: habitRow.index === card.habits.length - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner

                    Layout.fillWidth: true
                    implicitHeight: DashboardStyle.habitRowHeight
                    topLeftRadius: habitRow.topR
                    topRightRadius: habitRow.topR
                    bottomLeftRadius: habitRow.bottomR
                    bottomRightRadius: habitRow.bottomR
                    color: rowMouse.containsMouse ? Qt.tint(DashboardStyle.l2, DashboardStyle.tint(DashboardStyle.tx, 5)) : DashboardStyle.l2

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.host.openPage("habits", { habitId: habitRow.modelData.id })
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 12
                        spacing: 10

                        ShapeIcon {
                            size: 36
                            shape: habitRow.automated ? DashboardStyle.shapeByName(habitRow.modelData.shape, DashboardStyle.habitShapes[habitRow.index % DashboardStyle.habitShapes.length]) : MaterialShape.Shape.Circle
                            color: habitRow.automated ? DashboardStyle.tc : DashboardStyle.hst
                            symbol: habitRow.modelData.icon || "local_fire_department"
                            iconSize: 18
                            iconColor: habitRow.automated ? DashboardStyle.ontc : DashboardStyle.sub
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            DText {
                                Layout.fillWidth: true
                                text: habitRow.modelData.name
                                size: 14
                                lineHeightPx: 18
                                weight: DashboardStyle.weightTitle
                            }

                            DText {
                                Layout.fillWidth: true
                                text: card.dash.habitMeta(habitRow.modelData)
                                size: DashboardStyle.smallSize
                                lineHeightPx: 16
                                color: DashboardStyle.sub
                            }
                        }

                        Row {
                            spacing: 4

                            Repeater {
                                model: card.weekDays

                                HabitDot {
                                    required property var modelData
                                    readonly property bool isToday: Logic.sameDay(modelData, card.dash.today)
                                    dotState: card.dash.dotState(habitRow.modelData, modelData)
                                    interactive: isToday && dotState !== "off"
                                    dayLabel: DashboardFormat.longDay(modelData)
                                    onToggled: card.dash.toggleCheckIn(habitRow.modelData.id, modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    CardEmpty {
        anchors.fill: parent
        visible: card.habits.length === 0
        shape: DashboardStyle.shapeHabits
        symbol: "local_fire_department"
        title: Translation.tr("No habits yet")
        body: Translation.tr("A habit repeats on chosen days and can become an event with focus.")
        actionLabel: Translation.tr("New habit")
        onActionTriggered: card.host.openSheet("habit", { mode: "new" })
    }
}

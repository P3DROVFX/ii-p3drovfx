pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * Space › "Plan until the exam": a horizontal stepper of the steps (done,
 * current, future) over a progress track, then the STUDY HOURS, POMODOROS
 * and TASKS tiles.
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    readonly property var dash: card.host.dash
    readonly property var steps: card.dash.spaceSteps(card.space)
    readonly property int doneSteps: card.steps.filter(item => item.state === "done").length
    readonly property var tasks: card.dash.spaceTasks(card.space.id)
    readonly property int doneTasks: card.tasks.filter(task => task.done).length
    readonly property int studyMinutes: card.dash.spaceStudyMinutes(card.space)
    readonly property int pomodoros: {
        void StudyService.revision;
        return StudyService.focusSessionsFor({ type: "space", id: card.space.id }).length;
    }

    shape: DashboardStyle.shapePlan
    icon: "route"
    title: {
        switch (card.space.milestone.kind) {
        case "exam": return Translation.tr("Plan until the exam");
        case "seminar": return Translation.tr("Plan until the seminar");
        case "deadline": return Translation.tr("Plan until the deadline");
        }
        return Translation.tr("Study plan");
    }
    subtitle: card.steps.length > 0 ? DashboardFormat.plural(card.steps.length, "%1 step", "%1 steps") + " · " + Translation.tr("each one is a task and a Calendar event")
        : Translation.tr("Break the work into steps")
    showOpen: false
    headerExtra: [
        DButton {
            visible: card.steps.length > 0
            variant: "dashed"
            symbol: "add"
            label: Translation.tr("New step")
            onClicked: card.host.openSheet("space", { mode: "edit", spaceId: card.space.id, addStep: true })
        }
    ]

    ColumnLayout {
        anchors.fill: parent
        spacing: 14

        // Stepper.
        Item {
            id: stepper
            Layout.fillWidth: true
            visible: card.steps.length > 0
            implicitHeight: stepRow.implicitHeight
            readonly property real slot: card.steps.length > 0 ? stepper.width / card.steps.length : 0

            Rectangle {
                x: stepper.slot / 2
                y: 19
                width: Math.max(0, stepper.width - stepper.slot)
                height: 6
                radius: 3
                color: DashboardStyle.sc

                Rectangle {
                    readonly property int reached: Math.max(0, card.steps.findIndex(item => item.state !== "done"))
                    width: card.steps.length <= 1 ? 0 : parent.width * (card.doneSteps >= card.steps.length ? 1 : reached / (card.steps.length - 1))
                    height: parent.height
                    radius: 3
                    color: DashboardStyle.p
                }
            }

            RowLayout {
                id: stepRow
                width: parent.width
                spacing: 0

                Repeater {
                    model: card.steps

                    ColumnLayout {
                        id: step
                        required property var modelData
                        readonly property string state_: step.modelData.state
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        spacing: 6

                        ShapeIcon {
                            Layout.alignment: Qt.AlignHCenter
                            size: 44
                            shape: step.state_ === "done" ? MaterialShape.Shape.Cookie9Sided : step.state_ === "current" ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Circle
                            color: step.state_ === "done" ? DashboardStyle.p : step.state_ === "current" ? DashboardStyle.pc : DashboardStyle.hst
                            symbol: step.state_ === "done" ? "check" : step.state_ === "current" ? card.space.icon : "radio_button_unchecked"
                            iconSize: step.state_ === "future" ? 20 : 22
                            iconColor: step.state_ === "done" ? DashboardStyle.onp : step.state_ === "current" ? DashboardStyle.onpc : DashboardStyle.sub
                            fill: step.state_ === "future" ? 0 : 1
                        }

                        DText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: step.modelData.step.title
                            size: 14
                            lineHeightPx: 18
                            weight: DashboardStyle.weightTitle
                        }

                        DText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            readonly property bool today: step.modelData.due !== null && DashboardFormat.dayDiff(card.dash.today, step.modelData.due) === 0
                            text: step.modelData.due ? (today ? Translation.tr("Today") : DashboardFormat.dayMonth(step.modelData.due)) : "—"
                            size: 12
                            lineHeightPx: 16
                            weight: DashboardStyle.weightSemi
                            color: today && step.state_ !== "done" ? DashboardStyle.p : DashboardStyle.sub
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: stepper.slot - 8
                            visible: linkText.text.length > 0
                            spacing: 3

                            MaterialSymbol {
                                text: step.modelData.event ? "event" : "task_alt"
                                iconSize: 14
                                color: DashboardStyle.sub
                            }

                            DText {
                                id: linkText
                                Layout.fillWidth: true
                                text: step.modelData.event ? Translation.tr("Event %1").arg(DashboardFormat.time(step.modelData.event.startDate))
                                    : (step.modelData.task?.content ?? "")
                                size: 12
                                color: DashboardStyle.sub
                            }
                        }
                    }
                }
            }
        }

        CardEmpty {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: card.steps.length === 0
            shape: DashboardStyle.shapePlan
            symbol: "route"
            title: Translation.tr("No steps yet")
            body: Translation.tr("Each step becomes a task, with a review in the Calendar if you want.")
            actionLabel: Translation.tr("New step")
            onActionTriggered: card.host.openSheet("space", { mode: "edit", spaceId: card.space.id, addStep: true })
        }

        Item {
            Layout.fillHeight: true
            visible: card.steps.length > 0
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StatTile {
                caption: Translation.tr("Study hours")
                value: card.space.hoursGoal > 0 ? Translation.tr("%1 of %2").arg(DashboardFormat.hours(card.studyMinutes)).arg(DashboardFormat.hours(card.space.hoursGoal * 60))
                    : DashboardFormat.hours(card.studyMinutes)
                progress: card.space.hoursGoal > 0 ? Math.min(1, card.studyMinutes / (card.space.hoursGoal * 60)) : -1
            }

            StatTile {
                caption: Translation.tr("Pomodoros")
                value: DashboardFormat.plural(card.pomodoros, "%1 session", "%1 sessions") + " · " + Translation.tr("Clock")
            }

            StatTile {
                caption: Translation.tr("Tasks")
                value: Translation.tr("%1 of %2 done").arg(card.doneTasks).arg(card.tasks.length)
                progress: card.tasks.length > 0 ? card.doneTasks / card.tasks.length : -1
            }
        }
    }

    component StatTile: Rectangle {
        id: tile
        property string caption: ""
        property string value: ""
        property real progress: -1

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: tileColumn.implicitHeight + 20
        radius: DashboardStyle.radiusInner
        color: DashboardStyle.l2

        ColumnLayout {
            id: tileColumn
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: tile.caption.toUpperCase()
                size: DashboardStyle.captionSize
                weight: DashboardStyle.weightBold
                tracking: 0.2
                color: DashboardStyle.sub
            }

            DText {
                Layout.fillWidth: true
                text: tile.value
                size: 16
                lineHeightPx: 22
                weight: DashboardStyle.weightBold
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 6
                visible: tile.progress >= 0
                implicitHeight: 6
                radius: 3
                color: DashboardStyle.sc

                Rectangle {
                    width: parent.width * Math.max(0, tile.progress)
                    height: parent.height
                    radius: 3
                    color: DashboardStyle.p
                }
            }
        }
    }
}

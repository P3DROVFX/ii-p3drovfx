pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Checkable steps and the focus sessions recorded against their tasks. */
DashboardCard {
    id: card

    required property var space
    required property var host
    readonly property var dash: card.host.dash
    readonly property var steps: card.dash.spaceSteps(card.space)
    readonly property int doneSteps: card.steps.filter(item => item.state === "done").length
    readonly property var tasks: card.dash.spaceTasks(card.space.id)
    readonly property int doneTasks: card.tasks.filter(task => task.done).length
    readonly property int eventMinutes: card.dash.spaceEventMinutes(card.space)
    readonly property var sessions: {
        const ids = new Set(card.tasks.map(task => task.id));
        const uids = card.dash.spaceEventUids(card.space);
        return StudyService.focusSessions.filter(session => {
            if (!session.minutes) return false;
            const link = session.link;
            if (link?.type === "note")
                return SpacesService.noteIds(card.space).has(link.id);
            if (link?.type === "task")
                return ids.has(link.id);
            if (link?.type === "event")
                return !!uids[StudyService.parseEventId(link.id)?.uid];
            return link?.type === "space" && link.id === card.space.id;
        });
    }
    readonly property int pomodoros: card.sessions.length

    shape: DashboardStyle.shapePlan
    icon: "route"
    title: Translation.tr("Plan")
    subtitle: card.steps.length ? Translation.tr("Progress · %1 of %2 steps complete").arg(card.doneSteps).arg(card.steps.length)
        : Translation.tr("Progress · %1 of %2 tasks complete").arg(card.doneTasks).arg(card.tasks.length)
    showOpen: false
    headerExtra: [
        DButton {
            variant: "dashed"
            symbol: "add"
            label: Translation.tr("New step")
            onClicked: card.host.openSheet("task", { mode: "new", spaceId: card.space.id, planStep: true })
        }
    ]

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        HorizontalStrip {
            id: timeline
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: card.steps.length > 0
            rowWidth: Math.max(width, card.steps.length * 178)
            increment: stepper.slot

            Item {
                id: stepper
                width: timeline.rowWidth
                anchors.verticalCenter: parent.verticalCenter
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
                    width: stepper.width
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

                            readonly property var task: step.modelData.task
                            readonly property int minutes: step.task ? card.sessions.filter(s => s.link.type === "task" && s.link.id === step.task.id).reduce((sum,s) => sum + s.minutes, 0) : 0

                            function edit(): void {
                                if (step.task) {
                                    card.host.openSheet("task", { taskId: step.task.id });
                                    return;
                                }
                                const item = step.modelData.step;
                                const id = card.dash.createTask({ content: item.title, due: item.due || null, spaceId: card.space.id });
                                if (id)
                                    StudyService.updateSpace(card.space.id, { steps: card.space.steps.map(s => s.id === item.id ? Object.assign({}, s, { taskId: id }) : s) });
                            }

                            ShapeIcon {
                                id: check
                                Layout.alignment: Qt.AlignHCenter
                                size: 44
                                shape: step.state_ === "done" ? MaterialShape.Shape.Cookie9Sided : step.state_ === "current" ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Circle
                                color: step.state_ === "done" ? DashboardStyle.p : step.state_ === "current" ? DashboardStyle.pc : DashboardStyle.hst
                                symbol: step.state_ === "done" || checkHover.hovered ? "check" : step.state_ === "current" ? card.space.icon : "radio_button_unchecked"
                                iconSize: step.state_ === "future" ? 20 : 22
                                iconColor: step.state_ === "done" ? DashboardStyle.onp : step.state_ === "current" ? DashboardStyle.onpc : DashboardStyle.sub
                                fill: step.state_ === "future" ? 0 : 1
                                Accessible.role: Accessible.CheckBox
                                Accessible.checked: step.state_ === "done"
                                Accessible.name: step.task?.content ?? step.modelData.step.title
                                activeFocusOnTab: true
                                function toggle(): void {
                                    if (step.task)
                                        card.dash.toggleDone(step.task.id);
                                    else
                                        step.edit();
                                }
                                Accessible.onPressAction: check.toggle()
                                Keys.onSpacePressed: check.toggle()
                                HoverHandler { id: checkHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: check.toggle() }
                                StyledToolTip {
                                    extraVisibleCondition: checkHover.hovered
                                    text: !step.task ? Translation.tr("Restore task") : step.task.done ? Translation.tr("Reopen") : Translation.tr("Complete step")
                                }
                            }

                            DText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: step.task?.content || step.modelData.step.title
                                Layout.maximumWidth: stepper.slot - 8
                                Layout.alignment: Qt.AlignHCenter
                                font.underline: editHover.hovered
                                HoverHandler { id: editHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: step.edit() }
                                size: 14
                                lineHeightPx: 18
                                weight: DashboardStyle.weightTitle
                            }

                            DText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                readonly property bool today: step.modelData.due !== null && DashboardFormat.dayDiff(card.dash.today, step.modelData.due) === 0
                                text: step.modelData.due ? (today ? Translation.tr("Today") : DashboardFormat.dayMonth(step.modelData.due)) : Translation.tr("No date")
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: step.edit() }
                                size: 12
                                lineHeightPx: 16
                                weight: DashboardStyle.weightSemi
                                color: today && step.state_ !== "done" ? DashboardStyle.p : DashboardStyle.sub
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: false
                                Layout.maximumWidth: stepper.slot - 8
                                visible: !!step.task
                                HoverHandler { id: focusHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: card.host.openSheet("schedule", { spaceId: card.space.id, taskId: step.task.id, pomodoro: true })
                                }
                                StyledToolTip {
                                    extraVisibleCondition: focusHover.hovered
                                    text: Translation.tr("Schedule Pomodoro")
                                }
                                spacing: 3

                                MaterialSymbol {
                                    text: step.modelData.event ? "event" : "timer"
                                    iconSize: 14
                                    color: DashboardStyle.sub
                                }

                                DText {
                                    Layout.maximumWidth: stepper.slot - 32
                                    text: [step.modelData.event ? DashboardFormat.relativeDayTime(step.modelData.event.startDate, card.dash.now) : Translation.tr("Pomodoro"),
                                        step.minutes ? DashboardFormat.hours(step.minutes) : ""].filter(Boolean).join(" · ")
                                    size: 12
                                    color: DashboardStyle.sub
                                }
                            }
                        }
                    }
                }
            }

        }

        DText {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !card.steps.length
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: Translation.tr("Check off tasks to advance. Add steps to track progress by step instead.")
            color: DashboardStyle.sub
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StatTile {
                caption: Translation.tr("Event hours")
                value: card.space.hoursGoal > 0 ? Translation.tr("%1 of %2").arg(DashboardFormat.hours(card.eventMinutes)).arg(DashboardFormat.hours(card.space.hoursGoal * 60))
                    : DashboardFormat.hours(card.eventMinutes)
                progress: card.space.hoursGoal > 0 ? Math.min(1, card.eventMinutes / (card.space.hoursGoal * 60)) : -1
            }
            StatTile {
                action: true
                caption: Translation.tr("Pomodoros")
                value: DashboardFormat.plural(card.pomodoros, "%1 session", "%1 sessions") + " · " + Translation.tr("Clock")
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: card.host.openSheet("schedule", { spaceId: card.space.id, pomodoro: true }) }
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    size: 32
                    symbol: "add"
                    bg: DashboardStyle.sc
                    tooltip: Translation.tr("Schedule Pomodoro")
                    onClicked: card.host.openSheet("schedule", { spaceId: card.space.id, pomodoro: true })
                }
            }
            StatTile {
                caption: Translation.tr("Tasks")
                value: Translation.tr("%1 of %2 done").arg(card.doneTasks).arg(card.tasks.length)
                progress: card.tasks.length > 0 ? card.doneTasks / card.tasks.length : -1
                TapHandler { onTapped: card.host.openPage("tasks", { view: "list", spaceId: card.space.id }) }
            }
        }
    }

    component StatTile: Rectangle {
        id: tile
        property string caption: ""
        property string value: ""
        property bool action: false
        property real progress: -1

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 72
        radius: DashboardStyle.radiusInner
        color: DashboardStyle.l2

        ColumnLayout {
            id: tileColumn
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: tile.action ? 44 : 16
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

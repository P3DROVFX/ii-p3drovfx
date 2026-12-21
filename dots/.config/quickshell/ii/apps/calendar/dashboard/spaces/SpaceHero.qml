pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Space progress and the shared Todo list. */
ClippingRectangle {
    id: root

    required property var space
    required property var host
    readonly property var dash: root.host.dash
    readonly property var session: SpacesService.session
    readonly property var milestone: root.space.milestone
    readonly property bool hasMilestone: root.milestone.kind !== "none" && root.at !== null
    readonly property var at: root.dash.milestoneDate(root.space)
    readonly property var days: root.dash.spaceDaysLeft(root.space)
    readonly property real progress: root.dash.spaceProgress(root.space)
    radius: DashboardStyle.radiusCard
    color: DashboardStyle.pc
    clip: true

    MaterialShape {
        x: root.width - 200 - 160
        y: -180
        width: 560
        height: 560
        implicitSize: 560
        shape: MaterialShape.Shape.Sunny
        color: DashboardStyle.tint(DashboardStyle.onpc, 9)
        enabled: false
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        spacing: 0

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Pill {
                symbol: "flag"
                label: root.hasMilestone ? Translation.tr("Milestone") : Translation.tr("Space")
            }

            Pill {
                visible: root.at !== null
                symbol: "event"
                label: root.at ? DashboardFormat.capitalize(DashboardFormat.weekdayShort(root.at)) + ", " + DashboardFormat.dayMonth(root.at) + " · " + DashboardFormat.time(root.at) : ""
            }
        }

        RowLayout {
            Layout.topMargin: 20
            spacing: 18

            Item {
                implicitWidth: 112
                implicitHeight: 112

                M3EWavyProgressRing {
                    anchors.fill: parent
                    value: root.progress
                    strokeWidth: 12
                    amplitude: 1.2
                    waves: 12
                    indicatorColor: DashboardStyle.onpc
                    trackColor: DashboardStyle.tint(DashboardStyle.onpc, 20)
                    Accessible.name: Translation.tr("%1% of the plan done").arg(Math.round(root.progress * 100))
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 0

                    DText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Math.round(root.progress * 100) + "%"
                        size: 26
                        lineHeightPx: 28
                        weight: DashboardStyle.weightBold
                        color: DashboardStyle.onpc
                        elide: Text.ElideNone
                    }

                    DText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Progress").toUpperCase()
                        size: 11
                        weight: DashboardStyle.weightBold
                        color: DashboardStyle.onpc
                        opacity: 0.8
                        elide: Text.ElideNone
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                DText {
                    visible: root.days !== null && root.days > 0
                    text: Translation.tr("Time left until the milestone")
                    size: 14
                    weight: DashboardStyle.weightMedium
                    color: DashboardStyle.onpc
                    opacity: 0.8
                }

                DText {
                    Layout.fillWidth: true
                    text: root.days === null ? Translation.tr("No date") : root.days === 0 ? Translation.tr("Today") : root.days < 0 ? Translation.tr("Past due") : DashboardFormat.daysText(root.days)
                    size: DashboardStyle.heroCountdownSize
                    lineHeightPx: DashboardStyle.heroCountdownLine
                    weight: DashboardStyle.weightTitle
                    tracking: -0.3
                    color: DashboardStyle.onpc
                }

                DText {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    visible: text.length > 0
                    text: [root.milestone.location, root.hasMilestone && root.milestone.eventKey ? Translation.tr("%1 of %2").arg(DashboardFormat.hours(root.milestone.durationMin)).arg(DashboardFormat.milestoneKind(root.milestone.kind).toLowerCase()) : ""].filter(part => part).join(" · ")
                    size: 13
                    color: DashboardStyle.onpc
                    opacity: 0.8
                }
            }
        }

        DText {
            Layout.fillWidth: true
            Layout.topMargin: 14
            text: root.hasMilestone ? root.space.name + " · " + DashboardFormat.milestoneKind(root.milestone.kind).toLowerCase() : Translation.tr("Space")
            size: 14
            weight: DashboardStyle.weightMedium
            color: DashboardStyle.onpc
            opacity: 0.8
        }

        DText {
            Layout.fillWidth: true
            text: root.milestone.title || root.space.name
            size: DashboardStyle.heroTitleSize
            lineHeightPx: DashboardStyle.heroTitleLine
            weight: DashboardStyle.weightBold
            tracking: -1.2
            color: DashboardStyle.onpc
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 30
            Accessible.role: Accessible.Heading
        }

        DText {
            Layout.fillWidth: true
            Layout.topMargin: 12
            text: Translation.tr("Tasks")
            color: DashboardStyle.onpc
            weight: DashboardStyle.weightBold
        }

        ListView {
            id: taskList
            Layout.topMargin: 6
            Layout.bottomMargin: 12
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: root.dash.spaceTasks(root.space.id)
            delegate: RowLayout {
                id: taskRow
                required property var modelData
                width: taskList.width
                spacing: 4
                IconButton {
                    symbol: taskRow.modelData.done ? "check_circle" : "radio_button_unchecked"
                    tooltip: taskRow.modelData.done ? Translation.tr("Reopen") : Translation.tr("Complete task")
                    fg: DashboardStyle.onpc
                    onClicked: root.dash.toggleDone(taskRow.modelData.id)
                }
                DButton {
                    Layout.fillWidth: true
                    variant: "custom"
                    bg: DashboardStyle.tint(DashboardStyle.onpc, 12)
                    fg: DashboardStyle.onpc
                    label: taskRow.modelData.content
                    clip: true
                    onClicked: root.host.openSheet("task", { taskId: taskRow.modelData.id })
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 10
            spacing: 8

            DButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 180
                leftPad: 10
                rightPad: 10
                constrainLabel: true
                variant: "custom"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
                fg: DashboardStyle.onpc
                label: !root.session ? Translation.tr("Start session")
                    : root.session.spaceId !== root.space.id ? root.session.name
                    : root.session.end ? Translation.tr("Session summary") : Translation.tr("End session")
                symbol: !root.session ? "play_arrow" : root.session.end ? "summarize" : "stop_circle"
                onClicked: {
                    const id = root.session?.spaceId ?? root.space.id;
                    if (id !== root.space.id) root.host.openPage("space", { spaceId: id });
                    root.host.openSheet("session", { spaceId: id });
                }
            }
            DButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 130
                leftPad: 8
                rightPad: 8
                constrainLabel: true
                variant: "custom"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
                fg: DashboardStyle.onpc
                label: Translation.tr("Link item")
                symbol: "add_link"
                onClicked: root.host.openLinkPicker({ source: { type: "space", id: root.space.id }, sourceTitle: root.space.name })
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: "custom"
                bg: DashboardStyle.onpc
                fg: DashboardStyle.pc
                symbol: "add_task"
                iconFill: 1
                fontSize: 16
                label: Translation.tr("New task")
                onClicked: root.host.openSheet("task", { mode: "new", spaceId: root.space.id })
            }

            DButton {
                implicitHeight: 52
                variant: "custom"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
                fg: DashboardStyle.onpc
                symbol: "edit"
                fontSize: 16
                label: Translation.tr("Edit")
                onClicked: root.host.openSheet("space", { mode: "edit", spaceId: root.space.id })
            }
        }
    }
}

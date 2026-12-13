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
 * Space › hero (colPrimaryContainer, 400 wide): milestone pills, plan ring,
 * days left, the milestone title, the CONTENT list of steps and the
 * Schedule review / Edit buttons.
 */
Rectangle {
    id: root

    required property var space
    required property var host
    readonly property var dash: root.host.dash
    readonly property var milestone: root.space.milestone
    readonly property bool hasMilestone: root.milestone.kind !== "none" && root.at !== null
    readonly property var at: root.dash.milestoneDate(root.space)
    readonly property var days: root.dash.spaceDaysLeft(root.space)
    readonly property real progress: root.dash.spaceProgress(root.space)
    readonly property var steps: root.dash.spaceSteps(root.space)
    readonly property var current: root.steps.find(item => item.state === "current") ?? null
    // How much of the list fits; the rest is in the plan card.
    property int maxSteps: 5

    function scheduleReview(): void {
        const item = root.current;
        const title = item ? Translation.tr("Review · %1").arg(item.step.title) : Translation.tr("Review · %1").arg(root.space.name);
        const key = root.dash.scheduleReview(root.space, title, item?.task?.id ?? "", Logic.addDays(root.dash.today, 1), (reply, start) => {
            if (reply?.ok)
                root.host.toast(Translation.tr("Review scheduled · %1").arg(DashboardFormat.capitalize(DashboardFormat.weekdayShort(start)) + " " + DashboardFormat.time(start)), null, "event_available");
            else
                root.host.toast(reply?.error || Translation.tr("Could not create the event"), null, "error");
        });
        if (key && item) {
            const steps = root.space.steps.map(step => step.id === item.step.id ? Object.assign({}, step, { eventKey: key }) : step);
            StudyService.updateSpace(root.space.id, { steps: steps });
        }
    }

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
                label: Translation.tr("Milestone")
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
                        text: Translation.tr("Ready").toUpperCase()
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
                    text: root.days === null ? Translation.tr("No date") : root.days === 0 ? Translation.tr("Today") : root.days < 0 ? Translation.tr("Done") : DashboardFormat.daysText(root.days)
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
                    text: [root.milestone.location, root.hasMilestone ? Translation.tr("%1 of %2").arg(DashboardFormat.hours(root.milestone.durationMin)).arg(DashboardFormat.milestoneKind(root.milestone.kind).toLowerCase()) : ""].filter(part => part).join(" · ")
                    size: 13
                    color: DashboardStyle.onpc
                    opacity: 0.8
                }
            }
        }

        DText {
            Layout.fillWidth: true
            Layout.topMargin: 14
            text: root.hasMilestone ? root.space.name + " · " + DashboardFormat.milestoneKind(root.milestone.kind).toLowerCase() : Translation.tr("Study space")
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
            Layout.topMargin: 14
            Layout.bottomMargin: 8
            visible: root.steps.length > 0
            text: Translation.tr("Content").toUpperCase()
            size: DashboardStyle.captionSize
            weight: DashboardStyle.weightBold
            tracking: 0.2
            color: DashboardStyle.onpc
            opacity: 0.8
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            Repeater {
                model: root.steps.slice(0, root.maxSteps)

                Rectangle {
                    id: stepRow
                    required property var modelData
                    required property int index
                    readonly property int count: Math.min(root.steps.length, root.maxSteps)
                    readonly property real topR: stepRow.index === 0 ? 16 : 4
                    readonly property real bottomR: stepRow.index === stepRow.count - 1 ? 16 : 4
                    Layout.fillWidth: true
                    implicitHeight: 44
                    topLeftRadius: stepRow.topR
                    topRightRadius: stepRow.topR
                    bottomLeftRadius: stepRow.bottomR
                    bottomRightRadius: stepRow.bottomR
                    color: DashboardStyle.tint(DashboardStyle.onpc, stepRow.modelData.state === "current" ? 16 : 10)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        MaterialSymbol {
                            text: stepRow.modelData.state === "done" ? "check_circle" : stepRow.modelData.state === "current" ? "pending" : "radio_button_unchecked"
                            iconSize: 20
                            fill: stepRow.modelData.state === "future" ? 0 : 1
                            color: DashboardStyle.onpc
                        }

                        DText {
                            Layout.fillWidth: true
                            text: stepRow.modelData.step.title
                            size: 15
                            weight: DashboardStyle.weightTitle
                            color: DashboardStyle.onpc
                        }

                        DText {
                            text: {
                                const item = stepRow.modelData;
                                const day = item.due ? DashboardFormat.dayMonth(item.due) : "";
                                if (item.state === "done")
                                    return day ? Translation.tr("Reviewed · %1").arg(day) : Translation.tr("Reviewed");
                                if (item.state === "current") {
                                    const what = item.task?.content ?? "";
                                    const when = item.due ? DashboardFormat.relativeDay(item.due, root.dash.now).toLowerCase() : "";
                                    return [Translation.tr("In progress"), [what, when].filter(part => part).join(" ")].filter(part => part).join(" · ");
                                }
                                if (item.event)
                                    return Translation.tr("Review %1").arg(DashboardFormat.weekdayShort(item.event.startDate) + ", " + DashboardFormat.dayMonth(item.event.startDate));
                                return day;
                            }
                            Layout.maximumWidth: 200
                            size: 12
                            weight: DashboardStyle.weightSemi
                            color: DashboardStyle.onpc
                            opacity: 0.85
                        }
                    }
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
                bg: DashboardStyle.onpc
                fg: DashboardStyle.pc
                symbol: "event_available"
                iconFill: 1
                fontSize: 16
                label: Translation.tr("Schedule review")
                onClicked: root.scheduleReview()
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

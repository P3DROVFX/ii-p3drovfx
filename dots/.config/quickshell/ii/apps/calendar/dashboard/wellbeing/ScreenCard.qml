pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Today's screen time by hour, against the week, with the apps that took it and the limits that apply. */
DashboardCard {
    id: card

    required property var host
    readonly property var screen: WellbeingService.screen
    readonly property bool tracking: card.screen?.enabled === true
    readonly property var hours: card.tracking ? card.screen.hours : []
    readonly property real total: card.hours.reduce((sum, seconds) => sum + seconds, 0)
    readonly property real average: card.tracking ? card.screen.average : 0
    readonly property real delta: Math.round((card.total - card.average) / 60)
    readonly property int currentHour: card.host.dash.now.getHours()

    shape: MaterialShape.Shape.Cookie6Sided
    icon: "monitor"
    title: Translation.tr("Screen time")
    subtitle: !card.tracking ? "" : card.average > 0
        ? Translation.tr("%1 a day in the last week").arg(DashboardFormat.hours(card.average / 60)) : Translation.tr("Today")
    showOpen: card.tracking
    openTooltip: Translation.tr("Open Usage")
    onOpenRequested: WellbeingService.openUsage("")

    headerExtra: [
        DText {
            visible: card.tracking
            text: DashboardFormat.hours(card.total / 60)
            size: 30
            weight: DashboardStyle.weightTitle
            elide: Text.ElideNone
        }
    ]

    ColumnLayout {
        width: parent.width
        visible: card.tracking
        spacing: 12

        Item {
            id: chart
            Layout.fillWidth: true
            implicitHeight: 112
            readonly property real slot: chart.width / 24

            Repeater {
                model: card.hours

                Item {
                    id: hour
                    required property real modelData
                    required property int index
                    x: hour.index * chart.slot
                    width: chart.slot
                    height: chart.height

                    HoverHandler {
                        id: hover
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 0
                        width: Math.min(22, parent.width - 4)
                        height: 90
                        radius: Math.min(width / 2, 8)
                        color: DashboardStyle.l2

                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: hour.modelData > 0 ? Math.max(4, parent.height * Math.min(1, hour.modelData / 3600)) : 0
                            radius: Math.min(parent.radius, height / 2)
                            color: hour.index === card.currentHour ? DashboardStyle.t : DashboardStyle.p
                        }
                    }

                    DText {
                        visible: hour.index % 6 === 0
                        anchors.bottom: parent.bottom
                        x: (hour.width - Math.min(22, hour.width - 4)) / 2
                        text: DashboardFormat.time(new Date(2000, 0, 1, hour.index))
                        size: DashboardStyle.smallSize
                        color: DashboardStyle.sub
                        elide: Text.ElideNone
                    }

                    StyledToolTip {
                        extraVisibleCondition: hover.hovered && hour.modelData >= 60
                        text: DashboardFormat.time(new Date(2000, 0, 1, hour.index)) + " · " + DashboardFormat.hours(hour.modelData / 60)
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Pill {
                visible: card.average > 0 && Math.abs(card.delta) >= 1
                symbol: card.delta > 0 ? "trending_up" : "trending_down"
                label: (card.delta > 0 ? Translation.tr("%1 above average") : Translation.tr("%1 below average")).arg(DashboardFormat.hours(Math.abs(card.delta)))
                bg: DashboardStyle.sc
                fg: DashboardStyle.onsc
            }

            Repeater {
                model: card.tracking ? card.screen.apps : []

                Rectangle {
                    id: app
                    required property var modelData
                    implicitWidth: appRow.implicitWidth + 22
                    implicitHeight: DashboardStyle.pillHeight
                    radius: height / 2
                    color: DashboardStyle.l2

                    Row {
                        id: appRow
                        anchors.centerIn: parent
                        spacing: 7

                        IconImage {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: app.modelData.icon.length > 0
                            implicitSize: 18
                            source: app.modelData.icon.length > 0 ? Quickshell.iconPath(app.modelData.icon, true) : ""
                        }

                        DText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: app.modelData.name + " · " + DashboardFormat.hours(app.modelData.seconds / 60)
                            size: DashboardStyle.metaSize
                            weight: DashboardStyle.weightSemi
                            width: Math.min(implicitWidth, 220)
                        }
                    }
                }
            }
        }

        Repeater {
            model: card.tracking ? card.screen.limits : []

            RowLayout {
                id: limit
                required property var modelData
                readonly property bool spent: limit.modelData.used >= limit.modelData.budget
                Layout.fillWidth: true
                spacing: 12

                DText {
                    Layout.preferredWidth: 130
                    text: limit.modelData.name
                    size: 14
                    weight: DashboardStyle.weightSemi
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 10
                    radius: 5
                    color: DashboardStyle.l2

                    Rectangle {
                        width: parent.width * Math.min(1, limit.modelData.used / Math.max(1, limit.modelData.budget))
                        height: parent.height
                        radius: 5
                        color: limit.spent || limit.modelData.state === "warn" ? DashboardStyle.er : DashboardStyle.p
                    }
                }

                DText {
                    text: DashboardFormat.hours(limit.modelData.used / 60) + " / " + DashboardFormat.hours(limit.modelData.budget / 60)
                    size: DashboardStyle.metaSize
                    color: DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }
        }
    }

    CardEmpty {
        width: parent.width
        visible: !card.tracking
        shape: MaterialShape.Shape.Cookie6Sided
        symbol: "monitor"
        title: Translation.tr("App usage is not tracked")
        body: Translation.tr("Turn on App usage in the shell's Settings to see your screen time here.")
    }
}

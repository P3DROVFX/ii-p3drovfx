pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * A space on the overview: the featured one on primary container with its
 * shape, the others on l2 with a circle. Countdown to the milestone, study
 * plan progress and counters.
 */
RippleButton {
    id: tile

    required property var space
    required property var dash
    property bool featured: false

    readonly property color fg: tile.featured ? DashboardStyle.onpc : DashboardStyle.tx
    readonly property var milestoneAt: tile.dash.milestoneDate(tile.space)
    readonly property var days: tile.dash.spaceDaysLeft(tile.space)
    readonly property real progress: tile.dash.spaceProgress(tile.space)
    readonly property var counts: tile.dash.spaceCounts(tile.space)

    signal openRequested(string spaceId)

    buttonRadius: DashboardStyle.radiusInner
    colBackground: tile.featured ? DashboardStyle.pc : DashboardStyle.l2
    colBackgroundHover: tile.featured ? DashboardStyle.pcHover : Qt.tint(DashboardStyle.l2, DashboardStyle.tint(DashboardStyle.tx, 5))
    colRipple: DashboardStyle.tint(tile.fg, 14)
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: tile.space.name + (tile.days !== null ? ", " + (tile.days === 0 ? Translation.tr("Today") : DashboardFormat.daysText(tile.days)) : "")
    onClicked: tile.openRequested(tile.space.id)

    contentItem: ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ShapeIcon {
                size: 40
                shape: tile.featured ? DashboardStyle.shapeByName(tile.space.shape, MaterialShape.Shape.Sunny) : MaterialShape.Shape.Circle
                color: tile.featured ? DashboardStyle.onpc : DashboardStyle.sc
                symbol: tile.space.icon || "auto_stories"
                iconSize: 20
                iconColor: tile.featured ? DashboardStyle.pc : DashboardStyle.onsc
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                DText {
                    Layout.fillWidth: true
                    text: tile.space.name
                    size: 16
                    lineHeightPx: 20
                    weight: DashboardStyle.weightTitle
                    color: tile.fg
                }

                DText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: tile.milestoneAt ? [tile.space.milestone?.title || DashboardFormat.milestoneKind(tile.space.milestone?.kind),
                        DashboardFormat.weekdayShort(tile.milestoneAt) + ", " + DashboardFormat.dayMonth(tile.milestoneAt)].filter(part => part).join(" · ") : ""
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightMedium
                    color: tile.fg
                    opacity: 0.8
                }
            }
        }

        CountdownBadge {
            Layout.topMargin: 4
            days: tile.days
            color: tile.fg
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 8
                radius: 4
                color: tile.featured ? DashboardStyle.tint(DashboardStyle.onpc, 22) : DashboardStyle.sc

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, tile.progress))
                    height: parent.height
                    radius: 4
                    color: tile.featured ? DashboardStyle.onpc : DashboardStyle.p
                }
            }

            DText {
                Layout.fillWidth: true
                text: Translation.tr("%1% of the study plan").arg(Math.round(tile.progress * 100))
                size: DashboardStyle.smallSize
                weight: DashboardStyle.weightBold
                color: tile.fg
            }
        }

        Item {
            Layout.fillHeight: true
        }

        Row {
            Layout.fillWidth: true
            spacing: 10
            opacity: 0.85
            clip: true

            Repeater {
                model: [
                    { icon: "event", value: tile.counts.events },
                    { icon: "task_alt", value: tile.counts.tasks },
                    { icon: "description", value: tile.counts.notes },
                    { icon: tile.counts.files > 0 || tile.counts.emails === 0 ? "folder" : "mail", value: tile.counts.files > 0 || tile.counts.emails === 0 ? tile.counts.files : tile.counts.emails }
                ]

                MetaItem {
                    required property var modelData
                    symbol: modelData.icon
                    text: String(modelData.value)
                    weight: DashboardStyle.weightSemi
                    color: tile.fg
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Minutes at the screen since the last pause, as five cells that fill up to the break interval. */
DashboardCard {
    id: card

    required property var host
    readonly property int minutes: WellbeingService.pause?.minutes ?? 0
    readonly property int interval: WellbeingService.pause?.interval ?? 50
    readonly property bool due: card.minutes >= card.interval

    shape: MaterialShape.Shape.Puffy
    icon: "self_improvement"
    title: Translation.tr("Take a break")
    subtitle: card.due ? Translation.tr("%1 min at the screen · time to pause").arg(card.minutes)
        : Translation.tr("%1 min at the screen").arg(card.minutes)
    showOpen: false

    headerExtra: [
        DButton {
            variant: card.due ? "filled" : "tonal"
            symbol: "check"
            label: Translation.tr("I took a break")
            onClicked: WellbeingService.takeBreak()
        }
    ]

    Row {
        id: cells
        width: parent.width
        height: 36
        spacing: 6

        Repeater {
            model: 5

            Rectangle {
                id: cell
                required property int index
                width: (cells.width - 24) / 5
                height: 36
                radius: card.due ? DashboardStyle.radiusGroupInner : 18
                color: DashboardStyle.l2
                clip: true

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, card.minutes / card.interval * 5 - cell.index))
                    height: parent.height
                    radius: parent.radius
                    color: card.due ? DashboardStyle.er : DashboardStyle.p
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Glasses of water today; the same count the desktop and dock widgets keep. */
DashboardCard {
    id: card

    required property var host
    readonly property int glasses: WellbeingService.water?.glasses ?? 0
    readonly property int goal: WellbeingService.water?.goal ?? 8

    shape: MaterialShape.Shape.Cookie7Sided
    icon: "water_drop"
    title: Translation.tr("Water")
    subtitle: card.glasses >= card.goal ? Translation.tr("%1 glasses · goal reached").arg(card.glasses)
        : Translation.tr("%1 of %2 glasses").arg(card.glasses).arg(card.goal)
    showOpen: false

    headerExtra: [
        IconButton {
            symbol: "remove"
            bg: DashboardStyle.l2
            enabled: card.glasses > 0
            tooltip: Translation.tr("Take one back")
            onClicked: WellbeingService.drink(-1)
        },
        IconButton {
            symbol: "add"
            bg: DashboardStyle.p
            fg: DashboardStyle.onp
            tooltip: Translation.tr("Add a glass")
            onClicked: WellbeingService.drink(1)
        }
    ]

    Row {
        id: row
        width: parent.width
        height: 36
        spacing: 6

        Repeater {
            model: Math.min(16, Math.max(1, card.goal))

            Rectangle {
                required property int index
                width: (row.width - row.spacing * (Math.min(16, Math.max(1, card.goal)) - 1)) / Math.min(16, Math.max(1, card.goal))
                height: 36
                radius: Math.min(width / 2, 10)
                color: index < card.glasses ? DashboardStyle.p : DashboardStyle.l2
            }
        }
    }
}

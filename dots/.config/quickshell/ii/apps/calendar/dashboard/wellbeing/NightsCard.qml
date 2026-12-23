pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links

/** The last two weeks around the bedtime line: up is early, down is late. */
DashboardCard {
    id: card

    required property var host
    readonly property var nights: WellbeingService.nights
    readonly property var known: card.nights.filter(night => night.applies && night.lastActive > 0)
    readonly property int onTime: card.known.filter(night => night.onTime).length
    // Minutes at the end of either side; a very late night stops there.
    readonly property real span: Math.max(30, ...card.known.map(night => Math.min(180, Math.abs(night.lateMinutes))))

    shape: MaterialShape.Shape.Cookie12Sided
    icon: "nights_stay"
    title: Translation.tr("Last nights")
    subtitle: card.known.length > 0 ? Translation.tr("%1 of %2 on time").arg(card.onTime).arg(card.known.length) : Translation.tr("No nights yet")
    openTooltip: Translation.tr("Open Bedtime in Clock")
    onOpenRequested: LinkOpener.ipc("clock", "openTab", ["bedtime"])

    Item {
        id: chart
        width: parent.width
        height: Math.max(150, parent.height)
        readonly property real slot: chart.width / Math.max(1, card.nights.length)
        readonly property real plot: chart.height - 22
        readonly property real zero: chart.plot / 2

        Rectangle {
            y: chart.zero - 1
            width: parent.width
            height: 2
            radius: 1
            color: DashboardStyle.ol
        }

        Repeater {
            model: card.nights

            Item {
                id: night
                required property var modelData
                required property int index
                readonly property bool shown: night.modelData.applies && night.modelData.lastActive > 0
                readonly property real reach: Math.min(1, Math.abs(night.modelData.lateMinutes) / card.span) * (chart.zero - 4)
                readonly property var date: BedtimeService.parseKey(night.modelData.night)
                x: night.index * chart.slot
                width: chart.slot
                height: chart.height

                HoverHandler {
                    id: hover
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: night.shown ? Math.min(20, parent.width * 0.6) : 6
                    height: night.shown ? Math.max(8, night.reach) : 6
                    y: !night.shown ? chart.zero - 3 : night.modelData.lateMinutes > 0 ? chart.zero : chart.zero - height
                    radius: Math.min(width, height) / 2
                    opacity: night.modelData.estimated ? 0.5 : 1
                    color: !night.shown ? DashboardStyle.ol : night.modelData.onTime ? DashboardStyle.p : DashboardStyle.er
                }

                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    text: DashboardFormat.weekdayNarrow(night.date)
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightSemi
                    color: DashboardStyle.sub
                    elide: Text.ElideNone
                }

                StyledToolTip {
                    extraVisibleCondition: hover.hovered && night.shown
                    text: DashboardFormat.shortDay(night.date) + " · " + DashboardFormat.time(new Date(night.modelData.lastActive))
                        + (night.modelData.estimated ? " · " + Translation.tr("estimated") : "")
                }
            }
        }
    }
}

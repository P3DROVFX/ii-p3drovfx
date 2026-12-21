pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.spaces

/** Spaces side by side, nearest milestone first; scrolls past three. */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    readonly property var spaces: card.dash.spacesByMilestone

    readonly property string monthText: {
        const now = card.dash.now;
        const count = card.spaces.filter(space => {
            const at = card.dash.milestoneDate(space);
            return at && at >= card.dash.today && at.getMonth() === now.getMonth() && at.getFullYear() === now.getFullYear();
        }).length;
        return count ? DashboardFormat.plural(count, "%1 milestone this month", "%1 milestones this month") : "";
    }

    shape: DashboardStyle.shapeSpaces
    icon: "auto_stories"
    title: Translation.tr("Spaces")
    subtitle: card.spaces.length === 0 ? Translation.tr("No spaces")
        : [DashboardFormat.plural(card.spaces.length, "%1 space", "%1 spaces"), card.monthText].filter(part => part).join(" · ")
    openTooltip: Translation.tr("Open spaces")
    showOpen: card.spaces.length > 0
    onOpenRequested: card.host.openPage("space", { spaceId: card.spaces[0]?.id ?? "" })

    headerExtra: [
        DButton {
            visible: card.spaces.length > 0 && card.width > 560
            variant: "dashed"
            symbol: "add"
            label: Translation.tr("New space")
            onClicked: card.host.openSheet("space", { mode: "new" })
        }
    ]

    Flickable {
        id: strip
        anchors.fill: parent
        visible: card.spaces.length > 0
        contentWidth: tiles.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        readonly property real tileWidth: (strip.width - 20) / 3

        Row {
            id: tiles
            height: strip.height
            spacing: 10

            Repeater {
                model: card.spaces

                SpaceTile {
                    required property var modelData
                    required property int index
                    width: card.spaces.length < 3 ? (strip.width - 10 * (card.spaces.length - 1)) / card.spaces.length : strip.tileWidth
                    height: tiles.height
                    space: modelData
                    dash: card.dash
                    featured: index === 0
                    onOpenRequested: id => card.host.openPage("space", { spaceId: id })
                }
            }
        }
    }

    CardEmpty {
        anchors.fill: parent
        visible: card.spaces.length === 0
        shape: DashboardStyle.shapeSpaces
        symbol: "auto_stories"
        title: Translation.tr("Create a space for work or personal projects")
        body: Translation.tr("A space gathers the events, tasks, notes, files and emails of a project, with a countdown to its next milestone.")
        actionLabel: Translation.tr("New space")
        onActionTriggered: card.host.openSheet("space", { mode: "new" })
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.spaces

/** Study spaces side by side, nearest milestone first; scrolls past three. */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    readonly property var spaces: card.dash.spacesByMilestone

    // "2 exams and 1 delivery this month"
    readonly property string monthText: {
        const now = card.dash.now;
        let exams = 0;
        let deliveries = 0;
        for (const space of card.spaces) {
            const at = card.dash.milestoneDate(space);
            if (!at || at.getMonth() !== now.getMonth() || at.getFullYear() !== now.getFullYear() || at < card.dash.today)
                continue;
            if (space.milestone?.kind === "exam")
                exams++;
            else if (space.milestone?.kind === "deadline")
                deliveries++;
        }
        if (exams > 0 && deliveries > 0)
            return Translation.tr("%1 and %2 this month").arg(DashboardFormat.plural(exams, "%1 exam", "%1 exams")).arg(DashboardFormat.plural(deliveries, "%1 delivery", "%1 deliveries"));
        if (exams > 0)
            return Translation.tr("%1 this month").arg(DashboardFormat.plural(exams, "%1 exam", "%1 exams"));
        if (deliveries > 0)
            return Translation.tr("%1 this month").arg(DashboardFormat.plural(deliveries, "%1 delivery", "%1 deliveries"));
        return "";
    }

    shape: DashboardStyle.shapeSpaces
    icon: "auto_stories"
    title: Translation.tr("Study spaces")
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
        title: Translation.tr("Create a space for each subject or project")
        body: Translation.tr("A space gathers the events, tasks, notes, files and emails of one subject, with a countdown to its next milestone.")
        actionLabel: Translation.tr("New space")
        onActionTriggered: card.host.openSheet("space", { mode: "new" })
    }
}

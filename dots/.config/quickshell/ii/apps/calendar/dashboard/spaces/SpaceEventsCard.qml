pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../DashboardLogic.js" as Logic

/** Space › upcoming events: date block, "Title · HH:MM", what hangs on it. */
DashboardCard {
    id: card

    required property var space
    required property var host
    property int limit: 4
    readonly property var dash: card.host.dash
    readonly property var events: card.dash.spaceUpcoming(card.space)
    readonly property int thisWeek: {
        const end = Logic.addDays(Logic.weekStart(card.dash.today, card.dash.firstDay), 7);
        return card.events.filter(event => event.startDate < end).length;
    }

    // What the row says under the title, and its trailing icon.
    function info(event): var {
        const key = StudyService.eventIdOf(event);
        const step = card.space.steps.find(item => StudyService.parseEventId(String(item.eventKey ?? ""))?.uid === event.uid);
        const minutes = Math.round((event.endDate - event.startDate) / 60000);
        const place = String(event.location ?? "");
        if (card.dash.eventHasFocus(event))
            return { text: [place, Translation.tr("automatic focus")].filter(part => part).join(" · "), icon: "timer" };
        if (step)
            return { text: Translation.tr("Plan step · %1").arg(DashboardFormat.hours(minutes)), icon: "route" };
        const note = StudyService.linksOfType({ type: "event", id: key }, "note")[0];
        if (note)
            return { text: Translation.tr("Note “%1” linked").arg(LinkResolver.resolve(note).title), icon: "description" };
        const alarms = event.alarms ?? [];
        if (alarms.length > 0)
            return { text: [place, Translation.tr("Reminder set")].filter(part => part).join(" · "), icon: "notifications" };
        if (StudyService.parseEventId(String(card.space.milestone.eventKey ?? ""))?.uid === event.uid)
            return { text: [place, DashboardFormat.milestoneKind(card.space.milestone.kind)].filter(part => part).join(" · "), icon: "flag" };
        return { text: place || DashboardFormat.hours(minutes), icon: "" };
    }

    shape: DashboardStyle.shapeEvents
    icon: "event"
    title: Translation.tr("Upcoming events")
    subtitle: card.events.length === 0 ? Translation.tr("Nothing in the next two weeks") : DashboardFormat.plural(card.thisWeek, "%1 this week", "%1 this week")
    openTooltip: Translation.tr("See in Calendar")
    onOpenRequested: card.host.calendarRequested("openDate", { date: card.events[0]?.startDate ?? card.dash.now })

    ColumnLayout {
        width: parent.width
        spacing: 4

        Repeater {
            model: card.events.slice(0, card.limit)

            SpaceListRow {
                id: eventRow
                required property var modelData
                required property int index
                readonly property var meta: card.info(modelData)
                position: eventRow.index
                count: Math.min(card.events.length, card.limit)
                date: modelData.startDate
                highlight: eventRow.index === 0
                title: card.dash.eventTitle(modelData) + " · " + DashboardFormat.time(modelData.startDate)
                subtitle: eventRow.meta.text
                trailing: eventRow.meta.icon
                onClicked: card.host.calendarRequested("openEvent", { event: modelData })
            }
        }

        CardEmpty {
            Layout.fillWidth: true
            visible: card.events.length === 0
            shape: DashboardStyle.shapeEvents
            symbol: "event"
            title: Translation.tr("No events")
            body: Translation.tr("Link events to this space, or schedule a review.")
            actionLabel: Translation.tr("Link event")
            actionSymbol: "add_link"
            onActionTriggered: card.host.openLinkPicker({ source: { type: "space", id: card.space.id }, sourceTitle: card.space.name, typeFilter: "event" })
        }
    }
}

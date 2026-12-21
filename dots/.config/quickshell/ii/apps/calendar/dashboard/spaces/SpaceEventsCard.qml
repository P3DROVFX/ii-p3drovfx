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
            return { text: [place, Translation.tr("Pomodoro · %1").arg(DashboardFormat.hours(minutes))].filter(part => part).join(" · "), icon: "timer" };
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
    subtitle: card.events.length === 0 ? Translation.tr("No upcoming events") : DashboardFormat.plural(card.thisWeek, "%1 this week", "%1 this week")
    openTooltip: Translation.tr("See in Calendar")
    onOpenRequested: card.host.calendarRequested("openDate", { date: card.events[0]?.startDate ?? card.dash.now })

    ColumnLayout {
        anchors.fill: parent
        spacing: 6
        StyledFlickable {
            id: eventsView
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: rows.implicitHeight
            clip: true
            ColumnLayout {
                id: rows
                width: eventsView.width
                spacing: 4

                Repeater {
                    model: card.events

                    SpaceListRow {
                        id: eventRow
                        required property var modelData
                        required property int index
                        readonly property var meta: card.info(modelData)
                        position: eventRow.index
                        count: card.events.length
                        date: modelData.startDate
                        highlight: eventRow.index === 0
                        title: card.dash.eventTitle(modelData) + " · " + (modelData.allDay ? Translation.tr("All day") : DashboardFormat.time(modelData.startDate))
                        readonly property var modeIds: SpacesService.eventModes(modelData.uid)
                        subtitle: [eventRow.meta.text, SpacesService.modes.filter(m => eventRow.modeIds.includes(m.id)).map(m => m.name).join(", ")].filter(Boolean).join(" · ")
                        trailing: eventRow.meta.icon
                        onClicked: {
                            const focus = card.dash.eventRefs(modelData).find(ref => ref.type === "focus" && /^(space|task):/.test(ref.id));
                            if (focus && !modelData.readOnly && !modelData.recurrenceId && !modelData.recurring && !modelData.rrule)
                                card.host.openSheet("schedule", { existing: modelData, spaceId: card.space.id,
                                    taskId: focus.id.startsWith("task:") ? focus.id.slice(5) : "" });
                            else
                                card.host.calendarRequested("openEvent", { event: modelData });
                        }
                    }
                }

                CardEmpty {
                    Layout.fillWidth: true
                    visible: card.events.length === 0
                    shape: DashboardStyle.shapeEvents
                    symbol: "event"
                    title: Translation.tr("No events")
                    body: Translation.tr("Create an event or link one from Calendar.")
                    actionLabel: Translation.tr("Link event")
                    actionSymbol: "add_link"
                    onActionTriggered: card.host.openLinkPicker({ source: { type: "space", id: card.space.id }, sourceTitle: card.space.name, typeFilter: "event" })
                }
            }
        }
        DButton {
            Layout.fillWidth: true
            label: Translation.tr("Create event")
            symbol: "add"
            onClicked: card.host.openSheet("schedule", { spaceId: card.space.id })
        }
    }
}

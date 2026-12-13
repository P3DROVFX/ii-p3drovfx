pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links

/**
 * Space › Notes: the notes linked to the space (or to its events and tasks,
 * or in a notebook named like it), each with the event it cites, and
 * "Note for the next event".
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    property int limit: 2
    readonly property var dash: card.host.dash
    readonly property var data: card.dash.spaceNotes(card.space)
    readonly property var notes: card.data.notes
    readonly property int citing: Object.keys(card.data.cites).length
    readonly property var nextEvent: card.dash.spaceUpcoming(card.space)[0] ?? null

    Component.onCompleted: NotesService.activate()

    function createNote(): void {
        const event = card.nextEvent;
        const title = event ? card.dash.eventTitle(event) + " — " + DashboardFormat.dayMonth(event.startDate) : card.space.name + " — " + DashboardFormat.dayMonth(card.dash.today);
        const result = NotesService.create(title, "# " + title, { source: "calendar-dashboard", spaceId: card.space.id, eventKey: event ? StudyService.eventIdOf(event) : "" });
        if (!result?.ok || !result.id) {
            card.host.toast(Translation.tr("Notes is not ready yet"), null, "error");
            return;
        }
        const note = { type: "note", id: String(result.id) };
        StudyService.link(note, { type: "space", id: card.space.id });
        if (event)
            StudyService.link(note, { type: "event", id: StudyService.eventIdOf(event) });
        LinkOpener.open(note);
    }

    shape: DashboardStyle.shapeNotes
    icon: "description"
    title: Translation.tr("Notes")
    subtitle: card.notes.length === 0 ? Translation.tr("None yet")
        : DashboardFormat.plural(card.notes.length, "%1 in Notes", "%1 in Notes") + (card.citing > 0 ? " · " + DashboardFormat.plural(card.citing, "%1 cites an event", "%1 cite events") : "")
    showOpen: false
    contentGap: 10

    ColumnLayout {
        width: parent.width
        spacing: 4

        Repeater {
            model: card.notes.slice(0, card.limit)

            RippleButton {
                id: article
                required property var modelData
                required property int index
                readonly property int count: Math.min(card.notes.length, card.limit)
                readonly property real topR: article.index === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
                readonly property real bottomR: article.index === article.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
                readonly property var cite: card.data.cites[article.modelData.id] ?? null
                readonly property var citeInfo: article.cite ? LinkResolver.resolve(article.cite) : null
                Layout.fillWidth: true
                implicitHeight: articleColumn.implicitHeight + 16
                topLeftRadius: article.topR
                topRightRadius: article.topR
                bottomLeftRadius: article.bottomR
                bottomRightRadius: article.bottomR
                colBackground: DashboardStyle.l2
                colBackgroundHover: DashboardStyle.l2Hover
                colRipple: DashboardStyle.l2Active
                Accessible.name: article.modelData.title
                onClicked: LinkOpener.open({ type: "note", id: article.modelData.id })

                contentItem: ColumnLayout {
                    id: articleColumn
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 8
                    anchors.bottomMargin: 8
                    spacing: 4

                    DText {
                        Layout.fillWidth: true
                        text: article.modelData.title || Translation.tr("Untitled note")
                        size: 14
                        lineHeightPx: 19
                        weight: DashboardStyle.weightTitle
                    }

                    DText {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: String(article.modelData.preview ?? "").replace(/\s+/g, " ").trim()
                        size: 13
                        lineHeightPx: 18
                        color: DashboardStyle.sub
                    }

                    Pill {
                        Layout.topMargin: 2
                        visible: article.citeInfo !== null && article.citeInfo.exists !== false
                        symbol: "event"
                        label: article.citeInfo ? article.citeInfo.title + (article.citeInfo.event ? " · " + DashboardFormat.relativeDayTime(article.citeInfo.event.startDate, card.dash.now).toLowerCase() : "") : ""
                        bg: DashboardStyle.sc
                        fg: DashboardStyle.onsc
                        pillHeight: 24
                        iconSize: 14
                        fontSize: 12
                    }
                }
            }
        }

        CardEmpty {
            Layout.fillWidth: true
            visible: card.notes.length === 0
            shape: DashboardStyle.shapeNotes
            symbol: "description"
            title: Translation.tr("No notes")
            body: Translation.tr("Notes linked to this space or its events show here.")
        }

        Item {
            Layout.fillHeight: true
        }

        DButton {
            Layout.fillWidth: true
            implicitHeight: 40
            variant: "dashed"
            dashedColor: DashboardStyle.p
            symbol: "note_add"
            label: card.nextEvent ? Translation.tr("Note for the next event") : Translation.tr("New note")
            onClicked: card.createNote()
        }
    }
}

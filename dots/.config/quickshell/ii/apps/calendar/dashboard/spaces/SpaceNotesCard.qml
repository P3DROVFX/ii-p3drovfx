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
 * or in its chosen notebook), each with the event it cites, and
 * "Note for the next event".
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    readonly property var dash: card.host.dash
    readonly property var data: card.dash.spaceNotes(card.space)
    readonly property var notes: card.data.notes
    readonly property int citing: Object.keys(card.data.cites).length
    readonly property var nextEvent: card.dash.spaceUpcoming(card.space)[0] ?? null

    Component.onCompleted: NotesService.activate()

    function createNote(event): void {
        const title = event ? card.dash.eventTitle(event) + " — " + DashboardFormat.dayMonth(event.startDate) : card.space.name + " — " + DashboardFormat.dayMonth(card.dash.today);
        const id = SpacesService.createNote(card.space, { title });
        if (!id) {
            card.host.toast(Translation.tr("Notes is not ready yet"), null, "error");
            return;
        }
        const note = { type: "note", id };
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

    StyledFlickable {
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: rowsColumn.implicitHeight

        ColumnLayout {
            id: rowsColumn
            width: parent.width
            spacing: 4

            M3EActionSplitButton {
                Layout.fillWidth: true
                label: Translation.tr("New note")
                menuHost: card.host.menu
                menuWidth: 270
                onClicked: card.createNote(null)
                groups: {
                    const actions = [{ icon: "add_link", label: Translation.tr("Link note"),
                        onClick: () => card.host.openLinkPicker({ source: { type: "space", id: card.space.id }, sourceTitle: card.space.name, typeFilter: "note" }) }];
                    if (card.nextEvent)
                        actions.push({ icon: "event", label: Translation.tr("Note for the next event"), onClick: () => card.createNote(card.nextEvent) });
                    return [actions];
                }
            }

            Repeater {
                model: card.notes

                RippleButton {
                    id: article
                    required property var modelData
                    required property int index
                    readonly property int count: card.notes.length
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
                            text: article.modelData.locked ? Translation.tr("Locked") : String(article.modelData.preview ?? "").replace(/\s+/g, " ").trim()
                            size: 13
                            lineHeightPx: 18
                            color: DashboardStyle.sub
                        }

                        DText {
                            Layout.fillWidth: true
                            size: 12
                            color: DashboardStyle.sub
                            readonly property var note: article.modelData
                            text: [note.pinned ? Translation.tr("Pinned") : "", note.favorite ? "★" : "",
                                note.modified ? Qt.formatDateTime(new Date(note.modified), "dd MMM · hh:mm") : "",
                                !note.locked && note.hasInk ? Translation.tr("Drawing") : "",
                                !note.locked && note.hasImages ? Translation.tr("Images") : "",
                                note.locked ? "" : (note.tags ?? []).map(t => "#" + t).join(" ")].filter(Boolean).join(" · ")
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
                Layout.topMargin: 24
                Layout.fillWidth: true
                visible: card.notes.length === 0
                shape: DashboardStyle.shapeNotes
                symbol: "description"
                title: Translation.tr("No notes")
                body: Translation.tr("Notes linked to this space or its events show here.")
            }
        }
    }
}

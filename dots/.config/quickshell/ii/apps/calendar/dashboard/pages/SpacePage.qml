pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.spaces

/**
 * Dashboard › Space: the hero on the left and, on the right, a 3-column grid
 * (Plan spanning two | Events, then Notes | Files | Emails), as Space.dc.html
 * lays it out. With a sheet open or below 1400 px the cards stack in one
 * scrolling column; below 1100 px the hero joins the column.
 */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property var dash: page.host.dash
    readonly property string spaceId: String(page.params.spaceId ?? page.params.id ?? "")
    readonly property var space: StudyService.spaceById(page.spaceId)
    readonly property real layoutWidth: page.host.sheetOpen ? page.host.settledWidth : page.width
    readonly property string mode: page.host.width >= DashboardStyle.wideMin && page.height >= 640 && !page.host.sheetOpen ? "wide"
        : page.layoutWidth >= DashboardStyle.mediumMin - DashboardStyle.pagePadding * 2 ? "medium" : "narrow"

    readonly property string pendingSummary: SpacesService.session?.end && SpacesService.session.spaceId === page.spaceId
        ? SpacesService.session.id : ""
    property string shownSummary: ""
    Timer {
        running: page.visible && !!page.pendingSummary && page.shownSummary !== page.pendingSummary && (!page.host.sheetOpen || page.host.sheetKind === "session")
        interval: 160
        onTriggered: {
            page.shownSummary = page.pendingSummary;
            if (!page.host.sheetOpen) page.host.openSheet("session", { spaceId: page.spaceId });
        }
    }

    readonly property string pageTitle: page.space?.name ?? Translation.tr("Space")
    readonly property string pageSubtitle: {
        const space = page.space;
        if (!space)
            return "";
        const parts = [Translation.tr("Space")];
        const days = page.dash.spaceDaysLeft(space);
        if (space.milestone.kind !== "none" && days !== null && days >= 0)
            parts.push(Translation.tr("%1 in %2").arg(space.milestone.title || DashboardFormat.milestoneKind(space.milestone.kind)).arg(days === 0 ? Translation.tr("today") : DashboardFormat.daysText(days)));
        if ((space.steps ?? []).length > 0)
            parts.push(Translation.tr("%1% of the plan").arg(Math.round(page.dash.spaceProgress(space) * 100)));
        return parts.join(" · ");
    }

    function handleKey(event): bool {
        return false;
    }

    function createDefault(fromButton): bool {
        if (!page.space)
            return false;
        page.host.menu.openAtItem(page.host.topBar.addButton, [[
            { icon: "route", label: Translation.tr("New step"), onClick: () => page.host.openSheet("task", { mode: "new", spaceId: page.spaceId, planStep: true }) },
            { icon: "event", label: Translation.tr("Create event"), onClick: () => page.host.openSheet("schedule", { spaceId: page.spaceId }) },
            { icon: "timer", label: Translation.tr("Schedule Pomodoro"), onClick: () => page.host.openSheet("schedule", { spaceId: page.spaceId, pomodoro: true }) },
            { icon: "add_task", label: Translation.tr("New task in the space"), onClick: () => page.host.openSheet("task", { mode: "new", spaceId: page.spaceId }) },
            { icon: "add_link", label: Translation.tr("Link item"), onClick: () => page.host.openLinkPicker({ source: { type: "space", id: page.spaceId }, sourceTitle: page.space.name }) }
        ]], { align: "right", width: 240 });
        return true;
    }

    CardEmpty {
        anchors.centerIn: parent
        width: Math.min(parent.width, 420)
        visible: page.space === null
        shape: DashboardStyle.shapeSpaces
        symbol: "auto_stories"
        title: Translation.tr("Space not found")
        body: Translation.tr("It may have been archived or deleted.")
        actionLabel: Translation.tr("Back to the dashboard")
        actionSymbol: "arrow_back"
        onActionTriggered: page.host.back()
    }

    Loader {
        anchors.fill: parent
        active: page.space !== null
        sourceComponent: page.mode === "wide" ? wideLayout : stackedLayout
    }

    Component {
        id: wideLayout

        RowLayout {
            spacing: DashboardStyle.gap

            SpaceHero {
                Layout.preferredWidth: DashboardStyle.heroWidth
                Layout.fillHeight: true
                space: page.space
                host: page.host
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 3
                rows: 2
                rowSpacing: DashboardStyle.gap
                columnSpacing: DashboardStyle.gap
                uniformCellWidths: true
                uniformCellHeights: true

                SpacePlan {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    space: page.space
                    host: page.host
                }

                SpaceEventsCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    space: page.space
                    host: page.host
                }

                SpaceNotesCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    space: page.space
                    host: page.host
                }

                SpaceFilesCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    space: page.space
                    host: page.host
                }

                SpaceInboxCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    space: page.space
                    host: page.host
                }
            }
        }
    }

    Component {
        id: stackedLayout

        RowLayout {
            spacing: DashboardStyle.gap

            SpaceHero {
                visible: page.mode === "medium"
                Layout.preferredWidth: DashboardStyle.heroWidth
                Layout.fillHeight: true
                space: page.space
                host: page.host
            }

            StyledFlickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: column.implicitHeight
                clip: true

                ColumnLayout {
                    id: column
                    width: flick.width
                    spacing: DashboardStyle.gap

                    SpaceHero {
                        visible: page.mode === "narrow"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 620
                        space: page.space
                        host: page.host
                    }

                    SpacePlan {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 333
                        space: page.space
                        host: page.host
                    }

                    SpaceEventsCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 340
                        space: page.space
                        host: page.host
                    }

                    SpaceNotesCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 360
                        space: page.space
                        host: page.host
                    }

                    SpaceFilesCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 340
                        space: page.space
                        host: page.host
                    }

                    SpaceInboxCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 360
                        space: page.space
                        host: page.host
                    }
                }
            }
        }
    }
}

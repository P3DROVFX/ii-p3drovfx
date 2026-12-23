pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.wellbeing

/**
 * Life › Wellbeing: tonight's bedtime on the left; screen time, the last
 * nights, breaks and water on the right. The numbers are the shell's
 * (WellbeingService); bedtime edits the same settings as the Clock.
 */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property bool offline: WellbeingService.loaded && !WellbeingService.available
    readonly property var vitals: WellbeingService.vitals
    readonly property bool sideBySide: page.width >= DashboardStyle.mediumMin - DashboardStyle.pagePadding * 2

    readonly property string pageTitle: Translation.tr("Wellbeing")
    // Last night's sleep and today's steps, when the phone or watch sends them.
    readonly property var facts: {
        const out = [];
        if ((page.vitals?.sleepMinutes ?? null) !== null)
            out.push({ icon: "bedtime", text: Translation.tr("slept %1").arg(DashboardFormat.hours(page.vitals.sleepMinutes)) });
        if ((page.vitals?.steps ?? null) !== null)
            out.push({ icon: "directions_walk", text: Translation.tr("%1 steps today").arg(Number(page.vitals.steps).toLocaleString(DashboardFormat.locale, "f", 0)) });
        return out;
    }

    function handleKey(event): bool {
        return false;
    }

    function createDefault(fromButton): bool {
        return false;
    }

    // Watched by the section, so the numbers rest while the calendar is on screen.
    readonly property bool watching: page.host?.active ?? false
    property bool _watched: false
    function _sync(on: bool): void {
        if (page._watched === on)
            return;
        page._watched = on;
        WellbeingService.watch(on);
    }
    onWatchingChanged: page._sync(page.watching)
    Component.onCompleted: page._sync(page.watching)
    Component.onDestruction: page._sync(false)

    RowLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        BedtimeHero {
            visible: page.sideBySide
            Layout.preferredWidth: DashboardStyle.heroWidth
            Layout.fillHeight: true
            host: page.host
            facts: page.facts
        }

        StyledFlickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: Math.max(height, column.implicitHeight)
            clip: true

            ColumnLayout {
                id: column
                width: flick.width
                height: flick.contentHeight
                spacing: DashboardStyle.gap

                BedtimeHero {
                    visible: !page.sideBySide
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(400, implicitHeight)
                    host: page.host
                    facts: page.facts
                }

                ErrorBand {
                    Layout.fillWidth: true
                    visible: page.offline
                    text: Translation.tr("The shell is not answering, so there are no numbers to show.")
                    onRetryRequested: WellbeingService.refresh()
                }

                ScreenCard {
                    Layout.fillWidth: true
                    visible: WellbeingService.available
                    host: page.host
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: WellbeingService.available
                    columns: flick.width >= 760 ? 2 : 1
                    columnSpacing: DashboardStyle.gap
                    rowSpacing: DashboardStyle.gap

                    NightsCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.rowSpan: parent.columns === 2 ? 2 : 1
                        host: page.host
                    }

                    BreakCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        host: page.host
                    }

                    WaterCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        host: page.host
                    }
                }

                Item {
                    Layout.fillHeight: true
                    visible: !WellbeingService.available
                }
            }
        }
    }
}

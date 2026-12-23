pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.dates

/**
 * Life › People & dates: the selected date's countdown on the left; on
 * the right the kinds as chips, the phone's people and every coming date by
 * month, holidays included. Below the medium width the hero scrolls along.
 */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property var dash: page.host.dash
    property string selectedId: String(page.params.dateId ?? "")
    onParamsChanged: if (page.params.dateId) page.selectedId = String(page.params.dateId)
    property string kind: ""

    readonly property var everything: page.dash.dates.concat(page.dash.holidays).sort((a, b) => a.days - b.days)
    readonly property var shown: page.kind ? page.everything.filter(item => item.entry.kind === page.kind) : page.everything
    readonly property var selected: page.everything.find(item => item.entry.id === page.selectedId) ?? page.dash.dates[0] ?? page.dash.holidays[0] ?? null
    // Once dates that are already over: still there to edit or delete.
    readonly property var past: SpecialDates.dates.filter(entry => !page.dash.dates.some(item => item.entry.id === entry.id))
    readonly property var months: {
        const out = [];
        for (const item of page.shown) {
            const key = item.date.getFullYear() * 12 + item.date.getMonth();
            if (out.length === 0 || out[out.length - 1].key !== key)
                out.push({ key: key, label: DashboardFormat.capitalize(DashboardFormat.monthName(item.date))
                    + (item.date.getFullYear() !== page.dash.today.getFullYear() ? " " + item.date.getFullYear() : ""), items: [] });
            out[out.length - 1].items.push(item);
        }
        return out;
    }
    readonly property var chips: {
        const out = [{ id: "", label: Translation.tr("All"), count: page.everything.length }];
        const names = { birthday: Translation.tr("Birthdays"), anniversary: Translation.tr("Anniversaries"),
            celebration: Translation.tr("Celebrations"), countdown: Translation.tr("Countdowns"), holiday: Translation.tr("Holidays") };
        for (const kind in names) {
            const count = page.everything.filter(item => item.entry.kind === kind).length;
            if (count > 0)
                out.push({ id: kind, label: names[kind], icon: page.dash.dateIcon(kind), count: count });
        }
        return out;
    }
    onChipsChanged: if (page.kind && !page.chips.some(chip => chip.id === page.kind)) page.kind = ""

    readonly property real layoutWidth: page.host.sheetOpen ? page.host.settledWidth : page.width
    readonly property bool sideBySide: page.layoutWidth >= DashboardStyle.mediumMin - DashboardStyle.pagePadding * 2

    // Nothing at all to list: the empty card takes the page.
    readonly property bool blank: page.everything.length === 0 && page.past.length === 0 && PhoneContactsService.contacts.length === 0

    readonly property string pageTitle: Translation.tr("People & dates")
    readonly property string pageSubtitle: page.dash.dates.length === 0 ? Translation.tr("No dates yet")
        : Translation.tr("Next: %1 · %2").arg(page.dash.dateLabel(page.dash.dates[0])).arg(page.dash.daysAway(page.dash.dates[0].days))

    function handleKey(event): bool {
        return false;
    }

    function createDefault(fromButton): bool {
        page.host.openSheet("date", { mode: "new", kind: page.kind === "holiday" ? "" : page.kind });
        return true;
    }

    RowLayout {
        anchors.fill: parent
        spacing: DashboardStyle.gap

        DateHero {
            visible: page.sideBySide || page.blank
            Layout.fillWidth: page.blank
            Layout.preferredWidth: DashboardStyle.heroWidth
            Layout.fillHeight: true
            host: page.host
            item: page.selected
        }

        StyledFlickable {
            id: flick
            visible: !page.blank
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: column.implicitHeight
            clip: true

            ColumnLayout {
                id: column
                width: flick.width
                spacing: DashboardStyle.gap

                DateHero {
                    visible: !page.sideBySide
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(420, implicitHeight)
                    host: page.host
                    item: page.selected
                }

                FilterChipRow {
                    Layout.fillWidth: true
                    visible: page.everything.length > 0
                    model: page.chips
                    currentId: page.kind
                    onSelected: id => page.kind = id
                }

                PeopleStrip {
                    Layout.fillWidth: true
                    visible: people.length > 0 && (page.kind === "" || page.kind === "birthday")
                    host: page.host
                    onDateSelected: dateId => page.selectedId = dateId
                }

                Repeater {
                    model: page.months

                    ColumnLayout {
                        id: month
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: DashboardStyle.groupGap

                        SectionCaption {
                            Layout.leftMargin: 8
                            Layout.bottomMargin: 4
                            caption: month.modelData.label
                            count: String(month.modelData.items.length)
                        }

                        Repeater {
                            model: month.modelData.items

                            DateRow {
                                required property var modelData
                                required property int index
                                item: modelData
                                host: page.host
                                position: index
                                count: month.modelData.items.length
                                selected: page.selected?.entry.id === modelData.entry.id
                                onSelectRequested: page.selectedId = modelData.entry.id
                            }
                        }
                    }
                }

                SectionCaption {
                    Layout.leftMargin: 8
                    visible: page.past.length > 0 && page.kind === ""
                    caption: Translation.tr("Already passed")
                    count: String(page.past.length)
                }

                Flow {
                    Layout.fillWidth: true
                    visible: page.past.length > 0 && page.kind === ""
                    spacing: 8

                    Repeater {
                        model: page.past

                        Pill {
                            required property var modelData
                            symbol: page.dash.dateIcon(modelData.kind)
                            label: modelData.title + " · " + modelData.date
                            bg: DashboardStyle.l1
                            fg: DashboardStyle.sub
                            interactive: true
                            onClicked: page.host.openSheet("date", { mode: "edit", dateId: modelData.id })
                        }
                    }
                }
            }
        }
    }
}

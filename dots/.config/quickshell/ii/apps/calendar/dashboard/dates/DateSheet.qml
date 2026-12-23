pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "../../../services/dates/SpecialDatesLogic.js" as DatesLogic

/**
 * New or edit date: its kind, the contact it belongs to, day / month / year
 * (typed, so a birthday decades back takes no paging; the year may stay empty
 * when it repeats), whether it repeats and which days to be reminded on.
 * Opening a birthday that came from the phone saves a copy that replaces it.
 */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "new"
    property string dateId: ""
    property string kind: ""
    property string contactId: ""
    // "yyyy-mm-dd" the new date starts on.
    property string day: ""

    property var existing: null
    readonly property bool creating: !sheet.existing || sheet.existing.fromContact === true
    readonly property bool alwaysYearly: sheet.kind === "birthday" || sheet.kind === "anniversary"
    readonly property bool repeats: sheet.alwaysYearly || sheet.yearly

    property string name: ""
    property string dayText: ""
    property int month: 1
    property string yearText: ""
    property bool yearly: false
    property var remind: [0]
    property string notes: ""
    property bool picking: false
    property string query: ""
    property string error: ""

    readonly property var contact: sheet.contactId ? PhoneContactsService.contactById(sheet.contactId) : null
    readonly property string dateKey: {
        const d = Number(sheet.dayText);
        const year = sheet.yearText.trim();
        if (!/^\d{1,2}$/.test(sheet.dayText.trim()) || (year.length > 0 && !/^\d{4}$/.test(year)))
            return "";
        const key = (year || "-") + "-" + DatesLogic.pad(sheet.month) + "-" + DatesLogic.pad(d);
        return DatesLogic.parse(key) ? key : "";
    }
    readonly property var matches: {
        const fold = text => String(text ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
        const wanted = fold(sheet.query.trim());
        const favorites = PhoneContactsService.favoriteIds;
        return PhoneContactsService.contacts.filter(contact => !contact.nameless && fold(contact.displayName).includes(wanted))
            .sort((a, b) => favorites.includes(String(b.id)) - favorites.includes(String(a.id)) || a.displayName.localeCompare(b.displayName))
            .slice(0, 6);
    }

    Component.onCompleted: {
        sheet.existing = sheet.dateId ? SpecialDates.byId(sheet.dateId) : null;
        const entry = sheet.existing;
        if (entry) {
            sheet.kind = entry.kind;
            sheet.name = entry.title;
            sheet.contactId = entry.contactId;
            sheet.yearly = entry.yearly;
            sheet.remind = entry.remind.slice();
            sheet.notes = entry.notes;
            sheet.setDate(entry.date);
            return;
        }
        if (!sheet.kind)
            sheet.kind = sheet.day ? "celebration" : "birthday";
        sheet.setDate(sheet.day || DatesLogic.key(sheet.host.dash.today));
        // Today is a fine start for the day and month; the year someone was born is not.
        if (sheet.kind === "birthday")
            sheet.yearText = "";
        if (sheet.contactId)
            sheet.linkContact(sheet.contactId);
        Qt.callLater(() => (sheet.contactId ? dayField : nameField).input.forceActiveFocus());
    }

    function handleEscape(): bool {
        if (!sheet.picking)
            return false;
        sheet.picking = false;
        return true;
    }

    function setDate(key: string): void {
        const parts = DatesLogic.parse(key);
        if (!parts)
            return;
        sheet.dayText = String(parts.day);
        sheet.month = parts.month;
        sheet.yearText = parts.year > 0 ? String(parts.year) : "";
    }

    function linkContact(id: string): void {
        const previous = sheet.contact?.displayName ?? "";
        sheet.contactId = id;
        sheet.picking = false;
        sheet.query = "";
        const contact = PhoneContactsService.contactById(id);
        if (!contact)
            return;
        if (!sheet.name.trim() || sheet.name === previous)
            sheet.name = contact.displayName;
        const known = DatesLogic.fromContact(contact);
        if (known && sheet.kind === "birthday")
            sheet.setDate(known.date);
    }

    function setKind(kind: string): void {
        if (sheet.creating && kind !== "birthday" && !sheet.yearText)
            sheet.yearText = String(sheet.host.dash.today.getFullYear());
        else if (sheet.creating && kind === "birthday" && sheet.yearText === String(sheet.host.dash.today.getFullYear()))
            sheet.yearText = "";
        sheet.kind = kind;
    }

    function toggleRemind(days: int): void {
        sheet.remind = sheet.remind.includes(days) ? sheet.remind.filter(item => item !== days) : sheet.remind.concat([days]);
    }

    function save(): void {
        if (!sheet.name.trim()) {
            nameField.input.forceActiveFocus();
            return;
        }
        if (!sheet.dateKey) {
            sheet.error = Translation.tr("That day does not exist");
            return;
        }
        if (!sheet.yearText.trim() && !sheet.repeats) {
            sheet.error = Translation.tr("A date that happens once needs a year");
            return;
        }
        const id = SpecialDates.save({
            id: sheet.creating ? "" : sheet.existing.id,
            kind: sheet.kind, title: sheet.name.trim(), date: sheet.dateKey, yearly: sheet.repeats,
            contactId: sheet.contactId, remind: sheet.remind, notes: sheet.notes.trim()
        });
        if (!id) {
            sheet.error = Translation.tr("Could not save the date");
            return;
        }
        sheet.host.toast(sheet.creating ? Translation.tr("Date added") : Translation.tr("Date saved"), null, SpecialDates.iconFor(sheet.kind));
        sheet.host.closeSheet();
        if (sheet.host.nav.page === "dates")
            sheet.host.nav.replace("dates", { dateId: id });
    }

    function remove(): void {
        const entry = sheet.existing;
        SpecialDates.remove(entry.id);
        sheet.host.closeSheet();
        sheet.host.toast(Translation.tr("Date deleted"), () => SpecialDates.save(entry), "delete");
    }

    shape: DashboardStyle.shapeDate(sheet.kind)
    symbol: SpecialDates.iconFor(sheet.kind)
    title: sheet.existing ? Translation.tr("Edit date") : Translation.tr("New date")
    subtitle: sheet.existing?.fromContact ? Translation.tr("From your phone · saving keeps your own copy")
        : sheet.repeats ? Translation.tr("Comes back every year") : Translation.tr("Happens once")
    onCloseRequested: sheet.host.closeSheet()

    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: DatesLogic.KINDS

            FilterChip {
                required property string modelData
                label: SpecialDates.kindName(modelData)
                symbol: SpecialDates.iconFor(modelData)
                selected: sheet.kind === modelData
                chipHeight: 36
                fontSize: 13
                onClicked: sheet.setKind(modelData)
            }
        }
    }

    SheetTextField {
        id: nameField
        Layout.fillWidth: true
        caption: sheet.kind === "birthday" ? Translation.tr("Whose birthday") : Translation.tr("Name")
        placeholder: sheet.kind === "birthday" ? Translation.tr("Ana, grandpa…")
            : sheet.kind === "anniversary" ? Translation.tr("Our wedding, first day at work…") : Translation.tr("Trip, graduation, concert…")
        text: sheet.name
        onEdited: text => sheet.name = text
        onSubmitted: sheet.save()
    }

    // CONTACT.
    SheetField {
        Layout.fillWidth: true
        visible: !sheet.contact && !sheet.picking && PhoneContactsService.contacts.length > 0
        caption: Translation.tr("Contact")
        value: Translation.tr("Link someone from your phone")
        onClicked: {
            sheet.picking = true;
            searchField.input.forceActiveFocus();
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: sheet.contact !== null && !sheet.picking
        implicitHeight: 60
        radius: DashboardStyle.radiusField
        color: DashboardStyle.sc

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 12

            PersonFace {
                size: 40
                name: String(sheet.contact?.displayName ?? "")
                photo: String(sheet.contact?.avatarPath ?? "")
            }

            DText {
                Layout.fillWidth: true
                text: String(sheet.contact?.displayName ?? "")
                weight: DashboardStyle.weightTitle
                color: DashboardStyle.onsc
            }

            IconButton {
                symbol: "swap_horiz"
                fg: DashboardStyle.onsc
                tooltip: Translation.tr("Choose another contact")
                onClicked: {
                    sheet.picking = true;
                    searchField.input.forceActiveFocus();
                }
            }

            IconButton {
                symbol: "link_off"
                fg: DashboardStyle.onsc
                tooltip: Translation.tr("Unlink contact")
                onClicked: sheet.contactId = ""
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: sheet.picking
        spacing: DashboardStyle.groupGap

        SheetTextField {
            id: searchField
            Layout.fillWidth: true
            caption: Translation.tr("Contact")
            placeholder: Translation.tr("Search your phone's contacts")
            text: sheet.query
            onEdited: text => sheet.query = text
            onSubmitted: if (sheet.matches.length > 0) sheet.linkContact(String(sheet.matches[0].id))
        }

        Repeater {
            model: sheet.picking ? sheet.matches : []

            RippleButton {
                id: match
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 48
                buttonRadius: DashboardStyle.radiusField
                colBackground: DashboardStyle.hst
                colBackgroundHover: DashboardStyle.hstHover
                colRipple: DashboardStyle.hstActive
                Accessible.name: match.modelData.displayName
                onClicked: sheet.linkContact(String(match.modelData.id))

                padding: 0
                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 14
                    spacing: 10

                    PersonFace {
                        size: 32
                        name: match.modelData.displayName
                        photo: match.modelData.avatarPath
                    }

                    DText {
                        Layout.fillWidth: true
                        text: match.modelData.displayName
                        weight: DashboardStyle.weightSemi
                    }
                }
            }
        }

        DText {
            Layout.fillWidth: true
            visible: sheet.matches.length === 0
            text: Translation.tr("No contact with that name")
            size: DashboardStyle.metaSize
            color: DashboardStyle.sub
        }
    }

    // DATE.
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        SheetTextField {
            id: dayField
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            caption: Translation.tr("Day")
            placeholder: "—"
            text: sheet.dayText
            input.inputMethodHints: Qt.ImhDigitsOnly
            onEdited: text => { sheet.dayText = text; sheet.error = ""; }
            onSubmitted: sheet.save()
        }

        SheetField {
            id: monthField
            Layout.fillWidth: true
            Layout.preferredWidth: 4
            caption: Translation.tr("Month")
            value: DashboardFormat.capitalize(DashboardFormat.monthName(new Date(2000, sheet.month - 1, 1)))
            onClicked: sheet.host.menu.openAtItem(monthField, [[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12].map(month => ({
                label: DashboardFormat.capitalize(DashboardFormat.monthName(new Date(2000, month - 1, 1))),
                checked: sheet.month === month, onClick: () => { sheet.month = month; sheet.error = ""; }
            }))], { width: 200 })
        }

        SheetTextField {
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            caption: Translation.tr("Year")
            placeholder: sheet.repeats ? Translation.tr("Optional") : "—"
            text: sheet.yearText
            input.inputMethodHints: Qt.ImhDigitsOnly
            onEdited: text => { sheet.yearText = text; sheet.error = ""; }
            onSubmitted: sheet.save()
        }

        IconButton {
            symbol: "calendar_month"
            bg: DashboardStyle.hst
            tooltip: Translation.tr("Pick on a calendar")
            onClicked: {
                const parts = DatesLogic.parse(sheet.dateKey);
                sheet.host.pickDate(parts ? new Date(parts.year || sheet.host.dash.today.getFullYear(), parts.month - 1, parts.day) : sheet.host.dash.today,
                    Translation.tr("Date"), date => sheet.setDate(DatesLogic.key(date)));
            }
        }
    }

    DText {
        Layout.fillWidth: true
        visible: sheet.error.length > 0
        text: sheet.error
        size: DashboardStyle.metaSize
        color: DashboardStyle.er
        wrapMode: Text.Wrap
    }

    AutomationRow {
        Layout.fillWidth: true
        visible: !sheet.alwaysYearly
        caption: Translation.tr("Every year")
        value: sheet.yearly ? Translation.tr("Comes back on the same day") : Translation.tr("Only this once")
        symbol: "event_repeat"
        active: sheet.yearly
        onSwitched: on => sheet.yearly = on
    }

    // REMINDERS.
    SectionCaption {
        caption: Translation.tr("Remind me")
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [[0, Translation.tr("On the day")], [1, Translation.tr("1 day before")], [3, Translation.tr("3 days before")],
                [7, Translation.tr("1 week before")], [14, Translation.tr("2 weeks before")], [30, Translation.tr("30 days before")]]

            FilterChip {
                required property var modelData
                label: modelData[1]
                symbol: "notifications"
                selected: sheet.remind.includes(modelData[0])
                chipHeight: 36
                fontSize: 13
                onClicked: sheet.toggleRemind(modelData[0])
            }
        }
    }

    SheetTextField {
        Layout.fillWidth: true
        caption: Translation.tr("Notes")
        placeholder: Translation.tr("Gift ideas, address…")
        text: sheet.notes
        onEdited: text => sheet.notes = text
        onSubmitted: sheet.save()
    }

    footer: [
        SheetFooter {
            width: parent.width
            destructive: !sheet.creating
            secondaryText: sheet.creating ? Translation.tr("Cancel") : Translation.tr("Delete")
            secondarySymbol: sheet.creating ? "" : "delete"
            primaryText: sheet.creating ? Translation.tr("Add date") : Translation.tr("Save")
            primarySymbol: sheet.creating ? "add" : "check"
            primaryEnabled: sheet.name.trim().length > 0 && sheet.dateKey.length > 0
            onSecondaryClicked: sheet.creating ? sheet.host.closeSheet() : sheet.remove()
            onPrimaryClicked: sheet.save()
        }
    ]
}

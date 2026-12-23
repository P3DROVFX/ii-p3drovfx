pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "./dates/SpecialDatesLogic.js" as Logic

/**
 * Birthdays, anniversaries, celebrations and countdowns the user keeps, plus
 * the birthdays the phone's contacts bring. One file, special-dates.json, read
 * and written by the shell (widgets, notifications), Settings and the Calendar
 * app; apps/services links here, so there is a single implementation.
 *
 * They live outside config.json on purpose: presets carry the widgets' config,
 * and other people's birthdays must not travel with a preset.
 */
Singleton {
    id: root

    property var dates: []
    property bool ready: false
    property bool _migrated: false
    property bool _saving: false

    readonly property var linkedContacts: {
        const out = {};
        for (const entry of root.dates) {
            if (entry.kind === "birthday" && entry.contactId)
                out[entry.contactId] = true;
        }
        return out;
    }
    // Birthdays from the phone; one set here for the same contact replaces it.
    // A function, so that the contacts service only starts with the first view
    // that wants them and not with the shell.
    function contactBirthdays(): var {
        const out = [];
        for (const contact of (PhoneContactsService.contacts ?? [])) {
            const entry = root.linkedContacts[String(contact?.id ?? "")] ? null : Logic.fromContact(contact);
            if (entry)
                out.push(entry);
        }
        return out;
    }

    function entries(withContacts: bool): var {
        return withContacts ? root.dates.concat(root.contactBirthdays()) : root.dates;
    }

    function upcoming(today) {
        return Logic.upcoming(root.entries(true), today ?? new Date());
    }

    function byId(id: string): var {
        return root.entries(true).find(entry => entry.id === id) ?? null;
    }

    function contactOf(entry): var {
        return entry?.contactId ? PhoneContactsService.contactById(entry.contactId) : null;
    }

    function iconFor(kind: string): string {
        return ({ birthday: "cake", anniversary: "favorite", celebration: "celebration" })[kind] ?? "hourglass_top";
    }

    function kindName(kind: string): string {
        switch (kind) {
        case "birthday":
            return Translation.tr("Birthday");
        case "anniversary":
            return Translation.tr("Anniversary");
        case "celebration":
            return Translation.tr("Celebration");
        default:
            return Translation.tr("Countdown");
        }
    }

    // "Ana turns 30", "Ana's birthday", "Wedding · 5 years", "Trip".
    function label(entry, years: int): string {
        if (entry.kind === "birthday")
            return years > 0 ? Translation.tr("%1 turns %2").arg(entry.title).arg(years) : Translation.tr("%1's birthday").arg(entry.title);
        if (years > 0)
            return entry.title + " · " + (years === 1 ? Translation.tr("%1 year") : Translation.tr("%1 years")).arg(years);
        return entry.title;
    }

    // Read-only, all-day calendar entries for `date`. `birthdayEvent` is what
    // every calendar view already reads as "not a khal event".
    function eventsOn(date, withContacts: bool): var {
        return root.entries(withContacts).filter(entry => Logic.occursOn(entry, date)).map(entry => {
            const years = Logic.years(entry, date);
            return {
                id: "date:" + entry.id + ":" + date.getFullYear(),
                birthdayEvent: true,
                readOnly: true,
                allDay: true,
                startDate: Logic.startOfDay(date),
                endDate: Logic.addDays(date, 1),
                content: root.label(entry, years),
                description: entry.fromContact ? Translation.tr("Birthday from contacts") : entry.notes,
                kind: entry.kind,
                icon: root.iconFor(entry.kind),
                dateId: entry.id,
                fromContact: entry.fromContact === true,
                contactId: entry.contactId,
                contactName: entry.contactId ? (root.contactOf(entry)?.displayName ?? entry.title) : "",
                age: entry.kind === "birthday" ? years : -1,
                years: years
            };
        });
    }

    function remindersOn(date, withContacts: bool): var {
        return Logic.remindersOn(root.entries(withContacts), date);
    }

    // ── Changes ─────────────────────────────────────────────────────────
    function _write(list, migrated): bool {
        if (!root.ready)
            return false;
        root.dates = Logic.normalizeAll(list);
        root._migrated = root._migrated || migrated === true;
        root._saving = true;
        datesFile.setText(JSON.stringify({ version: 1, migrated: root._migrated, dates: root.dates }, null, 2));
        return true;
    }

    // Create (no id) or replace an entry. Returns its id, "" when it is not valid.
    function save(entry): string {
        const id = String(entry?.id || "") || "d" + Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36);
        const clean = Logic.normalize(Object.assign({}, entry, { id: id }));
        if (!clean)
            return "";
        const list = root.dates.slice();
        const index = list.findIndex(item => item.id === id);
        if (index >= 0)
            list[index] = clean;
        else
            list.push(clean);
        return root._write(list) ? id : "";
    }

    function remove(id: string): void {
        root._write(root.dates.filter(entry => entry.id !== id));
    }

    // ── File ────────────────────────────────────────────────────────────
    function _load(text: string): void {
        let parsed = {};
        if (text.trim().length > 0) {
            try {
                parsed = JSON.parse(text);
            } catch (e) {
                console.warn("[SpecialDates] unreadable file, keeping what is loaded:", e);
                return;
            }
        }
        root._migrated = parsed?.migrated === true;
        root.dates = Logic.normalizeAll(parsed?.dates);
        root.ready = true;
        // Not from inside the file's own handler: a save started there never
        // reports back, and _saving would mute every later change.
        Qt.callLater(root._migrate);
    }

    // Once, in the shell: the Countdowns widget used to keep its list in config.json.
    function _migrate(): void {
        const legacy = Config.options?.background?.widgets?.people_countdowns?.events;
        if (!root.ready || !Config.ready || legacy === undefined)
            return;
        if (root._migrated) {
            // The file on disk has them: the old list can go.
            if (legacy.length > 0)
                Config.options.background.widgets.people_countdowns.events = [];
            return;
        }
        const known = {};
        for (const entry of root.dates)
            known[entry.id] = true;
        root._write(root.dates.concat(Logic.fromLegacy(legacy).filter(entry => !known[entry.id])), true);
    }

    Connections {
        target: Config
        function onReadyChanged() {
            root._migrate();
        }
    }

    FileView {
        id: datesFile
        path: Directories.specialDatesPath
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: if (!root._saving) datesFile.reload()
        onLoaded: root._load(datesFile.text())
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                root._load("");
        }
        onSaved: {
            root._saving = false;
            root._migrate();
        }
        onSaveFailed: error => {
            root._saving = false;
            console.warn("[SpecialDates] could not save:", FileViewError.toString(error));
        }
    }
}

.pragma library

/*
 * Pure date math for SpecialDates: birthdays, anniversaries, celebrations and
 * countdowns kept in special-dates.json. An entry is
 *   { id, kind, title, date, yearly, contactId, remind: [days], notes }
 * where `date` is "YYYY-MM-DD", or "--MM-DD" when the year is not known.
 */

var KINDS = ["birthday", "anniversary", "celebration", "countdown"];

function pad(n) {
    return n < 10 ? "0" + n : String(n);
}

function leap(year) {
    return year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
}

// { year (0 = unknown), month, day } or null.
function parse(text) {
    var match = /^(?:(\d{4})|-)-(\d{2})-(\d{2})$/.exec(String(text === undefined || text === null ? "" : text).trim());
    if (!match)
        return null;
    var year = match[1] ? Number(match[1]) : 0;
    var month = Number(match[2]);
    var day = Number(match[3]);
    if (month < 1 || month > 12 || day < 1)
        return null;
    var last = [31, year === 0 || leap(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1];
    return day <= last ? { year: year, month: month, day: day } : null;
}

function key(date) {
    return String(date.getFullYear()).padStart(4, "0") + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate());
}

function format(date, withYear) {
    return withYear === false ? "--" + key(date).slice(5) : key(date);
}

function startOfDay(date) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

function addDays(date, days) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
}

// Whole calendar days, immune to a DST change in between.
function dayDiff(from, to) {
    return Math.round((Date.UTC(to.getFullYear(), to.getMonth(), to.getDate())
        - Date.UTC(from.getFullYear(), from.getMonth(), from.getDate())) / 86400000);
}

// Non-leap years observe February 29 on the 28th.
function observed(parts, year) {
    return new Date(year, parts.month - 1, parts.month === 2 && parts.day === 29 && !leap(year) ? 28 : parts.day);
}

function repeats(entry) {
    return entry.kind === "birthday" || entry.kind === "anniversary" || entry.yearly === true;
}

// A clean entry, or null when it has no usable title or date.
function normalize(raw) {
    if (!raw || typeof raw !== "object")
        return null;
    var parts = parse(raw.date);
    var title = String(raw.title || "").trim();
    var id = String(raw.id || "");
    if (!parts || !title || !id)
        return null;
    var kind = KINDS.indexOf(raw.kind) >= 0 ? raw.kind : "countdown";
    var remind = [];
    var source = raw.remind === undefined || raw.remind === null ? [0] : Array.from(raw.remind);
    for (var i = 0; i < source.length; i++) {
        var days = Math.round(Number(source[i]));
        if (isFinite(days) && days >= 0 && days <= 365 && remind.indexOf(days) < 0)
            remind.push(days);
    }
    remind.sort(function (a, b) { return a - b; });
    var entry = {
        id: id, kind: kind, title: title, date: String(raw.date).trim(),
        // Without a year there is no single day to count to.
        yearly: parts.year === 0 || raw.yearly === true,
        contactId: String(raw.contactId || ""), remind: remind, notes: String(raw.notes || "")
    };
    entry.yearly = repeats(entry);
    return entry;
}

function normalizeAll(list) {
    var out = [];
    var seen = {};
    var source = Array.from(list || []);
    for (var i = 0; i < source.length; i++) {
        var entry = normalize(source[i]);
        if (entry && !seen[entry.id]) {
            seen[entry.id] = true;
            out.push(entry);
        }
    }
    return out;
}

// The next day it falls on, `today` included; null when it is over.
function next(entry, today) {
    var parts = parse(entry.date);
    if (!parts)
        return null;
    var start = startOfDay(today);
    if (!repeats(entry)) {
        var once = observed(parts, parts.year);
        return once < start ? null : once;
    }
    var year = Math.max(start.getFullYear(), parts.year);
    var date = observed(parts, year);
    return date < start ? observed(parts, year + 1) : date;
}

function occursOn(entry, date) {
    var parts = parse(entry.date);
    if (!parts)
        return false;
    var year = date.getFullYear();
    if (repeats(entry) ? year < parts.year : year !== parts.year)
        return false;
    var day = observed(parts, year);
    return day.getMonth() === date.getMonth() && day.getDate() === date.getDate();
}

// Age or years since, on `date`; -1 when the year is unknown or it does not repeat.
function years(entry, date) {
    var parts = parse(entry.date);
    return parts && parts.year > 0 && repeats(entry) ? Math.max(0, date.getFullYear() - parts.year) : -1;
}

// [{ entry, date, days, years }] soonest first.
function upcoming(entries, today) {
    var out = [];
    for (var i = 0; i < entries.length; i++) {
        var date = next(entries[i], today);
        if (date)
            out.push({ entry: entries[i], date: date, days: dayDiff(today, date), years: years(entries[i], date) });
    }
    return out.sort(function (a, b) {
        return a.days - b.days || a.entry.title.localeCompare(b.entry.title);
    });
}

// Reminders due on `today`: [{ entry, date, days, years }], `days` ahead of the date.
function remindersOn(entries, today) {
    var out = [];
    for (var i = 0; i < entries.length; i++) {
        for (var j = 0; j < entries[i].remind.length; j++) {
            var days = entries[i].remind[j];
            var date = addDays(today, days);
            if (occursOn(entries[i], date))
                out.push({ entry: entries[i], date: date, days: days, years: years(entries[i], date) });
        }
    }
    return out;
}

// A phone contact's birthday as an entry, or null.
function fromContact(contact) {
    var birthday = contact ? contact.birthday : null;
    if (!birthday || contact.nameless === true || !contact.displayName)
        return null;
    var year = Number(birthday.year || 0);
    var date = (year > 0 ? String(year).padStart(4, "0") : "-") + "-" + pad(Number(birthday.month || 0)) + "-" + pad(Number(birthday.day || 0));
    var entry = normalize({ id: "contact:" + contact.id, kind: "birthday", title: contact.displayName,
        date: date, contactId: String(contact.id), remind: [0] });
    if (entry)
        entry.fromContact = true;
    return entry;
}

// The old Countdowns widget list (config) as entries. Ids are stable, so two
// processes that migrate at once write the same thing.
function fromLegacy(events) {
    var out = [];
    var source = Array.from(events || []);
    for (var i = 0; i < source.length; i++) {
        var entry = normalize({ id: "legacy-" + i, kind: "countdown", title: source[i] ? source[i].title : "",
            date: source[i] ? source[i].date : "", yearly: source[i] ? source[i].yearly : false });
        if (entry)
            out.push(entry);
    }
    return out;
}

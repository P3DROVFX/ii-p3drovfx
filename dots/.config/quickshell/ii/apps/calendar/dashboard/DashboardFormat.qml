pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.modules.common

/**
 * Text the dashboard builds from numbers and dates: plurals (two keys, never
 * "1 cards"), locale dates and times, countdowns. Day and month names come
 * from the locale, the week start and time format from the shell's config.
 */
Singleton {
    id: root

    readonly property string localeName: {
        const configured = String(Config.options?.calendar?.locale ?? "").replace("-", "_");
        const ui = String(Translation.languageCode ?? "");
        // The UI language wins when it is set: a pt_BR interface with an en-GB
        // calendar locale would mix "Sexta" with "Friday".
        return ui.length > 0 && ui !== "auto" ? ui : (configured || Qt.locale().name);
    }
    readonly property var locale: Qt.locale(root.localeName)
    // Config: 0 = Monday … 6 = Sunday. JS getDay(): 0 = Sunday.
    readonly property int firstDayJs: ((Number(Config.options?.time?.firstDayOfWeek ?? 0) + 1) % 7)
    readonly property string timeFormat: {
        const format = String(Config.options?.time?.format ?? "hh:mm");
        return /ap|AP/.test(format) ? "h:mm AP" : "HH:mm";
    }

    function capitalize(text) {
        const s = String(text ?? "");
        return s.length > 0 ? s.charAt(0).toLocaleUpperCase() + s.slice(1) : s;
    }

    function plural(count, singular, pluralText) {
        return Translation.tr(count === 1 ? singular : pluralText).arg(count);
    }

    function time(date) {
        return date instanceof Date && !isNaN(date.getTime()) ? date.toLocaleTimeString(root.locale, root.timeFormat) : "";
    }

    function timeRange(start, end) {
        return root.time(start) + "–" + root.time(end);
    }

    function fmt(date, pattern) {
        return date instanceof Date && !isNaN(date.getTime()) ? date.toLocaleDateString(root.locale, pattern) : "";
    }

    // "Friday, December 12" / "Sexta, 12 de dezembro"
    function longDay(date) {
        return root.capitalize(root.fmt(date, Translation.tr("dddd, MMMM d")));
    }

    // "Fri, Dec 12" style chip: "Sexta, 12 dez"
    function chipDay(date) {
        return root.capitalize(root.fmt(date, Translation.tr("dddd, MMM d")).replace(".", ""));
    }

    // "Thu, Dec 19" / "qui, 19 dez"
    function shortDay(date) {
        return root.fmt(date, Translation.tr("ddd, MMM d")).replace(/\./g, "");
    }

    // "Dec 19" / "19 dez"
    function dayMonth(date) {
        return root.fmt(date, Translation.tr("MMM d")).replace(/\./g, "");
    }

    function weekdayShort(date) {
        return root.capitalize(root.fmt(date, "ddd").replace(/\./g, ""));
    }

    function weekdayNarrow(date) {
        return root.capitalize(root.locale.dayName(date.getDay(), Locale.NarrowFormat));
    }

    function monthName(date) {
        return root.locale.standaloneMonthName(date.getMonth(), Locale.LongFormat);
    }

    function dayDiff(from, to) {
        const a = Date.UTC(from.getFullYear(), from.getMonth(), from.getDate());
        const b = Date.UTC(to.getFullYear(), to.getMonth(), to.getDate());
        return Math.round((b - a) / 86400000);
    }

    // "Today" / "Tomorrow" / "Yesterday" / "Thu" (this week) / "Dec 19".
    function relativeDay(date, now) {
        if (!(date instanceof Date) || isNaN(date.getTime()))
            return "";
        const diff = root.dayDiff(now ?? new Date(), date);
        if (diff === 0)
            return Translation.tr("Today");
        if (diff === 1)
            return Translation.tr("Tomorrow");
        if (diff === -1)
            return Translation.tr("Yesterday");
        if (diff > 1 && diff < 7)
            return root.weekdayShort(date);
        return root.dayMonth(date);
    }

    // "Today 14:00", "Thu 10:00"
    function relativeDayTime(date, now) {
        return root.relativeDay(date, now) + " " + root.time(date);
    }

    // 25 → "25 min", 130 → "2 h 10", 120 → "2 h", 3000 → "2 d"
    function countdown(minutes) {
        const total = Math.max(0, Math.round(minutes));
        if (total < 60)
            return Translation.tr("%1 min").arg(total);
        if (total < 24 * 60) {
            const h = Math.floor(total / 60);
            const m = total % 60;
            return m === 0 ? Translation.tr("%1 h").arg(h) : Translation.tr("%1 h %2").arg(h).arg(m < 10 ? "0" + m : m);
        }
        return root.plural(Math.floor(total / (24 * 60)), "%1 day", "%1 days");
    }

    // 580 → "9 h 40", 60 → "1 h", 20 → "20 min"
    function hours(minutes) {
        const total = Math.max(0, Math.round(minutes));
        const h = Math.floor(total / 60);
        const m = total % 60;
        if (h === 0)
            return Translation.tr("%1 min").arg(m);
        return m === 0 ? Translation.tr("%1 h").arg(h) : Translation.tr("%1 h %2").arg(h).arg(m < 10 ? "0" + m : m);
    }

    function daysText(days) {
        return root.plural(days, "%1 day", "%1 days");
    }

    // Milestone kind → label.
    function milestoneKind(kind) {
        switch (kind) {
        case "custom":
            return Translation.tr("Milestone");
        case "exam":
            return Translation.tr("Exam");
        case "seminar":
            return Translation.tr("Seminar");
        case "deadline":
            return Translation.tr("Deadline");
        default:
            return Translation.tr("None");
        }
    }

    function statusName(status) {
        switch (status) {
        case "doing":
            return Translation.tr("Doing");
        case "review":
            return Translation.tr("Review");
        case "done":
            return Translation.tr("Done");
        default:
            return Translation.tr("To do");
        }
    }
}

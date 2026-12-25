import QtQuick
import qs.services
import qs.modules.common.widgets

/** The next event: the minutes left on its marker and round the rim, and what it is. */
MarkerPill {
    readonly property int minutes: CalendarNotifier.soonMinutes
    symbol: CalendarNotifier.soonMeetingUrl !== "" ? "videocam" : "event"
    figure: CalendarNotifier.soon && minutes > 0 ? String(minutes) : ""
    shape: MaterialShape.Shape.Cookie7Sided
    text: String(CalendarNotifier.soon?.content ?? "")
    progress: CalendarNotifier.soon ? Math.max(0, Math.min(1, minutes / CalendarNotifier.soonLeadMinutes)) : -1
}

pragma Singleton
import QtQuick

QtObject {
    property bool eventsAvailable: true
    property var events: [
        { startDate: new Date(2026, 11, 28), endDate: new Date(2026, 11, 28), allDay: true, content: "Aniversário da Bia" },
        { startDate: new Date(2026, 11, 28, 15), endDate: new Date(2026, 11, 28, 16), content: "Almoço" },
        { startDate: new Date(2026, 11, 28, 18), endDate: new Date(2026, 11, 28, 19), content: "Reunião com a equipe" },
        { startDate: new Date(2026, 11, 30, 9), endDate: new Date(2026, 11, 30, 10), content: "Revisar projeto" }
    ]
    function isAllDayEvent(event) { return event.allDay === true }
    function eventsForDay(date) { return events.filter(evt => evt.startDate.toDateString() === date.toDateString()) }
}

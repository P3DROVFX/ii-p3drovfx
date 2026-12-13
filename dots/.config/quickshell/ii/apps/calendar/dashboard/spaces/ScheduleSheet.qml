pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "../DashboardLogic.js" as Logic

SheetFrame {
    id: sheet

    required property var host
    property string spaceId: ""
    property string taskId: ""
    property var existing: null
    property var draftModes: StudyService.data.eventSettings?.["uid:" + sheet.existing?.uid]?.modeIds ?? []
    property bool pomodoro: !!sheet.existing
    readonly property var task: sheet.host.dash.task(sheet.taskId)
    readonly property var space: StudyService.spaceById(sheet.spaceId)
    readonly property var owner: sheet.taskId ? { type: "task", id: sheet.taskId } : { type: "space", id: sheet.spaceId }
    property string name: sheet.existing ? sheet.host.dash.eventTitle(sheet.existing) : sheet.task?.content || sheet.space?.name || ""
    property date start: {
        if (sheet.existing) return sheet.existing.startDate;
        const next = new Date(Math.ceil((Date.now() + 60000) / 900000) * 900000);
        const day = sheet.task?.due;
        return day && day > next ? new Date(day.getFullYear(), day.getMonth(), day.getDate(), 9) : next;
    }
    property int minutes: sheet.existing ? Math.round((sheet.existing.endDate - sheet.existing.startDate) / 60000) : sheet.pomodoro ? Math.round(TimerService.focusTime / 60) : 60
    readonly property var plan: (sheet.existing && SpacesService.focusPlan(Object.assign({}, sheet.existing, {
        startDate: sheet.start, endDate: new Date(sheet.start.getTime() + sheet.minutes * 60000)
    }))) || Logic.focusPlan(sheet.minutes, TimerService.focusTime, TimerService.breakTime)
    readonly property bool valid: sheet.name.trim() && sheet.minutes > 0 && sheet.minutes <= 1440
    property bool saving: false
    property string error: ""

    symbol: sheet.pomodoro ? "timer" : "event"
    title: sheet.existing ? Translation.tr("Edit Pomodoro") : sheet.pomodoro ? Translation.tr("Schedule Pomodoro") : Translation.tr("Create event")
    subtitle: [sheet.space?.name, CalendarService.defaultCalendar].filter(Boolean).join(" · ")
    onCloseRequested: sheet.host.closeSheet()

    SheetTextField {
        Layout.fillWidth: true
        caption: Translation.tr("Title")
        text: sheet.name
        onEdited: text => sheet.name = text
    }

    RowLayout {
        Layout.fillWidth: true
        SheetField {
            Layout.fillWidth: true
            caption: Translation.tr("Date")
            value: Qt.formatDate(sheet.start, "dd MMM yyyy")
            onClicked: sheet.host.pickDate(sheet.start, caption, d => {
                sheet.start = new Date(d.getFullYear(), d.getMonth(), d.getDate(), sheet.start.getHours(), sheet.start.getMinutes());
            })
        }
        SheetField {
            Layout.fillWidth: true
            caption: Translation.tr("Time")
            value: DashboardFormat.time(sheet.start)
            onClicked: sheet.host.pickTime(sheet.start.getHours(), sheet.start.getMinutes(), caption, (h,m) => {
                sheet.start = new Date(sheet.start.getFullYear(), sheet.start.getMonth(), sheet.start.getDate(), h, m);
            })
        }
    }

    SheetTextField {
        Layout.fillWidth: true
        caption: Translation.tr("Duration (minutes)")
        text: String(sheet.minutes)
        input.validator: IntValidator { bottom: 1; top: 1440 }
        onEdited: text => sheet.minutes = Number(text)
    }

    ModePicker {
        Layout.fillWidth: true
        selectedIds: sheet.draftModes
        inheritedIds: sheet.existing ? SpacesService.inheritedModes(sheet.existing.uid)
            : (sheet.space?.modeIds ?? []).concat(SpacesService.spacesFor({ type: "task", id: sheet.taskId }).reduce((ids, s) => ids.concat(s.modeIds ?? []), []))
        onEdited: ids => sheet.draftModes = ids
    }

    AutomationRow {
        Layout.fillWidth: true
        caption: Translation.tr("Pomodoro")
        symbol: "timer"
        value: Translation.tr("%1 × %2 min at %3").arg(sheet.plan.cycles).arg(sheet.plan.focusMin).arg(DashboardFormat.time(sheet.start))
        active: sheet.pomodoro
        onSwitched: on => sheet.pomodoro = on
    }

    DText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: DashboardStyle.sub
        visible: !sheet.existing
        text: Translation.tr("Open the event in Calendar to change its date or duration.")
    }

    DButton {
        Layout.fillWidth: true
        visible: !!sheet.existing
        symbol: "event"
        label: Translation.tr("Open event")
        onClicked: sheet.host.calendarRequested("openEvent", { event: sheet.existing })
    }

    DButton {
        Layout.fillWidth: true
        enabled: sheet.valid
        symbol: "play_arrow"
        variant: "tonal"
        label: Translation.tr("Start focus now")
        onClicked: sheet.host.startFocus(sheet.name.trim(), sheet.minutes, sheet.owner)
    }

    DText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        visible: text.length > 0
        color: DashboardStyle.er
        text: sheet.error || (!sheet.existing && !CalendarService.canCreate ? Translation.tr("No writable calendar")
            : sheet.pomodoro && sheet.start <= sheet.host.dash.now ? Translation.tr("Choose a future time")
            : sheet.pomodoro && Config.options?.calendar?.dashboard?.automations === false ? Translation.tr("Dashboard automations are off") : "")
    }

    function save(): void {
        const refs = [];
        if (sheet.spaceId)
            refs.push({ type: "space", id: sheet.spaceId });
        if (sheet.taskId)
            refs.push({ type: "task", id: sheet.taskId });
        if (sheet.pomodoro)
            refs.push({ type: "focus", id: sheet.owner.type + ":" + sheet.owner.id });
        const end = new Date(sheet.start.getTime() + sheet.minutes * 60000);
        sheet.saving = true;
        sheet.host.scheduleEvent({
            uid: sheet.existing?.uid || CalendarService.newEventUid(),
            summary: sheet.name.trim(),
            start: CalendarService.localIso(sheet.start, Qt.formatTime(sheet.start, "hh:mm")),
            end: CalendarService.localIso(end, Qt.formatTime(end, "hh:mm")),
            allDay: false, links: refs
        }, sheet);
    }

    footer: [
        SheetFooter {
            width: parent.width
            primaryEnabled: sheet.valid && !sheet.saving && (!!sheet.existing || CalendarService.canCreate) && (!sheet.pomodoro || sheet.start > sheet.host.dash.now)
            primaryText: sheet.existing ? Translation.tr("Save") : Translation.tr("Create event")
            onSecondaryClicked: sheet.host.closeSheet()
            onPrimaryClicked: sheet.save()
        }
    ]
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard.components as Dash

StyledFlickable {
    id: root
    property bool history: false
    property date now: new Date()
    property var draft: null
    property string message: ""
    property bool saving: false
    property string query: ""
    property bool choosing: false
    clip: true
    contentWidth: width
    contentHeight: body.implicitHeight

    Component.onCompleted: {
        CalendarService.activate();
        NotesService.activate();
        StudyService.activate();
    }
    Timer { running: root.visible; interval: 15000; repeat: true; onTriggered: root.now = new Date() }
    onHistoryChanged: contentY = 0

    readonly property var agenda: CalendarService.timelineEvents.filter(e => e.endDate > root.now)
        .map(event => ({ event, plan: SpacesService.focusPlan(event) }))
        .filter(row => row.plan && !row.plan.skipped)
        .sort((a,b) => a.event.startDate - b.event.startDate)
    property string historyQuery: ""
    readonly property var historyRows: StudyService.focusSessions.filter(s => {
        const term = root.historyQuery.trim().toLowerCase();
        if (!term || s.label.toLowerCase().includes(term)) return true;
        if (!s.link) return false;
        return SpacesService.describe(s.link).title.toLowerCase().includes(term)
            || SpacesService.spacesFor(s.link).some(space => space.name.toLowerCase().includes(term));
    }).reverse()
    readonly property string format: "yyyy-MM-dd hh:mm"
    readonly property date start: Date.fromLocaleString(Qt.locale(), root.draft?.date ?? "", root.format)
    readonly property int lengthMin: root.draft ? root.draft.focusMin * root.draft.cycles + root.draft.breakMin * (root.draft.cycles - 1) : 0
    readonly property date end: new Date(root.start.getTime() + root.lengthMin * 60000)
    readonly property bool valid: !!root.draft && !!root.draft.title.trim() && root.start > root.now
        && root.draft.focusMin > 0 && root.draft.breakMin > 0 && root.draft.cycles > 0 && root.lengthMin <= 1440
    readonly property var conflict: root.valid ? CalendarService.timelineEvents.find(e => !e.allDay && e.status !== "CANCELLED" &&
        e.uid !== root.draft.event?.uid && e.startDate < root.end && e.endDate > root.start) : null
    function edit(row, delay) {
        const event = row?.event;
        const plan = row?.plan;
        const start = delay ? new Date(Math.max(Date.now(), event.startDate.getTime()) + delay * 60000)
            : event?.startDate ?? new Date(Math.ceil((Date.now() + 60000) / 900000) * 900000);
        root.draft = { event, title: event?.content || event?.summary || Translation.tr("Focus"),
            date: Qt.formatDateTime(start, root.format), owner: plan?.owner ?? null,
            focusMin: plan?.focusMin ?? Math.round(TimerService.focusTime / 60),
            breakMin: plan?.breakMin ?? Math.round(TimerService.breakTime / 60),
            cycles: plan?.cycles ?? 1, notifyOnly: !!plan?.notifyOnly };
        root.message = "";
        root.choosing = false;
        root.query = "";
        root.contentY = 0;
    }
    function change(key, value) {
        const next = Object.assign({}, root.draft);
        next[key] = value;
        root.draft = next;
    }
    function save() {
        if (!root.valid || root.saving) return;
        const d = root.draft;
        const uid = d.event?.uid || CalendarService.newEventUid();
        const owner = d.owner;
        const fields = { summary: d.title.trim(), start: CalendarService.localIso(root.start, Qt.formatTime(root.start, "hh:mm")),
            end: CalendarService.localIso(root.end, Qt.formatTime(root.end, "hh:mm")), allDay: false };
        root.saving = true;
        const finish = reply => {
            root.saving = false;
            if (!reply?.ok) {
                root.message = reply?.error || Translation.tr("Could not create the event");
                return;
            }
            if (!d.event) StudyService.mergeEventLinks("uid:" + uid, fields.links);
            StudyService.updateEvent("uid:" + uid, { focus: { managed: !!fields.links || !!SpacesService.focusPlan(d.event)?.managed,
                focusMin: d.focusMin, breakMin: d.breakMin, cycles: d.cycles, notifyOnly: d.notifyOnly } });
            CalendarService.notifyShellReload();
            root.message = "";
            root.draft = null;
            root.now = new Date();
            root.contentY = 0;
        };
        if (d.event) {
            CalendarService.saveEventFields(d.event, fields, "all", finish);
        } else {
            fields.uid = uid;
            fields.links = owner ? [owner] : [];
            fields.links.push({ type: "focus", id: owner ? owner.type + ":" + owner.id : "event:" + uid });
            CalendarService.createEventFields(CalendarService.defaultCalendar, fields, finish);
        }
    }
    function cancelFocus(row) {
        const key = "uid:" + row.event.uid;
        StudyService.updateEvent(key, { focus: { disabled: true } });
        const event = { type: "event", id: key };
        for (const ref of StudyService.linksOfType(event, "focus"))
            StudyService.unlink(event, ref);
        root.message = Translation.tr("Pomodoro cancelled. Calendar event kept.");
    }

    function dismiss(row, startNow) {
        const key = "uid:" + row.event.uid;
        const opts = StudyService.data.eventSettings[key]?.focus ?? {};
        StudyService.updateEvent(key, { focus: Object.assign({}, opts, { skipAt: row.event.startDate.getTime() }) });
        if (startNow) {
            TimerService.startFocusSession(row.event.content || row.event.summary, row.plan.focusMin * 60,
                row.plan.breakMin * 60, row.plan.cycles, row.plan.owner);
        } else {
            const entry = { at: new Date().toISOString(), minutes: 0, planned: row.plan.focusMin * row.plan.cycles,
                label: row.event.content || row.event.summary, status: "skipped", link: row.plan.owner };
            StudyService.update(next => next.focusSessions.push(entry));
        }
    }

    component Hint: Dash.DText {
        Layout.fillWidth: true
        size: 13
        wrapMode: Text.Wrap
        color: Appearance.colors.colOnSurfaceVariant
    }
    component Action: Dash.DButton {
        constrainLabel: true
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 36
        fontSize: 13
        leftPad: 8
        rightPad: 8
    }

    ColumnLayout {
        id: body
        width: parent.width
        spacing: 8
        Hint { visible: !!text; text: root.message }
        Hint { visible: !root.history && Config.options?.calendar?.dashboard?.automations === false; text: Translation.tr("Dashboard automations are off") }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !root.history && !root.draft
            Action {
                symbol: "add"
                label: CalendarService.canCreate ? Translation.tr("Schedule Pomodoro") : Translation.tr("No writable calendar")
                enabled: CalendarService.canCreate
                onClicked: root.edit(null, 0)
            }
            Hint { visible: !root.agenda.length; text: Translation.tr("No upcoming Pomodoros") }
            Repeater {
                model: root.agenda
                ColumnLayout {
                    required property var modelData
                    id: item
                    readonly property var event: modelData.event
                    readonly property var plan: modelData.plan
                    readonly property bool editable: !event.readOnly && !event.repeatSymbol && !event.recurrence && !event.recurring && !event.recurrenceId && !event.rrule && event.source !== "phone"
                        && (plan.managed || plan.owner.type !== "habit")
                    Layout.fillWidth: true
                    Dash.DText {
                        Layout.topMargin: 8
                        Layout.fillWidth: true
                        weight: 650
                        text: item.event.content || item.event.summary || Translation.tr("Focus")
                    }
                    Hint {
                        text: Qt.formatDateTime(item.event.startDate, "ddd dd MMM · hh:mm") + " – " + Qt.formatTime(item.event.endDate, "hh:mm")
                            + " · " + item.plan.cycles + " × " + item.plan.focusMin + " min"
                    }
                    Hint {
                        text: SpacesService.describe(item.plan.owner).title + " · " + (item.plan.notifyOnly ? Translation.tr("Notify only") : Translation.tr("Auto start"))
                    }
                    RowLayout {
                        Action {
                            symbol: "play_arrow"
                            label: Translation.tr("Start")
                            enabled: !TimerService.focusSessionActive && !TimerService.pomodoroRunning
                            onClicked: root.dismiss(item.modelData, true)
                        }
                        Action { visible: item.editable; label: "+15 min"; onClicked: root.edit(item.modelData, 15) }
                        Action { visible: item.editable; label: Translation.tr("Edit"); onClicked: root.edit(item.modelData, 0) }
                        Action { label: Translation.tr("Skip"); onClicked: root.dismiss(item.modelData, false) }
                    }
                    Action {
                        visible: item.editable && ["space", "task", "note", "event"].includes(item.plan.owner.type)
                        variant: "dashed"
                        label: Translation.tr("Cancel Pomodoro and keep event")
                        onClicked: root.cancelFocus(item.modelData)
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.history
            Dash.SheetTextField {
                Layout.fillWidth: true
                caption: Translation.tr("History")
                placeholder: Translation.tr("Search spaces, tasks or notes")
                onEdited: text => root.historyQuery = text
            }
            Hint {
                text: Translation.tr("%1 of %2 min completed").arg(root.historyRows.reduce((n,s) => n + s.minutes, 0))
                    .arg(root.historyRows.reduce((n,s) => n + s.planned, 0))
            }
            Repeater {
                model: root.history ? root.historyRows.slice(0, 100) : []
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Dash.DText {
                        Layout.fillWidth: true
                        text: parent.modelData.label + " · " + (parent.modelData.minutes ? parent.modelData.minutes + " min" :
                            parent.modelData.status === "skipped" ? Translation.tr("Skipped") : Translation.tr("Interrupted"))
                    }
                    Hint {
                        text: Qt.formatDateTime(new Date(parent.modelData.at), "dd MMM hh:mm")
                            + (parent.modelData.link ? " · " + SpacesService.describe(parent.modelData.link).title : "")
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !root.history && !!root.draft
            enabled: !root.saving
            Dash.SheetTextField {
                Layout.fillWidth: true
                caption: Translation.tr("Title")
                text: root.draft?.title ?? ""
                onEdited: text => root.change("title", text)
            }
            Dash.SheetTextField {
                Layout.fillWidth: true
                caption: Translation.tr("Start") + " · " + root.format
                text: root.draft?.date ?? ""
                onEdited: text => root.change("date", text)
            }
            RowLayout {
                Repeater {
                    model: [{key:"focusMin",label:Translation.tr("Focus")}, {key:"breakMin",label:Translation.tr("Break")}, {key:"cycles",label:Translation.tr("Cycles")}]
                    Dash.SheetTextField {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        caption: modelData.label
                        text: String(root.draft?.[modelData.key] || "")
                        input.validator: IntValidator { bottom: 1; top: 1440 }
                        onEdited: text => root.change(modelData.key, Number(text))
                    }
                }
            }
            Dash.AutomationRow {
                Layout.fillWidth: true
                caption: Translation.tr("Auto start")
                value: root.draft?.notifyOnly ? Translation.tr("Notify only") : Translation.tr("Start at event time")
                active: !root.draft?.notifyOnly
                onSwitched: on => root.change("notifyOnly", !on)
            }
            Action {
                visible: !root.draft?.event
                label: root.draft?.owner ? SpacesService.describe(root.draft.owner).title : Translation.tr("Link space, task, step or note")
                symbol: "link"
                onClicked: root.choosing = !root.choosing
            }
            Dash.SheetTextField {
                Layout.fillWidth: true
                visible: root.choosing
                caption: Translation.tr("Search")
                text: root.query
                onEdited: text => root.query = text
            }
            Repeater {
                model: root.choosing ? [{title:Translation.tr("None"),icon:"link_off",ref:null}].concat(SpacesService.choices(true)
                    .filter(c => c.title.toLowerCase().includes(root.query.toLowerCase())).slice(0, 30)) : []
                Action {
                    required property var modelData
                    label: modelData.title
                    symbol: modelData.icon
                    onClicked: { root.change("owner", modelData.ref); root.choosing = false; }
                }
            }
            Hint {
                text: !root.valid ? Translation.tr("Choose a future time and a duration up to 24 hours.")
                    : root.conflict ? Translation.tr("Overlaps with %1").arg(root.conflict.content || root.conflict.summary)
                    : Translation.tr("Ends at %1").arg(Qt.formatDateTime(root.end, "dd MMM hh:mm"))
            }
            Hint { visible: !!root.draft?.event; text: Translation.tr("Saving also changes the calendar event.") }
            RowLayout {
                Action { label: Translation.tr("Cancel"); onClicked: { root.draft = null; root.message = ""; } }
                Action { label: Translation.tr("Save"); variant: "filled"; enabled: root.valid; onClicked: root.save() }
            }
        }
    }
}

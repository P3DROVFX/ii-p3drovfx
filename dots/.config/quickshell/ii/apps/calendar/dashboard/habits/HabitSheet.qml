pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../DashboardLogic.js" as Logic

/**
 * New or edit habit: NAME, category, FREQUENCY (weekday chips or every N
 * hours), TIME / DURATION / SPACE, the CALENDAR and POMODORO automations
 * and a live CALENDAR PREVIEW of the next three occurrences.
 *
 * With the calendar automation on and a time set, the habit owns one
 * weekly recurring event (links: habit, space); editing moves it, turning
 * the automation off deletes it.
 */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "new"
    property string habitId: ""
    readonly property var dash: sheet.host.dash
    readonly property var existing: sheet.habitId ? StudyService.habitById(sheet.habitId) : null
    readonly property bool creating: sheet.existing === null
    readonly property var codes: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

    property string name: sheet.existing?.name ?? ""
    property string icon: sheet.existing?.icon ?? "local_fire_department"
    property string category: sheet.existing ? sheet.dash.habitCategory(sheet.existing) : "other"
    property var byDay: (sheet.existing?.schedule.byDay ?? ["MO", "WE", "FR"]).slice()
    property int everyHours: sheet.existing?.schedule.everyHours ?? 0
    property string time: sheet.existing?.schedule.time ?? ""
    property int durationMin: sheet.existing?.schedule.durationMin ?? 50
    property string spaceId: sheet.existing?.spaceId ?? ""
    property bool calendar: sheet.existing?.automations.calendar ?? true
    property bool pomodoro: sheet.existing?.automations.pomodoro ?? true
    property string error: ""

    readonly property var space: sheet.spaceId ? StudyService.spaceById(sheet.spaceId) : null
    readonly property var plan: Logic.focusPlan(sheet.durationMin, TimerService.focusTime, TimerService.breakTime)
    readonly property bool makesEvents: sheet.calendar && sheet.time.length > 0 && sheet.everyHours === 0 && sheet.byDay.length > 0
    readonly property var preview: sheet.everyHours > 0 ? [] : Logic.nextOccurrences(sheet.byDay, sheet.time, sheet.dash.now, 3)

    Component.onCompleted: if (sheet.creating) Qt.callLater(() => nameField.input.forceActiveFocus())

    function handleEscape(): bool {
        return false;
    }

    function toggleDay(code: string): void {
        const list = sheet.byDay.slice();
        const index = list.indexOf(code);
        if (index >= 0)
            list.splice(index, 1);
        else
            list.push(code);
        sheet.byDay = sheet.codes.filter(item => list.indexOf(item) >= 0);
        sheet.everyHours = 0;
    }

    function eventFields(uid: string): var {
        const first = Logic.nextOccurrences(sheet.byDay, sheet.time, Logic.startOfDay(sheet.dash.now), 1)[0] ?? sheet.dash.now;
        const end = new Date(first.getTime() + sheet.durationMin * 60000);
        const links = [{ type: "habit", id: sheet.habitId || uid }];
        if (sheet.spaceId)
            links.push({ type: "space", id: sheet.spaceId });
        return {
            uid: uid,
            summary: sheet.name.trim(),
            start: CalendarService.localIso(first, sheet.time),
            end: CalendarService.localIso(end, Qt.formatTime(end, "hh:mm")),
            allDay: false,
            recurrence: { freq: "WEEKLY", byDay: sheet.byDay },
            links: links
        };
    }

    function save(): void {
        const name = sheet.name.trim();
        if (!name) {
            nameField.input.forceActiveFocus();
            return;
        }
        if (sheet.everyHours === 0 && sheet.byDay.length === 0) {
            sheet.error = Translation.tr("Pick at least one day");
            return;
        }
        sheet.error = "";
        const fields = {
            name: name,
            icon: sheet.icon,
            category: sheet.category,
            schedule: { byDay: sheet.everyHours > 0 ? sheet.codes.slice() : sheet.byDay, time: sheet.everyHours > 0 ? null : (sheet.time || null), durationMin: sheet.durationMin, everyHours: sheet.everyHours || null },
            spaceId: sheet.spaceId || null,
            automations: { calendar: sheet.calendar, pomodoro: sheet.calendar && sheet.pomodoro, reminderMin: sheet.existing?.automations.reminderMin ?? null }
        };
        let id = sheet.habitId;
        const wasNew = sheet.creating;
        if (wasNew) {
            id = StudyService.createHabit(Object.assign({ shape: ["Cookie7Sided", "Clover4Leaf", "Burst", "Cookie9Sided", "Flower"][sheet.dash.habits.length % 5] }, fields));
            sheet.habitId = id;
        }
        let eventKey = sheet.existing?.eventKey ?? null;
        const parsed = eventKey ? StudyService.parseEventId(eventKey) : null;
        if (sheet.makesEvents && CalendarService.canCreate) {
            const event = parsed ? LinkResolver.eventFor(eventKey) : null;
            if (event) {
                const update = sheet.eventFields(parsed.uid);
                delete update.uid;
                CalendarService.saveEventFields(event, update, "all", () => CalendarService.notifyShellReload());
            } else {
                const uid = CalendarService.newEventUid();
                if (CalendarService.createEventFields(CalendarService.defaultCalendar, sheet.eventFields(uid), reply => {
                    if (reply?.ok)
                        CalendarService.notifyShellReload();
                    else
                        sheet.host.toast(reply?.error || Translation.tr("Could not create the event"), null, "error");
                })) {
                    eventKey = "uid:" + uid;
                    StudyService.link({ type: "event", id: eventKey }, { type: "habit", id: id });
                }
            }
        } else if (parsed && !sheet.makesEvents) {
            CalendarService.removeEventByUid(parsed.uid);
            StudyService.unlink({ type: "event", id: eventKey }, { type: "habit", id: id });
            eventKey = null;
        }
        StudyService.updateHabit(id, Object.assign({}, fields, { eventKey: eventKey }));
        if (sheet.spaceId)
            StudyService.link({ type: "habit", id: id }, { type: "space", id: sheet.spaceId });
        sheet.host.toast(wasNew ? Translation.tr("Habit created") : Translation.tr("Habit saved"), null, "local_fire_department");
        sheet.host.closeSheet();
    }

    function archive(): void {
        const id = sheet.habitId;
        StudyService.updateHabit(id, { archived: true });
        sheet.host.closeSheet();
        sheet.host.toast(Translation.tr("Habit archived"), () => StudyService.updateHabit(id, { archived: false }), "archive");
    }

    shape: MaterialShape.Shape.Cookie12Sided
    symbol: sheet.creating ? "add" : sheet.icon
    title: sheet.creating ? Translation.tr("New habit") : Translation.tr("Edit habit")
    subtitle: [sheet.dash.categories.find(item => item.id === sheet.category)?.label ?? sheet.category,
        sheet.makesEvents ? Translation.tr("becomes events and automatic focus") : Translation.tr("a check-in a day")].join(" · ")
    onCloseRequested: sheet.host.closeSheet()

    SheetTextField {
        id: nameField
        Layout.fillWidth: true
        caption: Translation.tr("Name")
        placeholder: Translation.tr("Anatomy flashcards, run…")
        text: sheet.name
        onEdited: text => sheet.name = text
        onSubmitted: sheet.save()
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: sheet.dash.categories

            FilterChip {
                required property var modelData
                label: modelData.label
                symbol: sheet.category === modelData.id ? "check" : modelData.icon
                selected: sheet.category === modelData.id
                chipHeight: 36
                fontSize: 13
                onClicked: { customCategory.text = ""; sheet.category = modelData.id }
            }
        }
    }

    SheetTextField {
        id: customCategory
        Layout.fillWidth: true
        caption: Translation.tr("Custom category")
        placeholder: Translation.tr("Work, family, creativity…")
        onEdited: text => sheet.category = text.trim() || "other"
    }

    // FREQUENCY.
    SectionCaption {
        caption: Translation.tr("Frequency")
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: sheet.codes

            RippleButton {
                id: dayChip
                required property string modelData
                required property int index
                readonly property bool on: sheet.everyHours === 0 && sheet.byDay.indexOf(dayChip.modelData) >= 0
                readonly property var date: Logic.addDays(sheet.dash.today, (dayChip.index - (sheet.dash.today.getDay() + 6) % 7))
                implicitWidth: 44
                implicitHeight: 44
                buttonRadius: 22
                colBackground: dayChip.on ? DashboardStyle.sc : "transparent"
                colBackgroundHover: dayChip.on ? DashboardStyle.scHover : DashboardStyle.tint(DashboardStyle.tx, 6)
                Accessible.role: Accessible.CheckBox
                Accessible.checked: dayChip.on
                Accessible.name: DashboardFormat.weekdayShort(dayChip.date)
                onClicked: sheet.toggleDay(dayChip.modelData)

                DashedBorder {
                    anchors.fill: parent
                    visible: !dayChip.on
                    radius: 22
                    borderWidth: 1.5
                    color: DashboardStyle.ol
                }

                // The content lays itself out over the whole control (Button pads 8 px by default).
                padding: 0
                contentItem: DText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: DashboardFormat.weekdayNarrow(dayChip.date)
                    size: 15
                    weight: DashboardStyle.weightSemi
                    color: dayChip.on ? DashboardStyle.onsc : DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }
        }
    }

    FilterChip {
        id: hoursChip
        label: sheet.everyHours > 0 ? Translation.tr("Every %1 hours").arg(sheet.everyHours) : Translation.tr("Every N hours")
        symbol: sheet.everyHours > 0 ? "check" : "schedule"
        selected: sheet.everyHours > 0
        chipHeight: 36
        fontSize: 13
        onClicked: sheet.host.menu.openAtItem(hoursChip, [[1, 2, 3, 4].map(n => ({
            label: Translation.tr("Every %1 hours").arg(n), checked: sheet.everyHours === n, onClick: () => sheet.everyHours = n
        })).concat([{ label: Translation.tr("On weekdays above"), checked: sheet.everyHours === 0, onClick: () => sheet.everyHours = 0 }])], { width: 220 })
    }

    DText {
        Layout.fillWidth: true
        visible: sheet.error.length > 0
        text: sheet.error
        size: 13
        color: DashboardStyle.er
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        SheetField {
            id: timeField
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            enabled: sheet.everyHours === 0
            caption: Translation.tr("Time")
            value: sheet.time || Translation.tr("Any time")
            onClicked: sheet.host.menu.openAtItem(timeField, [[
                { icon: "schedule", label: Translation.tr("Pick a time…"), onClick: () => {
                    const parts = (sheet.time || "19:00").split(":");
                    sheet.host.pickTime(Number(parts[0]), Number(parts[1]), Translation.tr("Habit time"), (hour, minute) => sheet.time = (hour < 10 ? "0" : "") + hour + ":" + (minute < 10 ? "0" : "") + minute);
                } },
                { icon: "all_inclusive", label: Translation.tr("Any time"), checked: !sheet.time, onClick: () => sheet.time = "" }
            ]], { width: 200 })
        }

        SheetField {
            id: durationField
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Duration")
            value: DashboardFormat.hours(sheet.durationMin)
            onClicked: sheet.host.menu.openAtItem(durationField, [[15, 25, 30, 45, 50, 60, 90, 120, 180].map(minutes => ({
                label: DashboardFormat.hours(minutes), checked: sheet.durationMin === minutes, onClick: () => sheet.durationMin = minutes
            }))], { width: 160 })
        }

        SheetField {
            id: spaceField
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Space")
            value: sheet.space?.name ?? Translation.tr("None")
            onClicked: sheet.host.menu.openAtItem(spaceField, [
                StudyService.activeSpaces.map(space => ({ icon: space.icon, label: space.name, checked: space.id === sheet.spaceId, onClick: () => sheet.spaceId = space.id })),
                [{ icon: "block", label: Translation.tr("None"), checked: !sheet.spaceId, onClick: () => sheet.spaceId = "" }]
            ], { align: "right", width: 220 })
        }
    }

    // AUTOMATIONS.
    SectionCaption {
        caption: Translation.tr("Automations")
    }

    AutomationRow {
        Layout.fillWidth: true
        caption: Translation.tr("Calendar")
        value: sheet.time ? Translation.tr("Create an event on each day") : Translation.tr("Needs a time")
        symbol: "event_repeat"
        active: sheet.calendar
        onSwitched: on => sheet.calendar = on
    }

    AutomationRow {
        Layout.fillWidth: true
        enabled: sheet.calendar
        opacity: enabled ? 1 : 0.5
        caption: Translation.tr("Pomodoro in Clock")
        value: Translation.tr("%1 × %2 min when the event starts").arg(sheet.plan.cycles).arg(sheet.plan.focusMin)
        symbol: "timer"
        active: sheet.calendar && sheet.pomodoro
        onSwitched: on => sheet.pomodoro = on
    }

    // CALENDAR PREVIEW.
    Rectangle {
        Layout.fillWidth: true
        visible: sheet.makesEvents
        implicitHeight: previewColumn.implicitHeight + 24
        radius: DashboardStyle.radiusField
        color: DashboardStyle.hst

        ColumnLayout {
            id: previewColumn
            anchors.fill: parent
            anchors.margins: 12
            anchors.leftMargin: 14
            spacing: 8

            DText {
                text: Translation.tr("Calendar preview").toUpperCase()
                size: DashboardStyle.captionSize
                weight: DashboardStyle.weightBold
                tracking: 0.2
                color: DashboardStyle.sub
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: sheet.preview

                    Pill {
                        required property var modelData
                        symbol: "event"
                        label: DashboardFormat.capitalize(DashboardFormat.weekdayShort(modelData)).replace(".", "") + " " + modelData.getDate() + " · " + DashboardFormat.time(modelData)
                        bg: DashboardStyle.l1
                        fg: DashboardStyle.tx
                    }
                }
            }
        }
    }

    footer: [
        SheetFooter {
            width: parent.width
            destructive: !sheet.creating
            confirmText: Translation.tr("Confirm archive")
            secondaryText: sheet.creating ? Translation.tr("Cancel") : Translation.tr("Archive")
            secondarySymbol: sheet.creating ? "" : "archive"
            primaryText: sheet.creating ? Translation.tr("Create habit") : Translation.tr("Save")
            primarySymbol: sheet.creating ? "add" : "check"
            primaryEnabled: sheet.name.trim().length > 0
            onSecondaryClicked: sheet.creating ? sheet.host.closeSheet() : sheet.archive()
            onPrimaryClicked: sheet.save()
        }
    ]
}

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material
import qs.modules.common.functions
import "."
import "TimetableHelpers.js" as H
import "EventTimeline.js" as Timeline

Item {
    id: root

    readonly property real spacing: 0
    property string viewMode: "week"

    readonly property bool eventPopupVisible: eventSidebar.open

    property int startHour: 0
    property int startMinute: 0
    property int endHour: 24
    property int slotDuration: 60 // in minutes
    readonly property list<int> slotHeightSteps: [64, 80, 96, 120, 144, 168, 192]
    property int slotHeight: 96
    readonly property int paneGap: 10
    readonly property int dayHeaderHeight: 44
    property int timeColumnWidth: 78
    property real maxContentWidth: 1600
    property real navBarHeight: 62

    readonly property int totalSlots: Math.floor(((endHour * 60) - (startHour * 60 + startMinute)) / slotDuration)
    readonly property real pixelsPerMinute: slotHeight / slotDuration
    readonly property int contentHeight: totalSlots * slotHeight

    property real maxHeight: 700
    property bool allDayExpanded: false
    readonly property int collapsedAllDayRows: 2
    readonly property int expandedAllDayRows: 5
    readonly property int visibleAllDayRows: Math.min(root.maxHeaderChipCount, root.allDayExpanded ? root.expandedAllDayRows : root.collapsedAllDayRows)
    readonly property bool hasExpandableAllDayLane: root.maxHeaderChipCount > root.collapsedAllDayRows
    readonly property int allDayExpanderHeight: 28
    readonly property real headerHeight: root.dayHeaderHeight + (root.visibleAllDayRows > 0
        ? 16 + root.visibleAllDayRows * (allDayChipHeight + allDayChipSpacing) - allDayChipSpacing
            + (root.hasExpandableAllDayLane ? root.allDayExpanderHeight + root.allDayChipSpacing : 0)
        : 0)
    property real currentTimeY: -1
    property bool initialScrollApplied: false
    property bool sportsEnabled: false
    property string requestedSportsRange: ""
    readonly property int visibleDayCount: root.viewMode === "threeDay" ? 3 : 7
    property date viewWeekStart: root.rangeStartFor(DateTime.clock.date)
    property bool followingCurrentWeek: true
    property real weekOpacity: 1
    property real weekShiftX: 0
    property real zoomWheelAccumulator: 0
    property bool componentReady: false
    property var keyboardDate: H.startOfDay(DateTime.clock.date)
    property bool keyboardNavigationActive: true
    property bool showShortcutHints: false
    property bool ctrlPressed: false
    readonly property bool hintsVisible: root.showShortcutHints || root.ctrlPressed
    readonly property int dayCount: root.days?.length ?? 0
    readonly property bool initialLoadComplete: root.componentReady && root.dayCount > 0
    readonly property date currentWeekStart: root.rangeStartFor(DateTime.clock.date)
    readonly property date viewWeekEnd: H.addDays(root.viewWeekStart, root.visibleDayCount - 1)
    readonly property bool viewingCurrentWeek: H.startOfDay(DateTime.clock.date).getTime() >= H.startOfDay(root.viewWeekStart).getTime()
        && H.startOfDay(DateTime.clock.date).getTime() <= H.startOfDay(root.viewWeekEnd).getTime()

    readonly property real eventRailWidth: Math.max(300, Math.min(390, root.width * 0.29))
    readonly property real usableWidth: root.width - (eventSidebar.open ? root.eventRailWidth + 14 : 0)
    readonly property bool compactNav: root.usableWidth < 830
    readonly property real dayColumnWidth: grid.columnWidth
    readonly property int currentDayIndex: {
        for (let index = 0; index < root.days.length; index++) {
            if (H.sameDate(root.days[index]?.sportsDate, DateTime.clock.date))
                return index;
        }
        return -1;
    }
    readonly property string clockDayKey: Qt.formatDate(DateTime.clock.date, "yyyy-MM-dd")

    implicitWidth: maxContentWidth
    implicitHeight: Math.min(navBarHeight + headerHeight + contentHeight, maxHeight)

    property var pendingEdits: ({})
    property string mutationError: ""
    readonly property var timeline: Timeline.project(CalendarService.timelineEvents, root.viewWeekStart,
        root.visibleDayCount, root.pendingEdits)

    function setPending(key, change) {
        const edits = Object.assign({}, root.pendingEdits);
        if (change)
            edits[key] = change;
        else
            delete edits[key];
        root.pendingEdits = edits;
    }

    function finishMutation(key, reply) {
        const change = root.pendingEdits[key];
        if (!reply?.ok) {
            root.setPending(key, null);
            root.mutationError = reply?.error || Translation.tr("Could not save the calendar change.");
        } else if (!reply.revision || CalendarService.snapshotRevision >= reply.revision) {
            root.setPending(key, null);
        } else if (change) {
            root.setPending(key, Object.assign({}, change, { revision: reply.revision }));
        }
    }

    function dispatchFields(event, fields, scope) {
        const key = Timeline.eventKey(event);
        if (root.pendingEdits[key])
            return;
        const start = CalendarService.localDateFromIso(fields.start) ?? (fields.start ? new Date(fields.start) : null);
        const end = CalendarService.localDateFromIso(fields.end) ?? (fields.end ? new Date(fields.end) : null);
        const project = !event.repeatSymbol || scope === "this";
        root.mutationError = "";
        root.setPending(key, { key: Timeline.occurrenceKey(event),
            start: project ? start : null, end: project ? end : null });
        CalendarService.saveEventFields(event, fields, scope, reply => root.finishMutation(key, reply));
    }

    function deleteEvent(event, scope) {
        if (!event?.uid || event.readOnly || event.optimistic)
            return;
        const key = Timeline.eventKey(event);
        if (root.pendingEdits[key])
            return;
        root.mutationError = "";
        root.setPending(key, { key: Timeline.occurrenceKey(event), remove: !event.repeatSymbol || scope === "this" });
        CalendarService.deleteEventWithScope(event, scope, reply => root.finishMutation(key, reply));
    }

    function reconcile(revision) {
        const edits = Object.assign({}, root.pendingEdits);
        for (const key in edits) {
            if (edits[key].revision && edits[key].revision <= revision)
                delete edits[key];
        }
        root.pendingEdits = edits;
    }

    // What the all-day lane shows besides khal's events: the day's holidays,
    // then birthdays, anniversaries and countdowns.
    function dayMarks(date): var {
        const holidays = Config.options.calendar.holidays.enable ? (Holidays.byDayKey[H.dayKeyOf(date)] ?? []) : [];
        return holidays.map(holiday => ({
            holidayEvent: true, readOnly: true, allDay: true, icon: "flag",
            content: holiday.localName || holiday.name || "", startDate: date, endDate: H.addDays(date, 1)
        })).concat(BirthdaysService.birthdaysForDate(date));
    }

    readonly property var days: {
        const timeline = root.timeline;
        // gamesForDate() reads a plain array, so depend explicitly on the
        // replacement that SportsService publishes after each refresh.
        const sportsGames = root.sportsEnabled ? SportsService.timetableGames : [];
        const result = [];
        for (let i = 0; i < root.visibleDayCount; i++) {
            const date = H.addDays(root.viewWeekStart, i);
            const games = root.sportsEnabled && Array.isArray(sportsGames) ? SportsService.gamesForDate(date) : [];
            result.push({
                name: Qt.formatDate(date, "dddd"),
                date: date,
                timed: timeline[i]?.timed ?? [],
                events: root.dayMarks(date).concat(timeline[i]?.allDay ?? []),
                weekend: date.getDay() === 0 || date.getDay() === 6,
                sportsDate: date,
                sportsCount: games.length
            });
        }
        return result;
    }
    readonly property int allDayChipHeight: 26
    readonly property int allDayChipSpacing: 4
    readonly property int maxHeaderChipCount: {
        if (!root.days || root.days.length === 0)
            return 0;
        let maxCount = 0;
        for (let i = 0; i < root.days.length; i++) {
            const sportsCount = Number(root.days[i]?.sportsCount ?? 0) > 0 ? 1 : 0;
            const count = (root.days[i]?.events ?? []).filter(event => CalendarService.isAllDayEvent(event)).length + sportsCount;
            if (count > maxCount)
                maxCount = count;
        }
        return maxCount;
    }

    property var nextEventData: null

    function clearGhostPreview() {
        grid.draft = null;
    }

    // ─── Helpers ───
    function updateCurrentTimeLine() {
        let time = DateTime.clock.date;
        let currentTotalMinutes = time.getHours() * 60 + time.getMinutes();
        let baseTotalMinutes = root.startHour * 60 + root.startMinute;
        currentTimeY = (currentTotalMinutes - baseTotalMinutes) * root.pixelsPerMinute;
    }

    function updateNextEvent() {
        const now = Timeline.gridMinute(DateTime.clock.date, root.viewWeekStart);
        const blocks = [].concat(...(root.days ?? []).map(day => day.timed));
        const next = blocks.find(block => block.day * Timeline.dayMinutes + block.end > now) ?? blocks[0];
        root.nextEventData = next ? { dayIndex: next.day, startMinutes: next.start, endMinutes: next.end } : null;
    }

    onDaysChanged: root.updateNextEvent()
    Connections {
        target: Persistent
        function onCalendarSlotHeightChanged() {
            root.slotHeight = Persistent.calendarSlotHeight;
        }
    }
    onPixelsPerMinuteChanged: root.updateCurrentTimeLine()

    function scrollToCurrentTime() {
        if (!styledFlickable || styledFlickable.height <= 0)
            return;
        let now = DateTime.clock.date;
        let diff = Math.max(0, (now.getHours() * 60 + now.getMinutes()) - (root.startHour * 60 + root.startMinute));
        let targetY = diff * root.pixelsPerMinute - (styledFlickable.height / 3);
        styledFlickable.contentY = Math.min(Math.max(0, targetY), Math.max(0, styledFlickable.contentHeight - styledFlickable.height));
    }

    function zoomSlotHeight(direction, viewportY) {
        const currentHeight = root.slotHeight;
        let currentIndex = root.slotHeightSteps.indexOf(currentHeight);
        if (currentIndex < 0) {
            currentIndex = 0;
            for (let i = 1; i < root.slotHeightSteps.length; i++) {
                if (Math.abs(root.slotHeightSteps[i] - currentHeight) < Math.abs(root.slotHeightSteps[currentIndex] - currentHeight))
                    currentIndex = i;
            }
        }

        const nextIndex = Math.max(0, Math.min(root.slotHeightSteps.length - 1, currentIndex + direction));
        const nextHeight = root.slotHeightSteps[nextIndex];
        if (nextHeight === currentHeight)
            return;

        const focalY = Math.max(0, Math.min(styledFlickable.height, viewportY));
        const oldPixelsPerMinute = currentHeight / root.slotDuration;
        const focalMinutes = (styledFlickable.contentY + focalY) / oldPixelsPerMinute;
        root.slotHeight = nextHeight;
        Persistent.setCalendarSlotHeight(nextHeight);
        Qt.callLater(() => {
            const targetY = focalMinutes * root.pixelsPerMinute - focalY;
            styledFlickable.contentY = Math.max(0, Math.min(targetY, styledFlickable.contentHeight - styledFlickable.height));
        });
    }

    function maybeApplyInitialScroll() {
        if (root.initialScrollApplied)
            return;
        if (!styledFlickable || styledFlickable.height <= 0 || !root.days || root.days.length === 0) {
            initialScrollRetryTimer.restart();
            return;
        }
        root.scrollToCurrentTime();
        root.initialScrollApplied = true;
    }

    // A Timer belongs to the week view and is destroyed with it. Keeping the
    // layout retry here avoids a self-perpetuating Qt.callLater callback after
    // the asynchronously-loaded view has been released.
    Timer {
        id: initialScrollRetryTimer
        interval: Appearance.animation.elementMoveFast.duration
        repeat: false
        onTriggered: root.maybeApplyInitialScroll()
    }

    // Leaving the editor for a day, an event or the sources ends the draft.
    Connections {
        target: eventSidebar
        function onModeChanged() {
            if (eventSidebar.mode !== "create")
                root.clearGhostPreview();
        }
    }

    function toggleSportsDay(date) {
        if (eventSidebar.open && eventSidebar.mode === "day" && eventSidebar.sportsListOnly && H.sameDate(eventSidebar.day, date)) {
            eventSidebar.close();
            return;
        }
        eventSidebar.sportsListOnly = true;
        eventSidebar.showSportsDay(date);
    }

    function toggleDay(date) {
        if (eventSidebar.open && eventSidebar.mode === "day" && !eventSidebar.sportsListOnly && H.sameDate(eventSidebar.day, date)) {
            eventSidebar.close();
            return;
        }
        eventSidebar.sportsListOnly = false;
        eventSidebar.showDay(date);
    }

    // The Dashboard's "Open event": show its week and its details.
    function openEvent(event) {
        if (!event?.startDate)
            return;
        root.goToWeek(event.startDate, 0);
        eventSidebar.sportsListOnly = false;
        eventSidebar.showEvent(event);
    }

    function startCreate(date) {
        if (!CalendarService.canCreate)
            return;
        eventSidebar.sportsListOnly = false;
        eventSidebar.startCreate(date);
    }

    function rangeStartFor(date) {
        return root.viewMode === "week"
            ? H.weekStartFor(date, Config.options?.time?.firstDayOfWeek ?? 1, Config.options?.cheatsheet?.timetableTodayFirst ?? false)
            : H.startOfDay(date);
    }

    function weekRangeLabel(compact) {
        const start = root.viewWeekStart;
        const end = root.viewWeekEnd;
        const sameMonth = start.getFullYear() === end.getFullYear() && start.getMonth() === end.getMonth();
        const sameYear = start.getFullYear() === end.getFullYear();
        if (compact) {
            if (sameMonth)
                return String(start.getDate()) + " – " + Qt.formatDate(end, "d MMM");
            if (sameYear)
                return Qt.formatDate(start, "d MMM") + " – " + Qt.formatDate(end, "d MMM");
            return Qt.formatDate(start, "d MMM yy") + " – " + Qt.formatDate(end, "d MMM yy");
        }
        if (sameMonth)
            return String(start.getDate()) + " – " + Qt.formatDate(end, "d MMMM yyyy");
        if (sameYear)
            return Qt.formatDate(start, "d MMMM") + " – " + Qt.formatDate(end, "d MMMM yyyy");
        return Qt.formatDate(start, "d MMMM yyyy") + " – " + Qt.formatDate(end, "d MMMM yyyy");
    }

    function ensureDataForView() {
        CalendarService.ensureRangeCovers(root.viewWeekStart);
        CalendarService.ensureRangeCovers(root.viewWeekEnd);
    }

    function playWeekTransition(direction) {
        weekAnim.stop();
        root.weekShiftX = direction * 44;
        root.weekOpacity = 0;
        weekAnim.start();
    }

    function goToWeek(date, direction = 0) {
        const target = root.rangeStartFor(date);
        const currentMs = root.viewWeekStart.getTime();
        const targetMs = target.getTime();
        root.followingCurrentWeek = H.sameDate(target, root.currentWeekStart);
        root.allDayExpanded = false;
        if (targetMs === currentMs) {
            root.playWeekTransition(0);
            return;
        }
        root.viewWeekStart = target;
        root.playWeekTransition(direction === 0 ? (targetMs > currentMs ? 1 : -1) : direction);
    }

    function shiftWeek(delta) {
        root.goToWeek(H.addDays(root.viewWeekStart, delta * root.visibleDayCount), delta >= 0 ? 1 : -1);
    }

    function goToday() {
        root.followingCurrentWeek = true;
        root.goToWeek(DateTime.clock.date, 0);
        root.scrollToCurrentTime();
    }

    function focusKeyboardDate(date) {
        const target = H.startOfDay(date);
        const beforeRange = target.getTime() < H.startOfDay(root.viewWeekStart).getTime();
        const afterRange = target.getTime() > H.startOfDay(root.viewWeekEnd).getTime();
        root.keyboardDate = target;
        root.keyboardNavigationActive = true;
        if (beforeRange || afterRange)
            root.goToWeek(target, afterRange ? 1 : -1);
    }

    function stepDay(delta) {
        const origin = H.startOfDay(root.keyboardDate ?? (root.viewingCurrentWeek ? DateTime.clock.date : root.viewWeekStart));
        const target = H.addDays(origin, delta);
        root.focusKeyboardDate(target);
    }

    function scrollKeyboardHours(delta) {
        const target = styledFlickable.contentY + delta * root.slotHeight;
        styledFlickable.contentY = Math.max(0, Math.min(target, styledFlickable.contentHeight - styledFlickable.height));
    }

    function handleKey(event) {
        if (event.key === Qt.Key_Control) {
            root.ctrlPressed = true;
            return false;
        }

        if (datePicker.opened) {
            if (event.key === Qt.Key_Escape) {
                datePicker.dismiss();
                return true;
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                datePicker.confirm();
                return true;
            }
            return false;
        }

        if (timePicker.opened) {
            if (event.key === Qt.Key_Escape) {
                timePicker.dismiss();
                return true;
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                timePicker.confirm();
                return true;
            }
            return false;
        }

        if (eventSidebar.open && typeof eventSidebar.handleKey === "function") {
            if (eventSidebar.handleKey(event))
                return true;
        }

        const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
        const shift = Boolean(event.modifiers & Qt.ShiftModifier);
        const origin = H.startOfDay(root.keyboardDate ?? (root.viewingCurrentWeek ? DateTime.clock.date : root.viewWeekStart));

        // 1. Shift week / range: PageUp/PageDown, or Shift+Left/Right (with or without Ctrl)
        if (event.key === Qt.Key_PageUp || (shift && event.key === Qt.Key_Left)) {
            root.shiftWeek(-1);
            return true;
        }
        if (event.key === Qt.Key_PageDown || (shift && event.key === Qt.Key_Right)) {
            root.shiftWeek(1);
            return true;
        }

        // 2. Today / Home
        if (event.key === Qt.Key_Home || (ctrl && event.key === Qt.Key_T)) {
            root.goToday();
            root.focusKeyboardDate(DateTime.clock.date);
            return true;
        }

        // 3. Ctrl-specific commands
        if (ctrl) {
            if (event.key === Qt.Key_G && !event.isAutoRepeat) {
                datePicker.purpose = "navigate";
                datePicker.open(root.viewWeekStart, Translation.tr("Go to range"));
                return true;
            }
            if (event.key === Qt.Key_B && !event.isAutoRepeat) {
                root.toggleDayRail();
                return true;
            }
            if (event.key === Qt.Key_S && !event.isAutoRepeat) {
                eventSidebar.showSources();
                return true;
            }
            if (event.key === Qt.Key_N && !event.isAutoRepeat) {
                root.startCreate(root.viewingCurrentWeek ? DateTime.clock.date : root.viewWeekStart);
                return true;
            }
            if (event.key === Qt.Key_A && !event.isAutoRepeat) {
                root.allDayExpanded = !root.allDayExpanded;
                return true;
            }
            if (event.key === Qt.Key_J && !event.isAutoRepeat && root.nextEventData) {
                let targetY = H.minutesToY(root.nextEventData.startMinutes, root.startHour, root.startMinute, root.pixelsPerMinute) - styledFlickable.height / 3;
                styledFlickable.contentY = Math.min(Math.max(0, targetY), Math.max(0, styledFlickable.contentHeight - styledFlickable.height));
                return true;
            }
        }

        // 4. Open / Activate Day (Enter / Ctrl+Enter / Space)
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!event.isAutoRepeat) {
                root.keyboardNavigationActive = true;
                root.toggleDay(origin);
                return true;
            }
        }

        // 5. Day Navigation with Arrow Keys (works both with and without Ctrl)
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            const delta = event.key === Qt.Key_Left ? -1 : 1;
            root.stepDay(delta);
            return true;
        }

        // 6. Timeline hours scrolling with Up/Down (works both with and without Ctrl)
        if (event.key === Qt.Key_Up) {
            root.scrollKeyboardHours(-1);
            return true;
        }
        if (event.key === Qt.Key_Down) {
            root.scrollKeyboardHours(1);
            return true;
        }

        return false;
    }

    function handleNavigationKey(event) {
        return root.handleKey(event);
    }

    function releaseKey(event) {
        if (event.key === Qt.Key_Control || !(event.modifiers & Qt.ControlModifier)) {
            root.ctrlPressed = false;
        }
        if (eventSidebar.open && typeof eventSidebar.releaseKey === "function") {
            eventSidebar.releaseKey(event);
        }
    }

    function handleEscape() {
        if (grid.busy) {
            grid.cancelGesture();
            return true;
        }
        if (datePicker.opened) {
            datePicker.dismiss();
            return true;
        }
        if (timePicker.opened) {
            timePicker.dismiss();
            return true;
        }
        if (eventSidebar.open && typeof eventSidebar.handleEscape === "function") {
            return eventSidebar.handleEscape();
        }
        if (root.keyboardNavigationActive) {
            root.keyboardNavigationActive = false;
            return true;
        }
        return false;
    }

    function toggleDayRail() {
        if (eventSidebar.open) {
            eventSidebar.close();
            return;
        }
        root.toggleDay(root.viewingCurrentWeek ? DateTime.clock.date : root.viewWeekStart);
    }

    function dayIndexForDate(date) {
        for (let index = 0; index < root.days.length; index++) {
            if (H.sameDate(root.days[index]?.sportsDate, date))
                return index;
        }
        return -1;
    }

    function commitTiming(event, start, end, kind) {
        if (!event?.uid || event.readOnly)
            return;
        const first = Timeline.gridDate(root.viewWeekStart, start);
        const last = Timeline.gridDate(root.viewWeekStart, end);
        if (last <= first || Math.abs(Timeline.gridMinute(first, root.viewWeekStart) - start) > 0.001
                || Math.abs(Timeline.gridMinute(last, root.viewWeekStart) - end) > 0.001) {
            root.mutationError = Translation.tr("This time range crosses an unavailable local time.");
            return;
        }
        const fields = {
            allDay: false,
            start: event.zoned ? first.toISOString() : Qt.formatDateTime(first, "yyyy-MM-ddTHH:mm:ss"),
            end: event.zoned ? last.toISOString() : Qt.formatDateTime(last, "yyyy-MM-ddTHH:mm:ss")
        };
        if (event.repeatSymbol) {
            fields._timingDelta = {
                start: Math.round(start - Timeline.gridMinute(event.startDate, root.viewWeekStart)),
                end: Math.round(end - Timeline.gridMinute(event.endDate, root.viewWeekStart))
            };
            eventSidebar.requestTimedMutation(event, fields, kind === "move" ? "move" : "resize");
            return;
        }
        root.dispatchFields(event, fields, "all");
    }

    function selectRange(day, start, end, existingDraft) {
        const date = root.days[day]?.date;
        if (!date || !CalendarService.canCreate)
            return;
        const base = day * Timeline.dayMinutes;
        grid.draft = { start: base + start, end: base + end };
        if (existingDraft && eventSidebar.mode === "create") {
            eventSidebar.setCreateSpan(date, start, end);
        } else {
            eventSidebar.sportsListOnly = false;
            eventSidebar.startCreateAt(date, start, end);
        }
    }

    function syncDraftFromEditor(date, startMinutes, endMinutes) {
        const day = root.dayIndexForDate(date);
        const base = day * Timeline.dayMinutes;
        grid.draft = day >= 0 && endMinutes > startMinutes
            ? { start: base + startMinutes, end: base + endMinutes } : null;
    }

    function requestWeekDelete(event) {
        if (!event?.uid || event.readOnly || event.optimistic)
            return;
        if (!event.repeatSymbol) {
            root.deleteEvent(event, "all");
            return;
        }
        eventSidebar.showEvent(event);
        eventSidebar.requestDelete();
    }

    function applySidebarPayload(payload) {
        if (!payload)
            return;
        const nextDay = new Date(payload.date.getFullYear(), payload.date.getMonth(), payload.date.getDate() + 1);
        const fields = {
            summary: payload.title, description: payload.description, location: payload.location,
            url: payload.url, status: payload.status, recurrence: payload.recurrence,
            alarms: payload.alarms, color: payload.color, categories: payload.categories, allDay: payload.allDay,
            start: payload.allDay ? Qt.formatDate(payload.date, "yyyy-MM-dd") : CalendarService.localIso(payload.date, payload.start),
            end: payload.allDay ? Qt.formatDate(nextDay, "yyyy-MM-dd") : CalendarService.localIso(payload.date, payload.end)
        };
        if (payload.editMode) {
            const original = payload.event;
            if (original && original.allDay === payload.allDay) {
                const originalStart = original.startDate.getHours() * 60 + original.startDate.getMinutes();
                const originalEnd = original.endDate.getHours() * 60 + original.endDate.getMinutes();
                const formEnd = originalEnd > originalStart ? originalEnd : Math.min(1440, originalStart + 60);
                if (H.sameDate(original.startDate, payload.date) && (payload.allDay
                        || (payload.start === H.minutesToKhalTimeStr(originalStart) && payload.end === H.minutesToKhalTimeStr(formEnd)))) {
                    delete fields.start;
                    delete fields.end;
                    delete fields.allDay;
                }
            }
            root.dispatchFields(original, fields, payload.scope ?? "all");
            return;
        }
        root.mutationError = "";
        fields.uid = CalendarService.newEventUid();
        CalendarService.createEventFields(payload.calendar, fields, reply => {
            if (reply?.ok && payload.modeIds?.length)
                StudyService.updateEvent("uid:" + fields.uid, { modeIds: payload.modeIds });
            if (!reply?.ok)
                root.mutationError = reply?.error || Translation.tr("Could not save the calendar change.");
        });
    }

    Connections {
        target: DateTime.clock
        function onDateChanged() {
            root.updateCurrentTimeLine();
            root.updateNextEvent();
        }
    }

    onClockDayKeyChanged: {
        if (root.followingCurrentWeek)
            root.viewWeekStart = root.currentWeekStart;
        root.requestedSportsRange = "";
        root.requestSportsRange();
    }
    Connections {
        target: CalendarService
        function onSnapshotRevisionChanged() {
            root.reconcile(CalendarService.snapshotRevision);
        }
        function onOccurrenceSnapshotFailed(revision, error) {
            root.reconcile(revision);
            root.mutationError = error;
        }
    }
    Connections {
        target: Config
        function onOptionsChanged() {
            const focus = root.followingCurrentWeek ? DateTime.clock.date : root.viewWeekStart;
            const nextStart = root.rangeStartFor(focus);
            if (!root.viewWeekStart || nextStart.getTime() !== root.viewWeekStart.getTime()) {
                root.viewWeekStart = nextStart;
                root.refreshVisibleRange();
            }
            root.updateNextEvent();
        }
    }

    onViewModeChanged: {
        if (!root.componentReady)
            return;
        const focus = root.followingCurrentWeek ? DateTime.clock.date : root.viewWeekStart;
        root.viewWeekStart = root.rangeStartFor(focus);
        root.allDayExpanded = false;
        grid.cancelGesture();
        root.clearGhostPreview();
        root.refreshVisibleRange();
    }

    function requestSportsRange() {
        if (!root.sportsEnabled || !root.initialLoadComplete)
            return;
        const fromDate = root.viewWeekStart;
        const toDate = root.viewWeekEnd;
        const range = Qt.formatDate(fromDate, "yyyy-MM-dd") + "|" + Qt.formatDate(toDate, "yyyy-MM-dd");
        if (range === root.requestedSportsRange)
            return;
        root.requestedSportsRange = range;
        SportsService.requestTimetableRange(fromDate, toDate);
    }

    function refreshVisibleRange() {
        root.requestedSportsRange = "";
        root.ensureDataForView();
        root.updateNextEvent();
        Qt.callLater(root.requestSportsRange);
    }

    onViewWeekStartChanged: {
        if (!root.componentReady)
            return;
        grid.cancelGesture();
        root.clearGhostPreview();
        root.refreshVisibleRange();
    }

    onInitialLoadCompleteChanged: {
        if (root.initialLoadComplete)
            root.requestSportsRange();
    }

    onSportsEnabledChanged: {
        if (root.sportsEnabled)
            root.requestSportsRange();
    }

    Component.onCompleted: {
        root.slotHeight = Persistent.calendarSlotHeight;
        root.componentReady = true;
        grid.cancelGesture();
        root.clearGhostPreview();
        root.ensureDataForView();
        root.updateCurrentTimeLine();
        root.updateNextEvent();
        root.maybeApplyInitialScroll();
    }

    ParallelAnimation {
        id: weekAnim

        NumberAnimation {
            target: root
            property: "weekShiftX"
            to: 0
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }

        NumberAnimation {
            target: root
            property: "weekOpacity"
            to: 1
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }

    ColumnLayout {
        id: timetablePane
        anchors.fill: parent
        anchors.rightMargin: railHost.width > 0 ? railHost.width + root.paneGap : 0
        spacing: root.paneGap

        RowLayout {
            id: navBar
            Layout.fillWidth: true
            Layout.preferredHeight: root.navBarHeight
            spacing: root.paneGap

            RippleButton {
                id: weekTitleButton
                Layout.fillWidth: true
                implicitHeight: 54
                buttonRadius: Appearance.rounding.normal
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colBackgroundActive: Appearance.colors.colLayer1Active
                Accessible.name: Translation.tr("Choose range")
                onClicked: {
                    datePicker.purpose = "navigate";
                    datePicker.open(root.viewWeekStart, Translation.tr("Go to range"));
                }

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 14
                    spacing: 8

                    ColumnLayout {
                        Layout.maximumWidth: parent.width - rangeArrow.implicitWidth - 8
                        spacing: 0

                        AnimatedStyledText {
                            Layout.fillWidth: true
                            text: root.weekRangeLabel(root.compactNav)
                            font.family: Appearance.font.family.title
                            font.pixelSize: root.compactNav ? Appearance.font.pixelSize.huge : Appearance.font.pixelSize.hugeass
                            font.weight: Font.Bold
                            font.variableAxes: Appearance.font.variableAxes.titleRounded ?? Appearance.font.variableAxes.title
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideRight
                            animateChange: !Appearance.reducedMotion
                            animationDistanceY: 8
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.viewingCurrentWeek
                            text: root.viewMode === "threeDay" ? Translation.tr("Next 3 days") : Translation.tr("This week")
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }

                    MaterialSymbol {
                        id: rangeArrow
                        text: "expand_more"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    Item { Layout.fillWidth: true }
                }

                StyledToolTip {
                    requireOverlay: false
                    extraVisibleCondition: weekTitleButton.hovered
                    text: Translation.tr("Choose range") + " (Ctrl+G)"
                }
            }

            RippleButton {
                id: todayButton
                implicitWidth: todayContent.implicitWidth + (root.compactNav ? 22 : 30)
                implicitHeight: 42
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colBackgroundActive: Appearance.colors.colSecondaryContainerActive
                Accessible.name: Translation.tr("Today")
                onClicked: root.goToday()

                contentItem: TaskShortcutContent {
                    id: todayContent
                    anchors.centerIn: parent
                    symbol: "today"
                    labelText: root.compactNav ? "" : Translation.tr("Today")
                    shortcut: "Ctrl\nT"
                    showHint: root.hintsVisible
                    iconSize: Appearance.font.pixelSize.larger
                    labelPixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSecondaryContainer
                }

                StyledToolTip {
                    requireOverlay: false
                    extraVisibleCondition: todayButton.hovered
                    text: Translation.tr("Today") + " (Ctrl+T)"
                }
            }

            Row {
                spacing: 2

                RippleButton {
                    id: prevRangeButton
                    readonly property string label: root.viewMode === "threeDay" ? Translation.tr("Previous 3 days") : Translation.tr("Previous week")
                    implicitWidth: 42
                    implicitHeight: 42
                    buttonRadius: Appearance.rounding.verysmall
                    topLeftRadius: Appearance.rounding.normal
                    bottomLeftRadius: Appearance.rounding.normal
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    Accessible.name: label
                    onClicked: root.shiftWeek(-1)

                    contentItem: TaskShortcutContent {
                        anchors.centerIn: parent
                        symbol: "chevron_left"
                        shortcut: "PgUp"
                        showHint: root.hintsVisible
                        iconSize: Appearance.font.pixelSize.huge
                        color: Appearance.colors.colOnLayer2
                    }

                    StyledToolTip {
                        requireOverlay: false
                        extraVisibleCondition: prevRangeButton.hovered
                        text: prevRangeButton.label + " (PgUp / Shift+Left)"
                    }
                }

                RippleButton {
                    id: nextRangeButton
                    readonly property string label: root.viewMode === "threeDay" ? Translation.tr("Next 3 days") : Translation.tr("Next week")
                    implicitWidth: 42
                    implicitHeight: 42
                    buttonRadius: Appearance.rounding.verysmall
                    topRightRadius: Appearance.rounding.normal
                    bottomRightRadius: Appearance.rounding.normal
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    Accessible.name: label
                    onClicked: root.shiftWeek(1)

                    contentItem: TaskShortcutContent {
                        anchors.centerIn: parent
                        symbol: "chevron_right"
                        shortcut: "PgDn"
                        showHint: root.hintsVisible
                        iconSize: Appearance.font.pixelSize.huge
                        color: Appearance.colors.colOnLayer2
                    }

                    StyledToolTip {
                        requireOverlay: false
                        extraVisibleCondition: nextRangeButton.hovered
                        text: nextRangeButton.label + " (PgDn / Shift+Right)"
                    }
                }
            }

            RippleButton {
                id: dayRailToggle
                readonly property string label: eventSidebar.open ? Translation.tr("Hide day details") : Translation.tr("Show day details")
                implicitWidth: 42
                implicitHeight: 42
                buttonRadius: Appearance.rounding.full
                toggled: eventSidebar.open
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                Accessible.name: label
                onClicked: root.toggleDayRail()

                contentItem: TaskShortcutContent {
                    anchors.centerIn: parent
                    symbol: "view_sidebar"
                    shortcut: "Ctrl\nB"
                    showHint: root.hintsVisible
                    iconSize: Appearance.font.pixelSize.larger
                    color: eventSidebar.open ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                }

                StyledToolTip {
                    requireOverlay: false
                    extraVisibleCondition: dayRailToggle.hovered
                    text: dayRailToggle.label + " (Ctrl+B)"
                }
            }

            RippleButton {
                id: calendarSourcesButton
                implicitWidth: 42
                implicitHeight: 42
                buttonRadius: Appearance.rounding.full
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundActive: Appearance.colors.colLayer2Active
                Accessible.name: Translation.tr("Calendar sources")
                onClicked: eventSidebar.showSources()

                contentItem: TaskShortcutContent {
                    anchors.centerIn: parent
                    symbol: "calendar_add_on"
                    shortcut: "Ctrl\nS"
                    showHint: root.hintsVisible
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledToolTip {
                    requireOverlay: false
                    extraVisibleCondition: calendarSourcesButton.hovered
                    text: Translation.tr("Calendar sources") + " (Ctrl+S)"
                }
            }
        }

        Rectangle {
            id: weekContent
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer1
            opacity: root.weekOpacity
            transform: Translate {
                x: root.weekShiftX
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 4
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    visible: root.mutationError !== ""
                    Layout.preferredHeight: visible ? mutationLayout.implicitHeight + 8 : 0
                    color: Appearance.colors.colErrorContainer
                    radius: Appearance.rounding.small

                    RowLayout {
                        id: mutationLayout
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: root.mutationError
                            color: Appearance.colors.colOnErrorContainer
                            wrapMode: Text.Wrap
                        }

                        RippleButton {
                            implicitWidth: 34
                            implicitHeight: 34
                            Accessible.name: Translation.tr("Dismiss")
                            colBackgroundHover: Appearance.colors.colErrorContainerHover
                            onClicked: root.mutationError = ""
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                color: Appearance.colors.colOnErrorContainer
                            }
                        }
                    }
                }

                TimetableHeader {
                    id: headerRow
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.headerHeight
                    headerHeight: root.headerHeight
                    dayHeaderHeight: root.dayHeaderHeight
                    itemSpacing: root.spacing
                    timeColumnWidth: root.timeColumnWidth
                    dayColumnWidth: root.dayColumnWidth
                    days: root.days
                    currentDayIndex: root.currentDayIndex
                    keyboardDate: root.keyboardDate
                    keyboardNavigationActive: root.keyboardNavigationActive
                    allDayChipHeight: root.allDayChipHeight
                    allDayChipSpacing: root.allDayChipSpacing
                    visibleAllDayRows: root.visibleAllDayRows
                    allDayExpanderHeight: root.allDayExpanderHeight
                    expanded: root.allDayExpanded
                    hasExpandableLane: root.hasExpandableAllDayLane
                    showShortcutHints: root.hintsVisible
                    onDayActivated: date => root.toggleDay(date)
                    onEventActivated: event => { if (!event.optimistic) eventSidebar.showEvent(event); }
                    onSportsDayActivated: date => root.toggleSportsDay(date)
                    onAllDayExpansionRequested: expanded => root.allDayExpanded = expanded
                }

                Item {
                    id: timelineViewport
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    StyledFlickable {
                        id: styledFlickable
                        anchors.fill: parent
                        clip: true
                        interactive: !grid.busy
                        contentWidth: width
                        contentHeight: root.contentHeight
                        topMargin: 20
                        bottomMargin: CalendarService.canCreate ? newEventButton.baseSize + root.paneGap * 3 : 20

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            acceptedModifiers: Qt.ControlModifier
                            enabled: !grid.busy
                            onWheel: event => {
                                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                                root.zoomWheelAccumulator += delta;
                                if (Math.abs(root.zoomWheelAccumulator) >= 60) {
                                    root.zoomSlotHeight(root.zoomWheelAccumulator > 0 ? 1 : -1, event.y);
                                    root.zoomWheelAccumulator = 0;
                                }
                                event.accepted = true;
                            }
                        }

                        TimetableGrid {
                            id: grid
                            width: styledFlickable.width
                            viewport: styledFlickable
                            days: root.days
                            gutter: root.timeColumnWidth
                            hourHeight: root.slotHeight
                            todayIndex: root.currentDayIndex
                            nowMinute: Math.max(0, root.currentTimeY / root.pixelsPerMinute)
                            clockLabel: DateTime.time
                            onEventActivated: event => {
                                if (event && !event.optimistic)
                                    eventSidebar.showEvent(event);
                            }
                            onEditRequested: event => eventSidebar.startEdit(event)
                            onDeleteRequested: event => root.requestWeekDelete(event)
                            onRangeSelected: (day, start, end, draft) => root.selectRange(day, start, end, draft)
                            onTimingSelected: (event, start, end, kind) => root.commitTiming(event, start, end, kind)
                        }
                    }

                    TimetableNextEventFAB {
                        nextEventData: root.nextEventData
                        contentY: styledFlickable.contentY
                        flickableHeight: styledFlickable.height
                        pixelsPerMinute: root.pixelsPerMinute
                        startHour: root.startHour
                        startMinute: root.startMinute
                        cornerInset: root.paneGap
                        showShortcutHints: root.hintsVisible
                        onScrollRequested: y => styledFlickable.contentY = Math.min(y, Math.max(0, styledFlickable.contentHeight - styledFlickable.height))
                    }

                    StyledRectangularShadow {
                        target: fabPlate
                        z: 4
                        visible: newEventButton.visible && !Appearance.shellTransparent
                    }

                    Rectangle {
                        id: fabPlate
                        anchors.fill: newEventButton
                        radius: newEventButton.buttonRadius
                        color: "transparent"
                    }

                    FloatingActionButton {
                        id: newEventButton
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: root.paneGap + 6
                        z: 5
                        width: implicitWidth
                        height: implicitHeight
                        visible: CalendarService.canCreate && !eventSidebar.open && !grid.busy
                        baseSize: root.compactNav ? 64 : 80
                        iconSize: root.compactNav ? 28 : 34
                        iconText: "add"
                        buttonText: Translation.tr("New event")
                        expanded: hovered && !Appearance.reducedMotion
                        animationsEnabled: !Appearance.reducedMotion
                        shortcut: "Ctrl\nN"
                        showShortcutHints: root.hintsVisible
                        Accessible.name: buttonText
                        onClicked: root.startCreate(root.viewingCurrentWeek ? DateTime.clock.date : root.viewWeekStart)

                        StyledToolTip {
                            requireOverlay: false
                            extraVisibleCondition: newEventButton.hovered && !newEventButton.expanded
                            text: newEventButton.buttonText + " (Ctrl+N)"
                        }
                    }
                }
            }

            CornerCutouts {
                anchors.fill: parent
                visible: !Appearance.shellTransparent && weekContent.radius > 0
                radius: weekContent.radius
                color: Appearance.m3colors.m3background
            }
        }
    }

    Item {
        id: railHost
        anchors {
            top: parent.top
            right: parent.right
            bottom: parent.bottom
        }
        width: eventSidebar.open ? root.eventRailWidth : 0
        clip: true
        z: 30

        Behavior on width {
            enabled: !Appearance.reducedMotion
            NumberAnimation {
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Appearance.animation.elementMoveFast.type
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
        }

        DeferredEventSidebar {
            id: eventSidebar
            anchors.fill: parent
            sportsListOnly: false
            showShortcutHints: root.hintsVisible
            onSaveRequested: payload => root.applySidebarPayload(payload)
            onCloseRequested: root.clearGhostPreview()
            onTaskCreateRequested: task => Todo.addItem(task)
            onTaskCompletionRequested: task => RemindersService.completeTask(task) || Todo.markDone(task)
            onDeleteRequested: (eventData, scope) => root.deleteEvent(eventData, scope)
            onEventFieldsMutationRequested: (eventData, fields, scope) => root.dispatchFields(eventData, fields, scope)
            onCreateSpanChanged: (date, startMinutes, endMinutes) => root.syncDraftFromEditor(date, startMinutes, endMinutes)
            onMoveRequested: (eventData, newDate, scope) => {
                if (!eventData || !newDate)
                    return;
                CalendarService.moveEvent(eventData, newDate, scope);
                root.viewWeekStart = root.rangeStartFor(newDate);
            }
            onTimePickerRequested: (which, startHour, startMinute) => {
                timePicker.target = which;
                timePicker.open(startHour, startMinute, which === "start" ? Translation.tr("Starts at") : Translation.tr("Ends at"));
            }
            onDatePickerRequested: (purpose, date) => {
                datePicker.purpose = purpose;
                datePicker.open(date, purpose === "reschedule" ? Translation.tr("Move event to") : Translation.tr("Event date"));
            }
        }
    }

    // Built by their host on the first request; see DeferredTimePicker /
    // DeferredDatePicker for why an unopened picker must not be constructed
    // with the page. Same stacking as before (z: 50 within this view).
    DeferredTimePicker {
        id: timePicker
        anchors.fill: parent
        z: 50
        showShortcutHints: root.hintsVisible
        onAccepted: (pickedHour, pickedMinute) => eventSidebar.applyPickedTime(timePicker.target, pickedHour, pickedMinute)
    }

    DeferredDatePicker {
        id: datePicker
        anchors.fill: parent
        z: 50
        showShortcutHints: root.hintsVisible
        onAccepted: pickedDate => {
            if (datePicker.purpose === "navigate") {
                root.goToWeek(pickedDate);
                return;
            }
            eventSidebar.applyPickedDate(datePicker.purpose, pickedDate);
        }
    }
}

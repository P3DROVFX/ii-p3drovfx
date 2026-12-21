import QtQuick
import QtTest
import qs.services
import qs.modules.common.functions

Item {
    id: probe

    required property var calendarWindow
    required property Item banner
    required property Item dismissControl
    property bool wide: false
    property int phase: -1
    property int ticks: 0
    property date day
    property string uid: ""
    property var week
    property var grid
    property var createButton
    property rect weekTableBounds

    TestEvent { id: pointer }

    function expect(value, message) {
        if (!value)
            throw new Error(message);
    }

    function find(item, predicate) {
        if (predicate(item))
            return item;
        for (const child of item.children ?? []) {
            const result = find(child, predicate);
            if (result)
                return result;
        }
        return null;
    }

    function at(dayIndex, minute) {
        return Qt.point(grid.gutter + (dayIndex + 0.5) * grid.columnWidth, minute * grid.minuteHeight);
    }

    function drag(from, to, button = Qt.LeftButton) {
        grid.viewport.contentY = from.y - 85;
        expect(pointer.mousePress(grid, from.x, from.y, button, Qt.NoModifier, 0), "Could not send a mouse press");
        expect(grid.busy, "The grid did not take the pointer at " + from);
        pointer.mouseMove(grid, to.x, to.y, 0, button, Qt.NoModifier);
        pointer.mouseRelease(grid, to.x, to.y, button, Qt.NoModifier, 0);
        expect(!grid.busy, "The pointer remained grabbed after release");
    }

    function stored(startHour, startMinute, endHour, endMinute) {
        return CalendarService.khalOccurrences.find(event => event.uid === uid
            && event.startDate.getHours() === startHour && event.startDate.getMinutes() === startMinute
            && event.endDate.getHours() === endHour && event.endDate.getMinutes() === endMinute);
    }

    function go(next) {
        ticks = 0;
        phase = next;
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            try {
                if (++probe.ticks > 70)
                    throw new Error("Timed out at phase " + probe.phase);
                switch (probe.phase) {
                case -1:
                    probe.calendarWindow.width = probe.wide ? 1720 : 960;
                    probe.calendarWindow.height = probe.wide ? 820 : 620;
                    probe.go(0);
                    break;
                case 0: {
                    if (!CalendarService.canCreate || !probe.calendarWindow.activeViewReady)
                        return;
                    probe.week = probe.calendarWindow.activeViewItem;
                    probe.grid = probe.find(probe.week, item => typeof item.columnAt === "function");
                    probe.expect(probe.grid && probe.grid.days.length === 7, "Weekly grid does not have seven columns");
                    probe.expect(Math.abs(probe.grid.gutter + 7 * probe.grid.columnWidth - probe.grid.width) < 1, "Week columns do not fill the viewport");
                    const schedule = probe.find(probe.week, item => item.radius > 0 && item.children.some(child =>
                        child.children.some(control => typeof control.allDayExpansionRequested === "function")));
                    probe.expect(schedule && schedule.radius >= 12, "The grid has no rounded outer pane");
                    probe.expect(!schedule.layer.enabled && !schedule.layer.effect,
                        "The grid must render directly in both opaque and translucent modes");
                    probe.expect(!probe.wide || schedule.color.a < 1, "The dark timeline ignored the shell transparency");
                    probe.expect(probe.grid.weekendTint.a <= 0.05 && probe.grid.todayTint.a <= 0.08,
                        "Day emphasis overwhelmed the underlying surface");
                    const viewport = probe.grid.viewport.parent;
                    const frameOrigin = viewport.mapToItem(probe.calendarWindow.contentItem, 0, 0);
                    probe.weekTableBounds = Qt.rect(frameOrigin.x, frameOrigin.y, viewport.width, viewport.height);
                    const inset = viewport.mapToItem(probe.week, 0, 0);
                    probe.expect(Math.abs(inset.x) < 1 && Math.abs(probe.week.width - viewport.width) < 1
                        && Math.abs(probe.week.height - (inset.y + viewport.height)) < 1,
                        "The weekly grid adds a second inset inside its page");
                    probe.createButton = probe.find(viewport, item => item.iconText === "add" && item.baseSize >= 64);
                    const fab = probe.createButton;
                    probe.expect(fab?.visible && viewport.width - (fab.x + fab.width) >= 14
                        && viewport.height - (fab.y + fab.height) >= 14, "New Event needs an inset anchor in the bottom-right");
                    const header = probe.find(probe.week, item => typeof item.allDayExpansionRequested === "function");
                    probe.expect(header && header.height === header.dayHeaderHeight && header.height <= 44
                        && Math.abs(header.width - probe.grid.width) < 1,
                        "The empty all-day lane occupies space or the header is misaligned");
                    const weekNumber = probe.find(header, item => item.objectName === "calendarWeekNumber");
                    const weekNumberOrigin = weekNumber.mapToItem(schedule, 0, 0);
                    probe.expect(weekNumberOrigin.x >= 8 && Math.abs(weekNumberOrigin.x - weekNumberOrigin.y) < 1,
                        "The week number chip is flush against the rounded corner");
                    const dayButtons = [].concat(...header.children.map(day =>
                        day.children.filter(item => item.isToday !== undefined)));
                    const lastDay = dayButtons[dayButtons.length - 1];
                    const lastDayEdge = lastDay.mapToItem(schedule, lastDay.width, 0);
                    probe.expect(Math.abs((schedule.width - lastDayEdge.x) - weekNumberOrigin.x) < 1
                        && Math.abs(lastDayEdge.y - weekNumberOrigin.y) < 1,
                        "The two header corners do not have matching insets");
                    probe.expect(probe.calendarWindow.compatibleMode("day") === "threeDay", "Legacy day mode did not map to three days");
                    probe.day = probe.week.days[1].date;
                    CalendarService.googleAuthRequired = true;
                    probe.go(1);
                    break;
                }
                case 1: {
                    probe.expect(probe.banner.visible, "Google auth banner did not open");
                    const content = probe.calendarWindow.contentItem;
                    const viewport = probe.grid.viewport;
                    const viewportY = viewport.mapToItem(content, 0, 0).y;
                    const bannerBottom = probe.banner.mapToItem(content, 0, probe.banner.height).y;
                    probe.expect(viewport.visible && viewport.height > 200 && viewportY > bannerBottom,
                        "The banner obscured the timeline or left no space for the grid");
                    pointer.mouseClick(probe.dismissControl, probe.dismissControl.width / 2, probe.dismissControl.height / 2,
                        Qt.LeftButton, Qt.NoModifier, 0);
                    probe.go(2);
                    break;
                }
                case 2: {
                    probe.expect(!probe.banner.visible && probe.calendarWindow.authBannerDismissed, "Dismiss did not close the Google banner");
                    probe.drag(probe.at(1, 540), probe.at(1, 600));
                    probe.expect(probe.week.eventPopupVisible && probe.grid.draft?.end - probe.grid.draft?.start === 60,
                        "Drag-to-create did not open a 60-minute draft");
                    probe.go(11);
                    break;
                }
                case 11: {
                    const editor = probe.find(probe.week, item => typeof item.submit === "function" && item.formStartMinutes !== undefined);
                    probe.expect(editor && editor.formStartMinutes === 540 && editor.formEndMinutes === 600, "The editor lost the selected range");
                    const draft = probe.find(probe.grid, item => item.draft === true && item.ink !== undefined);
                    probe.expect(draft && draft.border.width === 0 && draft.radius >= 10
                        && ColorUtils.contrastRatio(draft.ink, draft.color) >= 4.5, "The draft is outlined or has poor contrast");
                    const rail = probe.find(probe.week, item => typeof item.ensure === "function" && typeof item.showSources === "function").parent;
                    const pane = probe.find(probe.week, item => item.radius > 0 && item.children.some(child =>
                        child.children.some(control => typeof control.allDayExpansionRequested === "function")));
                    const railPosition = rail.mapToItem(probe.week, 0, 0);
                    const panePosition = pane.mapToItem(probe.week, 0, 0);
                    probe.expect(Math.abs(railPosition.y) < 1
                        && Math.abs(panePosition.y + pane.height - railPosition.y - rail.height) < 1
                        && Math.abs(railPosition.x - panePosition.x - pane.width - probe.week.paneGap) < 1,
                        "The rail does not share the timeline baseline and spacing");
                    editor.formTitle = "Sandbox event";
                    editor.submit();
                    probe.expect(!probe.week.eventPopupVisible, "The editor did not close after save");
                    probe.go(3);
                    break;
                }
                case 3: {
                    const event = CalendarService.khalOccurrences.find(item => item.content === "Sandbox event");
                    if (!event)
                        return;
                    probe.uid = event.uid;
                    const card = probe.find(probe.grid, item => item.eventData?.uid === probe.uid && item.ink !== undefined);
                    probe.expect(card && card.width < probe.grid.columnWidth && card.topLeftRadius === card.topRightRadius
                        && card.bottomLeftRadius === card.bottomRightRadius && card.topLeftRadius === card.bottomLeftRadius,
                        "The event card has irregular corners or no horizontal spacing");
                    const nextCard = probe.grid.cardRange(card.endMinute, card.endMinute + 60);
                    probe.expect(nextCard.y - card.y - card.height >= 5, "Consecutive events need a visible vertical gap");
                    probe.expect(ColorUtils.contrastRatio(card.ink, card.color) >= 4.5
                        && ColorUtils.contrastRatio(card.mutedInk, card.color) >= 4.5, "The event text is below AA contrast");
                    probe.drag(probe.at(1, 570), probe.at(2, 585));
                    probe.go(4);
                    break;
                }
                case 4: {
                    const event = probe.stored(9, 15, 10, 15);
                    if (!event || Object.keys(probe.week.pendingEdits).length)
                        return;
                    probe.expect(event.startDate.getDate() !== probe.day.getDate(), "Move did not cross to the adjacent column");
                    probe.drag(probe.at(2, 613), probe.at(2, 643));
                    probe.go(5);
                    break;
                }
                case 5:
                    if (!probe.stored(9, 15, 10, 45) || Object.keys(probe.week.pendingEdits).length)
                        return;
                    probe.drag(probe.at(2, 557), probe.at(2, 542));
                    probe.go(6);
                    break;
                case 6: {
                    const event = probe.stored(9, 0, 10, 45);
                    if (!event || Object.keys(probe.week.pendingEdits).length)
                        return;
                    probe.grid.viewport.contentY = probe.at(2, 570).y - 90;
                    pointer.mouseClick(probe.grid, probe.at(2, 570).x, probe.at(2, 570).y, Qt.RightButton, Qt.NoModifier, 0);
                    probe.go(7);
                    break;
                }
                case 7: {
                    const menu = probe.find(probe.grid.viewport.parent, item => typeof item.openAtPoint === "function");
                    probe.expect(menu && menu.opened && menu.groups.length === 2, "Right click did not open the grouped M3E menu");
                    const remove = probe.find(menu, item => item.modelData?.danger === true && item.implicitHeight === 40);
                    probe.expect(remove && remove.enabled, "Delete menu action was unavailable for a writable event");
                    pointer.mouseClick(remove, remove.width / 2, remove.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                    probe.go(8);
                    break;
                }
                case 8:
                    if (CalendarService.khalOccurrences.some(event => event.uid === probe.uid))
                        return;
                    {
                        const point = probe.at(1, 1380);
                        probe.grid.viewport.contentY = probe.grid.viewport.contentHeight - probe.grid.viewport.height;
                        pointer.mouseClick(probe.grid, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 0);
                        probe.expect(probe.grid.draft?.end === 2880, "Click-to-create did not end at midnight");
                        probe.expect(probe.week.handleEscape(), "Escape did not close the draft");
                        probe.expect(!probe.grid.draft && !probe.week.eventPopupVisible, "Escape left a draft selected");
                        const fab = probe.createButton;
                        pointer.mouseClick(fab, fab.width / 2, fab.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                        probe.expect(probe.week.eventPopupVisible && !fab.visible, "New Event did not open the editor or clear its corner");
                        probe.expect(probe.week.handleEscape(), "Escape did not close the FAB editor");
                    }
                    CalendarService.createEventFields("sandbox", {
                        summary: "Sandbox all-day", allDay: true,
                        start: CalendarService.dayKey(probe.day),
                        end: CalendarService.dayKey(new Date(probe.day.getFullYear(), probe.day.getMonth(), probe.day.getDate() + 1))
                    });
                    probe.go(12);
                    break;
                case 12: {
                    if (!CalendarService.khalOccurrences.some(event => event.content === "Sandbox all-day"))
                        return;
                    const header = probe.find(probe.week, item => typeof item.allDayExpansionRequested === "function");
                    probe.expect(header.visibleAllDayRows === 1 && header.height > header.dayHeaderHeight,
                        "The all-day lane did not open for the saved event");
                    probe.calendarWindow.setMode("threeDay");
                    probe.go(9);
                    break;
                }
                case 9:
                    if (probe.calendarWindow.activeMode !== "threeDay")
                        return;
                    probe.expect(probe.grid.days.length === 3, "Three-day mode did not resize the grid");
                    probe.expect(Math.abs(probe.grid.gutter + 3 * probe.grid.columnWidth - probe.grid.width) < 1, "Three-day columns do not fill the viewport");
                    probe.calendarWindow.setMode("month");
                    probe.go(10);
                    break;
                case 10: {
                    if (!probe.calendarWindow.activeViewReady || probe.calendarWindow.activeMode !== "month")
                        return;
                    const month = probe.calendarWindow.activeViewItem;
                    const origin = month.mapToItem(probe.calendarWindow.contentItem, 0, 0);
                    const week = probe.weekTableBounds;
                    probe.expect(Math.abs(week.x - origin.x) < 1
                        && Math.abs(week.width - month.width) < 1
                        && Math.abs(week.y + week.height - origin.y - month.height) < 1,
                        "The weekly table and month page insets do not match");
                    probe.go(13);
                    break;
                }
                case 13:
                case 14:
                case 15: {
                    const month = probe.calendarWindow.activeViewItem;
                    const cell = probe.find(month, item => item.compactChips !== undefined);
                    probe.expect(cell, "No month cell to verify density");
                    const icon = ["density_large", "density_medium", "scatter_plot"][probe.phase - 13];
                    const mode = ["comfortable", "compact", "dots"][probe.phase - 13];
                    const tab = probe.find(month, item => item.materialSymbol === icon);
                    probe.expect(tab && tab.visible, "Missing density tab " + mode);
                    pointer.mouseClick(tab, tab.width / 2, tab.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                    probe.expect(month.densityMode === mode && cell.densityMode === mode, "Density click failed for " + mode);
                    probe.go(probe.phase + 1);
                    break;
                }
                case 16: {
                    const month = probe.calendarWindow.activeViewItem;
                    const recurring = month.collapseRecurring;
                    const upcoming = month.showUpcoming;
                    for (const key of [Qt.Key_C, Qt.Key_R, Qt.Key_U])
                        probe.calendarWindow.handleKey({ key, modifiers: Qt.ControlModifier, isAutoRepeat: false });
                    probe.calendarWindow.releaseKey({ key: Qt.Key_Control, modifiers: Qt.NoModifier });
                    probe.expect(month.densityMode === "comfortable" && month.collapseRecurring !== recurring
                        && month.showUpcoming !== upcoming, "Month shortcuts did not update the view");
                    probe.go(17);
                    break;
                }
                case 17:
                case 18: {
                    const target = probe.phase === 17 ? "dashboard" : "calendar";
                    const icon = target === "dashboard" ? "space_dashboard" : "calendar_month";
                    const tabs = probe.find(probe.calendarWindow.contentItem, item => typeof item.sectionRequested === "function");
                    const tab = probe.find(tabs, item => item.materialSymbol === icon);
                    pointer.mouseClick(tab, tab.width / 2, tab.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                    probe.expect(probe.calendarWindow.section === target && tab.current, "Section switch failed for " + target);
                    probe.go(probe.phase + 1);
                    break;
                }
                case 19: {
                    console.info("CALENDAR SANDBOX PASS · banner, matching header corners and week/month insets, rail alignment, card spacing and contrast, compact and all-day headers, tonal draft, move, both resize edges, grouped menu deletion, three-day, month density, shortcuts and section tabs");
                    Qt.quit();
                    break;
                }
                }
            } catch (error) {
                console.error("CALENDAR SANDBOX FAIL · " + error.message + " at phase " + probe.phase + " " + error.stack);
                Qt.quit();
            }
        }
    }
}

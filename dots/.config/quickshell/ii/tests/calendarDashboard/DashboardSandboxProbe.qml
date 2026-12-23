import QtQuick
import Quickshell
import qs.services

/**
 * Drives the Dashboard offscreen: visits each step, grabs the window into
 * $II_DASH_SHOTS/<step>.png and prints DASHBOARD SANDBOX PASS at the end.
 * Steps come from $II_DASH_STEPS: "overview,tasks,tasks:list,habits,space:<id>,sheet:task,…".
 */
Item {
    id: probe

    property var calendarWindow
    property Item target
    readonly property string shots: Quickshell.env("II_DASH_SHOTS") ?? ""
    readonly property var steps: String(Quickshell.env("II_DASH_STEPS") || "overview").split(",")
    property int stepIndex: -1

    Component.onCompleted: {
        const [w, h] = String(Quickshell.env("II_DASH_SIZE") || "1540x770").split("x").map(Number);
        probe.calendarWindow.width = w;
        probe.calendarWindow.height = h;
    }

    function host() {
        return probe.calendarWindow.hostOf(probe.calendarWindow.section) ?? probe.calendarWindow.dashboardHost;
    }

    function find(item, test) {
        if (test(item))
            return item;
        for (const child of item.children) {
            const hit = probe.find(child, test);
            if (hit)
                return hit;
        }
        return null;
    }

    function apply(step) {
        const h = probe.host();
        const [kind, arg] = step.split(":");
        if (kind === "night" || kind === "marked") {
            // night: the timeline at 22:00; marked: today's first special date in the sidebar;
            // marked:next: one on another day, whose day list is then built out of sight.
            probe.calendarWindow.setSection("calendar");
            const grid = probe.find(probe.target, item => typeof item.nightBands === "function");
            const sidebar = probe.find(probe.target, item => typeof item.showEvent === "function" && typeof item.showDay === "function");
            if (kind === "night")
                grid.viewport.contentY = grid.viewport.contentHeight - grid.viewport.height;
            else if (arg === "day")
                sidebar.showDay(new Date());
            else if (arg === "next")
                sidebar.showEvent(BirthdaysService.birthdaysForDate(SpecialDates.upcoming(new Date()).find(item => item.days > 0).date)[0]);
            else
                sidebar.showEvent(BirthdaysService.birthdaysForDate(new Date())[0]);
            return;
        }
        if (kind === "savedate") {
            // Through the real sheet: a contact's birthday, saved, listed, removed and undone.
            probe.calendarWindow.openDashboardTarget("dates", {});
            const h2 = probe.host();
            h2.openSheet("date", { mode: "new", kind: "birthday", contactId: "2" });
            const sheet = probe.find(probe.target, item => typeof item.linkContact === "function");
            sheet.setDate("1990-02-29");
            const before = SpecialDates.dates.length;
            const invalid = sheet.dateKey;
            sheet.setDate("1992-02-29");
            sheet.toggleRemind(7);
            sheet.save();
            const saved = SpecialDates.dates.find(entry => entry.contactId === "2");
            console.warn("SAVEDATE", invalid === "" || invalid !== "1990-02-29", SpecialDates.dates.length - before, JSON.stringify(saved),
                JSON.stringify(SpecialDates.eventsOn(new Date(2027, 1, 28), false).map(event => event.content)));
            SpecialDates.remove(saved.id);
            console.warn("REMOVED", SpecialDates.dates.length - before);
            return;
        }
        if (kind === "calendar") {
            probe.calendarWindow.setSection("calendar");
            return;
        }
        if (kind === "dates" || kind === "wellbeing") {
            probe.calendarWindow.openDashboardTarget(kind, arg ? { dateId: arg } : {});
            return;
        }
        if (step.startsWith("sheet:date")) {
            const id = arg.split("|")[1];
            probe.calendarWindow.openDashboardTarget("dates", id ? { dateId: id, editDate: true } : { newDay: Qt.formatDate(new Date(), "yyyy-MM-dd") });
            return;
        }
        if (kind !== "key" && kind !== "resize" && kind !== "close")
            probe.calendarWindow.setSection("dashboard");
        if (!h)
            return;
        if (kind === "sheet") {
            // sheet:<kind>[|<id>] — an id opens it in edit mode.
            const parts = arg.split("|");
            h.openSheet(parts[0], parts[1] ? { mode: "edit", [parts[0] + "Id"]: parts[1] } : { mode: "new" });
        } else if (kind === "link") {
            // link:<taskId>[|query]
            const parts = arg.split("|");
            h.openLinkPicker({ source: { type: "task", id: parts[0] }, sourceTitle: h.dash.task(parts[0])?.content ?? "", query: parts[1] ?? "" });
        } else if (kind === "task") {
            h.openTask(arg);
        } else if (kind === "key") {
            // key:<name> with modifiers in II_DASH_KEY_MODS; only for handlers.
            h.handleKey({ key: Qt["Key_" + arg], modifiers: Qt.NoModifier, isAutoRepeat: false, accepted: false });
        } else if (kind === "close") {
            h.closeSheet();
        } else if (kind === "search") {
            h.search(arg ?? "");
        } else if (kind === "resize") {
            const [w, hgt] = arg.split("x").map(Number);
            probe.calendarWindow.width = w;
            probe.calendarWindow.height = hgt;
        } else if (kind === "tasks" && arg) {
            h.nav.reset("tasks", { view: arg });
        } else if (kind === "space") {
            h.nav.reset("space", { spaceId: arg ?? "" });
        } else {
            h.closeSheet();
            h.nav.reset(kind, {});
        }
    }

    function advance() {
        probe.stepIndex++;
        if (probe.stepIndex >= probe.steps.length) {
            finish.start();
            return;
        }
        probe.apply(probe.steps[probe.stepIndex]);
        stepTimer.restart();
    }

    // Grab the step that just settled, then move to the next one.
    Timer {
        id: stepTimer
        interval: 1800
        running: true
        onTriggered: {
            if (probe.stepIndex < 0 || probe.shots.length === 0) {
                probe.advance();
                return;
            }
            const name = String(probe.stepIndex).padStart(2, "0") + "-" + probe.steps[probe.stepIndex].replace(/[:/]/g, "_");
            probe.target.grabToImage(result => {
                result.saveToFile(probe.shots + "/" + name + ".png");
                probe.advance();
            });
        }
    }

    Timer {
        id: finish
        interval: 600
        onTriggered: {
            console.warn("DASHBOARD SANDBOX PASS");
            Qt.quit();
        }
    }
}

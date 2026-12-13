import QtQuick
import Quickshell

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
        return probe.calendarWindow.dashboardHost;
    }

    function apply(step) {
        const h = probe.host();
        const [kind, arg] = step.split(":");
        if (kind === "calendar") {
            probe.calendarWindow.setSection("calendar");
            return;
        }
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

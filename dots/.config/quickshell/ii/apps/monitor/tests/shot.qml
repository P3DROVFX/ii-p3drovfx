//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Pictures of the app for comparing with the prototype. Run it through shots.py.
// MON_SHOTS is a JSON list; each one has out, page, dev, case, sheet, sel, sort, tab, width, height,
// query, open, tree, and to + after for a moment of the switch to another device.
// (No braces up here: Quickshell stops looking for imports at the first one.)
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.monitor

ShellRoot {
    id: test
    readonly property var shots: JSON.parse(Quickshell.env("MON_SHOTS"))
    property int at: 0
    property var window

    Component.onCompleted: {
        const c = Qt.createComponent("monitor.qml");
        if (c.status !== Component.Ready) {
            console.error("SHOT-ERROR " + c.errorString());
            Qt.quit();
            return;
        }
        test.window = c.createObject(test);
        begin.start();
    }
    Timer { // the first shot picks a device: wait until the devices are known
        id: begin
        interval: 50
        repeat: true
        onTriggered: {
            if (!MonitorData.machine)
                return;
            stop();
            test.next();
        }
    }
    function next(): void {
        const s = test.shots[test.at];
        if (!s) {
            Qt.quit();
            return;
        }
        test.window.width = s.width || MonitorStyle.windowWidth;
        test.window.height = s.height || MonitorStyle.windowHeight;
        if (s.page)
            MonitorStore.go(s.page);
        MonitorStore.notice = null;
        const parts = MonitorDevices.list(s.page);
        if (parts[s.dev || 0])
            MonitorStore.choose(parts[s.dev || 0]);
        MonitorStore.showAll = s.case === "all";
        MonitorProcesses.sort = s.sort || "cpu";
        MonitorStore.tab = s.tab || "services";
        MonitorStore.range = s.range || "1m";
        if (s.sheet)
            MonitorStore.sheet = s.sheet;
        if (s.sel)
            MonitorStore.selected = s.sel;
        if (s.recent)
            MonitorStore.settings.recent = s.recent;
        if (s.filter)
            MonitorProcesses.filter = s.filter;
        MonitorProcesses.open = s.open ?? [];
        MonitorStore.settings.tree = s.tree ?? false;
        MonitorProcesses.query = s.query ?? "";
        MonitorProcesses.refresh();
        if (s.case === "gone")
            MonitorStore.say("Pendrive removido");
        if (s.case === "snack")
            MonitorStore.say("Pendrive conectado", "Ver", () => {});
        take.interval = s.wait || 1300;
        if (s.to === undefined)
            take.start();
        else // a picture `after` ms into the switch to the device `to`
            hop.start();
    }
    Timer {
        id: hop
        interval: 1300
        onTriggered: {
            const s = test.shots[test.at];
            MonitorStore.choose(MonitorDevices.list(s.page)[s.to]);
            take.interval = s.after;
            take.start();
        }
    }
    Timer {
        id: take
        onTriggered: test.window.contentItem.children[0].grabToImage(r => {
            r.saveToFile(test.shots[test.at].out);
            console.warn("SHOT " + test.shots[test.at].out);
            test.at++;
            test.next();
        })
    }
}

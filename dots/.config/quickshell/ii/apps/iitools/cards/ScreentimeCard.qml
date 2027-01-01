import QtQuick
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The phone's screen time today and over the week, from the day files the shell keeps of it.
Item {
    id: root
    property int columns: 2
    property int rows: 2
    property var days: [] // seven totals in seconds, today last
    property var leaders: []
    readonly property real most: Math.max(1, ...root.days)
    readonly property int today: root.days[6] ?? 0

    Process {
        id: read
        // Seven small files at once: day, then its JSON on one line.
        command: ["sh", "-c", 'cd "$1" 2>/dev/null || exit 0; shift; for d; do printf "%s\\t" "$d"; [ -f "$d.json" ] && tr -d "\\n" < "$d.json"; echo; done', "sh", `${FileUtils.trimFileProtocol(Directories.state)}/user/iilink/phone_usage`, ...root.dates]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").filter(Boolean).map(l => {
                    try {
                        return JSON.parse(l.slice(l.indexOf("\t") + 1) || "{}").apps ?? [];
                    } catch (e) {
                        return [];
                    }
                });
                const sum = app => (app.h ?? []).reduce((a, b) => a + b, 0);
                root.days = lines.map(apps => apps.reduce((n, app) => n + sum(app), 0));
                root.leaders = (lines[6] ?? []).map(app => ({ name: app.name || app.pkg, seconds: sum(app) })).sort((a, b) => b.seconds - a.seconds).slice(0, 2);
            }
        }
    }
    readonly property var dates: [6, 5, 4, 3, 2, 1, 0].map(back => {
        const d = new Date();
        d.setDate(d.getDate() - back);
        return Qt.formatDate(d, "yyyy-MM-dd");
    })

    CardNote {
        anchors.fill: parent
        visible: root.days.length === 7 && root.days.every(d => d === 0)
        icon: "timelapse"
        text: Translation.tr("The phone has not sent its screen time yet.")
    }
    Item {
        anchors.fill: parent
        anchors.margins: 16
        visible: root.days.some(d => d > 0)
        MText { id: head; text: Translation.tr("SCREEN TIME TODAY"); size: 12; leading: 16; axes: MonitorStyle.axesStrong; color: MonitorStyle.sub }
        MText { id: total; anchors.bottom: week.bottom; text: ToolsFormat.seconds(root.today); size: parent.width < 270 ? 34 : 44; leading: size * 0.92; axes: MonitorStyle.axesDigits }
        Row {
            id: week
            anchors { left: total.right; leftMargin: 12; right: parent.right; top: head.bottom; topMargin: 8; bottom: list.top; bottomMargin: list.visible ? 10 : 0 }
            spacing: 4
            Repeater {
                model: root.days
                Item {
                    required property real modelData
                    required property int index
                    width: Math.max(8, (week.width - 24) / 7)
                    height: week.height
                    Rectangle {
                        anchors { bottom: letter.top; bottomMargin: 4; horizontalCenter: parent.horizontalCenter }
                        width: Math.min(22, parent.width)
                        height: Math.max(6, (parent.height - 20) * parent.modelData / root.most)
                        radius: Math.min(8, width / 2)
                        color: parent.index === 6 ? MonitorStyle.p : MonitorStyle.sc
                    }
                    MText { id: letter; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } text: Qt.locale(Translation.languageCode).dayName(new Date(root.dates[parent.index] + "T12:00").getDay(), Locale.NarrowFormat); size: 12; leading: 16; color: MonitorStyle.sub }
                }
            }
        }
        Column {
            id: list
            visible: root.rows >= 3
            anchors.bottom: parent.bottom
            width: parent.width
            height: visible ? implicitHeight : 0
            spacing: 3
            Repeater {
                model: list.visible ? root.leaders : []
                Rectangle {
                    required property var modelData
                    width: list.width
                    height: 35
                    radius: 10
                    color: MonitorStyle.alpha(MonitorStyle.tx, 0.1)
                    MText { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 110; text: parent.modelData.name; size: 14; tabular: false; axes: MonitorStyle.axesStrong }
                    MText { anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } text: ToolsFormat.seconds(parent.modelData.seconds); size: 13; color: MonitorStyle.sub }
                }
            }
        }
    }
}

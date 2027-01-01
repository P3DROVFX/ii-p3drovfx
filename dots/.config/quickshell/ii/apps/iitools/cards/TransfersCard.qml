import QtQuick
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// Files between the PC and the phone: what is on its way, what waits, and the last ones.
Item {
    id: root
    property int columns: 2
    property int rows: 3
    readonly property int lines: Math.max(1, Math.floor((root.height - list.y - 16 + 4) / (54 + 4)))
    readonly property var items: PhoneLink.transfers.items.slice(0, root.lines * (root.columns === 4 ? 2 : 1))
    Follow { topics: ["transfers"] }

    readonly property var words: ({
        queued: Translation.tr("Waiting"), sent: Translation.tr("Finishing…"), failed: Translation.tr("Failed"), cancelled: Translation.tr("Cancelled")
    })
    readonly property var reasons: ({
        too_large: Translation.tr("No room for it on the phone"), disabled: Translation.tr("The phone does not take files: see its settings"), write: Translation.tr("The phone could not save it")
    })
    function line(t: var, row: Item): string {
        if (t.state === "running") {
            // The bar says how much; a narrow card has no room for it twice.
            const amount = t.size <= 0 ? "" : row.width < 340 ? `${Math.floor(t.done / t.size * 100)}%` : `${ToolsFormat.size(t.done)} / ${ToolsFormat.size(t.size)}`;
            return [amount, t.speed > 0 ? ToolsFormat.rate(t.speed) : ""].filter(Boolean).join(" · ") || Translation.tr("Starting…");
        }
        if (t.state === "done")
            return [t.dir === "out" ? Translation.tr("Sent") : Translation.tr("Received"), t.size > 0 ? ToolsFormat.size(t.size) : "", ToolsFormat.ago(t.at)].filter(Boolean).join(" · ");
        return t.state === "failed" && root.reasons[t.why] ? root.reasons[t.why] : root.words[t.state] ?? "";
    }

    CardTitle {
        id: title
        x: 16
        y: 14
        width: root.width - 32
        text: PhoneLink.transfers.open > 0 ? Translation.tr("Transfers · %1").arg(PhoneLink.transfers.open) : Translation.tr("Transfers")
        RoundButton {
            visible: PhoneLink.transfers.items.length > PhoneLink.transfers.open
            size: 36
            quiet: true
            icon: "clear_all"
            text: Translation.tr("Clear the finished ones")
            onClicked: PhoneLink.ask("transfers.clear")
        }
        RoundButton { size: 36; quiet: true; icon: "upload_file"; text: Translation.tr("Send a file to the phone"); onClicked: PhoneLink.ask("device.pickFile") }
    }
    CardNote {
        opacity: root.items.length === 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
        anchors { fill: parent; topMargin: 48; margins: 12 }
        icon: "swap_vert"
        text: PhoneLink.device.isIi ? Translation.tr("Drop files on this window to send them. What the phone sends shows here too.") : Translation.tr("Transfers show here when the phone uses the ii tools app.")
    }
    Grid {
        id: list
        x: 16
        y: title.y + title.height + 8
        width: root.width - 32
        columns: root.columns === 4 ? 2 : 1
        spacing: 4
        readonly property int lined: Math.ceil(root.items.length / columns)
        add: Transition {
            enabled: !MonitorStyle.still
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: MonitorStyle.fast }
            NumberAnimation { property: "scale"; from: 0.9; to: 1; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.bounce }
        }
        move: Transition {
            enabled: !MonitorStyle.still
            NumberAnimation { properties: "x,y"; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.bounce }
            // A file that came in and was moved at once would stay half there.
            NumberAnimation { properties: "opacity,scale"; to: 1; duration: MonitorStyle.fast }
        }
        Repeater {
            model: ScriptModel { values: root.items; objectProp: "key" }
            DynCard {
                id: row
                required property var modelData
                required property int index
                readonly property var t: row.modelData
                readonly property bool open: ["queued", "running", "sent"].includes(t.state)
                readonly property bool bad: t.state === "failed"
                readonly property bool mine: t.dir === "in" && t.state === "done"
                readonly property int at: Math.floor(index / list.columns)
                readonly property bool first: index % list.columns === 0
                readonly property bool last: index % list.columns === list.columns - 1 || index === root.items.length - 1
                readonly property real big: 20
                radii: [at === 0 && first ? big : 8, at === 0 && last ? big : 8, at === list.lined - 1 && last ? big : 8, at === list.lined - 1 && first ? big : 8]
                width: (list.width - 4 * (list.columns - 1)) / list.columns
                height: 54
                base: MonitorStyle.l2
                clickable: row.mine
                label: row.mine ? Translation.tr("Open %1").arg(t.name) : t.name
                onClicked: PhoneLink.ask("transfers.open", t.key)

                ShapeBadge {
                    id: badge
                    x: 9
                    anchors.verticalCenter: parent.verticalCenter
                    size: 36
                    iconSize: 20
                    Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }
                    onShapeChanged: if (!MonitorStyle.still) arrived.restart()
                    NumberAnimation { id: arrived; target: badge; property: "scale"; from: 0.7; to: 1; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.bounce }
                    shape: row.open ? MonitorStyle.shapes.cookie9 : MonitorStyle.shapes.circle
                    icon: row.bad ? "priority_high" : row.t.dir === "out" ? "arrow_upward" : "arrow_downward"
                    color: row.bad ? MonitorStyle.erc : row.t.state === "running" || row.t.state === "sent" ? MonitorStyle.p : MonitorStyle.sc
                    iconColor: row.bad ? MonitorStyle.er : row.t.state === "running" || row.t.state === "sent" ? MonitorStyle.onp : MonitorStyle.onsc
                }
                Column {
                    anchors { left: badge.right; leftMargin: 10; right: act.visible ? act.left : parent.right; rightMargin: act.visible ? 4 : 14; verticalCenter: parent.verticalCenter }
                    MText { width: parent.width; text: row.t.name; elide: Text.ElideMiddle; size: 14; leading: 19; tabular: false; axes: MonitorStyle.axesStrong }
                    MText { width: parent.width; text: root.line(row.t, row); size: 12; leading: 16; color: row.bad ? MonitorStyle.er : MonitorStyle.sub }
                    Item {
                        id: track
                        readonly property bool on: (row.t.state === "running" || row.t.state === "sent") && row.t.size > 0
                        width: parent.width
                        height: on ? 7 : 0
                        opacity: on ? 1 : 0
                        Behavior on height { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel } }
                        Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 4
                            radius: 2
                            color: MonitorStyle.alpha(MonitorStyle.p, 0.2)
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: Math.max(4, parent.width * Math.min(1, row.t.done / Math.max(1, row.t.size)))
                            height: 4
                            radius: 2
                            color: MonitorStyle.p
                            // As long as the time between two reports, so it never stops between them.
                            Behavior on width { enabled: !MonitorStyle.still; NumberAnimation { duration: 260 } }
                        }
                    }
                }
                RoundButton {
                    id: act
                    readonly property string does: row.open && row.t.dir === "out" ? "cancel" : row.mine ? "reveal" : !row.open && row.t.dir === "out" && row.t.state !== "done" ? "retry" : ""
                    visible: does !== ""
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    size: 36
                    quiet: true
                    icon: ({ cancel: "close", reveal: "folder_open", retry: "refresh" })[does] ?? ""
                    text: ({ cancel: Translation.tr("Cancel"), reveal: Translation.tr("Show in folder"), retry: Translation.tr("Send again") })[does] ?? ""
                    onClicked: PhoneLink.ask(({ cancel: "transfers.cancel", reveal: "transfers.reveal", retry: "transfers.retry" })[does], row.t.key)
                }
            }
        }
    }
}

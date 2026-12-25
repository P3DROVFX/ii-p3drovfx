import QtQuick
import QtQuick.Layouts
import qs.monitor
import qs.services
import "../MonitorShapes.js" as Shapes

/**
 * The "who uses it most" list in a part page's aside column: title per kind, up to 5 rows, empty
 * state text, or 5 blank placeholder rows while the first reading is still loading.
 */
ColumnLayout {
    id: root
    property var part: null

    readonly property bool loading: !MonitorData.ready && root.part?.kind !== "mem"
    readonly property var rows: {
        MonitorData.beat;
        if (!root.part)
            return [];
        if (root.loading)
            return [{ pid: 0, text: "" }, { pid: 0, text: "" }, { pid: 0, text: "" }, { pid: 0, text: "" }, { pid: 0, text: "" }];
        return MonitorProcesses.steady(root._memory, root.part.kind + root.part.id, MonitorDevices.top(root.part, 8), 5, reading.hovered);
    }
    property var _memory: ({})
    readonly property string heading: {
        switch (root.part?.kind) {
        case "mem": return Translation.tr("Who occupies the most");
        case "npu": return Translation.tr("Who opened the NPU");
        case "disk": return Translation.tr("Who reads and writes");
        case "net": return Translation.tr("Who is on the network");
        case "bat": return Translation.tr("Who drains the most");
        }
        return Translation.tr("Who uses it most");
    }

    spacing: MonitorStyle.tight

    HoverHandler {
        id: reading
    }

    MText {
        Layout.fillWidth: true
        Layout.topMargin: 23
        Layout.bottomMargin: 10
        Layout.leftMargin: 8
        text: root.heading
        size: 22
        leading: 28
        axes: MonitorStyle.axesWide
        color: MonitorStyle.tx
        font.letterSpacing: 22 * -0.03
    }

    Repeater {
        model: root.rows.length
        delegate: DynCard {
            required property int index
            readonly property var row: root.rows[index] ?? ({ pid: 0, text: "" })
            readonly property var who: row.pid > 0 ? MonitorNames.of(row.pid) : ({ name: "", image: "", icon: "", shape: MonitorStyle.shapes.circle })

            Layout.fillWidth: true
            Layout.preferredHeight: 60
            implicitHeight: 60
            base: MonitorStyle.l1
            radii: Shapes.columnRadii(index, root.rows.length, -1, 60)
            clickable: row.pid > 0
            activationPid: row.pid
            label: who.name
            onClicked: if (row.pid > 0 && root.part) MonitorStore.openProcess(row.pid, root.part.kind)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 18
                spacing: 12

                ProgramIcon {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    Layout.alignment: Qt.AlignVCenter
                    who: parent.parent.who
                    badge: true
                    badgeSize: 40
                    size: 32
                    badgeColor: MonitorStyle.sc
                    color: MonitorStyle.onsc
                }
                MText {
                    Layout.fillWidth: true
                    text: who.name || ""
                    size: 15
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
                Reading {
                    Layout.fillWidth: false
                    text: row.text || ""
                    size: 15
                    axes: MonitorStyle.axesValue
                    color: MonitorStyle.tx
                }
            }
        }
    }

    MText {
        visible: root.rows.length === 0
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        text: Translation.tr("No app active here right now.")
        size: 16
        leading: 23
        axes: MonitorStyle.axesText
        color: MonitorStyle.sub
        wrapMode: Text.WordWrap
    }
}

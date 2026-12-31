import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// Everything the phone reports of itself, while this is open.
Sheet {
    id: root
    title: Translation.tr("Performance")
    line: [ToolsStore.phoneName, reader.sample?.device?.android ? `Android ${reader.sample.device.android}` : "", reader.sample?.cpu?.cores ? Translation.tr("%1 cores").arg(reader.sample.cpu.cores) : ""].filter(Boolean).join(" · ")
    readonly property real w: root.scroller.width
    Follow { topics: ["perf"] }
    PerfReader { id: reader }

    component Box: Rectangle {
        id: box
        property string title: ""
        property string note: ""
        default property alias items: inner.data
        width: root.w
        height: inner.y + inner.height + 16
        radius: 23
        color: MonitorStyle.hst
        Section { x: 12; y: 14; text: box.title }
        MText { anchors { right: parent.right; rightMargin: 16 } y: 12; text: box.note; leading: 20; tabular: false; axes: MonitorStyle.axesStrong }
        Column { id: inner; x: 16; y: 42; width: parent.width - 32; spacing: 12 }
    }
    MText { visible: !reader.sample; width: root.w; text: PhoneLink.perf.available ? Translation.tr("Asking the phone…") : Translation.tr("This phone does not report its performance. Update ii tools on it."); size: 14; wrapMode: Text.Wrap; color: MonitorStyle.sub }
    MemoryCard { visible: reader.sample !== null; width: root.w; height: 150; reader: reader }
    Box {
        visible: reader.cores.length > 0
        title: Translation.tr("CPU · %1 cores").arg(reader.cores.length)
        note: [reader.clock, reader.gpu >= 0 ? `GPU ${Math.round(reader.gpu * 100)}%` : ""].filter(Boolean).join(" · ")
        Row {
            id: bars
            width: parent.width
            height: 84
            spacing: 5
            readonly property int count: reader.cores.length + (reader.gpu >= 0 ? 1 : 0)
            Repeater {
                model: bars.count
                Item {
                    required property int index
                    readonly property bool gpu: index === reader.cores.length
                    width: (bars.width - 5 * (bars.count - 1)) / bars.count
                    height: 84
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(8, 84 * Math.min(1, parent.gpu ? reader.gpu : reader.cores[parent.index] ?? 0))
                        radius: 6
                        color: parent.gpu ? MonitorStyle.t : MonitorStyle.p
                        Behavior on height { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.slow; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
    }
    StatTiles { visible: reader.sample !== null; width: root.w; tiles: reader.tiles; icons: true; base: MonitorStyle.hst }
    Box {
        visible: reader.kinds.length > 1
        title: Translation.tr("Storage")
        Row {
            id: disk
            width: parent.width
            spacing: 3
            readonly property real sum: reader.kinds.reduce((n, k) => n + k.bytes, 0)
            Repeater {
                model: reader.kinds
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool end: index === reader.kinds.length - 1
                    width: (disk.width - 3 * (reader.kinds.length - 1)) * modelData.bytes / disk.sum
                    height: 22
                    color: modelData.color
                    topLeftRadius: index === 0 ? 11 : 2
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: end ? 11 : 2
                    bottomRightRadius: topRightRadius
                }
            }
        }
        Grid {
            columns: 2
            columnSpacing: 14
            rowSpacing: 6
            Repeater {
                model: reader.kinds
                Item {
                    required property var modelData
                    width: (root.w - 46) / 2
                    height: 18
                    Rectangle { y: 4; width: 10; height: 10; radius: 5; color: parent.modelData.color }
                    MText { x: 17; text: parent.modelData.name; size: 13; leading: 18 }
                    MText { anchors.right: parent.right; text: `${ToolsFormat.gigabytes(parent.modelData.bytes)} GB`; size: 13; leading: 18; axes: MonitorStyle.axesValue }
                }
            }
        }
    }
    Box {
        visible: reader.sensors.length > 0
        title: Translation.tr("Sensors")
        Grid {
            columns: 3
            rowSpacing: 12
            Repeater {
                model: reader.sensors
                Column {
                    required property var modelData
                    width: (root.w - 32) / 3
                    MText { text: parent.modelData.value; size: 22; leading: 26; tabular: false; axes: MonitorStyle.axesValue }
                    MText { text: parent.modelData.name; size: 13; leading: 18; color: MonitorStyle.sub }
                }
            }
        }
    }
    Column {
        readonly property var list: (reader.shell?.procs ?? []).slice(0, 5)
        id: busy
        visible: list.length > 0
        width: root.w
        spacing: 3
        Section { text: Translation.tr("Busiest"); bottomPadding: 5 }
        Repeater {
            model: busy.list
            DynCard {
                required property var modelData
                required property int index
                width: root.w
                height: 42
                radii: [index === 0 ? 17 : 6, index === 0 ? 17 : 6, index === busy.list.length - 1 ? 17 : 6, index === busy.list.length - 1 ? 17 : 6]
                base: MonitorStyle.hst
                MText { x: 14; width: parent.width - 150; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData.name; tabular: false; axes: MonitorStyle.axesStrong }
                MText { anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } text: `${Math.round(parent.modelData.rssKb / 1024)} MB · ${Math.round(parent.modelData.cpu * 100)}%`; size: 13; color: MonitorStyle.sub }
            }
        }
    }
    MText { x: 6; width: root.w - 12; text: Translation.tr("The phone only measures while its performance is on screen. Use per core and sensors depend on Shizuku."); size: 13; leading: 18; wrapMode: Text.Wrap; color: MonitorStyle.sub }
}

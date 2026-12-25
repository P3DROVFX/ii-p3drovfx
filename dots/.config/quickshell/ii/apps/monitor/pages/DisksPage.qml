import QtQuick
import qs.services
import qs.monitor
import qs.monitor.components

/**
 * Grid of every disk on the machine: four columns, as many rows as needed.
 * Scrolls vertically past two rows when fitting them all would shrink a row below 220 px.
 */
Flickable {
    id: root
    clip: true
    contentWidth: width
    contentHeight: root.rows * root.rowH + Math.max(0, root.rows - 1) * MonitorStyle.gap
    boundsBehavior: Flickable.StopAtBounds

    readonly property var disks: MonitorDevices.disks
    readonly property int cols: 4
    readonly property int rows: Math.max(1, Math.ceil(root.disks.length / root.cols))
    readonly property int gap: MonitorStyle.gap
    readonly property real colW: (root.width - (root.cols - 1) * root.gap) / root.cols
    readonly property real naturalRowH: (root.height - Math.max(0, root.rows - 1) * root.gap) / root.rows
    readonly property real rowH: root.rows > 2 && root.naturalRowH < 220 ? 220 : Math.max(160, root.naturalRowH)

    Repeater {
        model: root.disks.length
        delegate: HardwareCard {
            required property int index
            readonly property var disk: root.disks[index]
            readonly property var reading: {
                const beat = MonitorData.beat;
                return MonitorDevices.now(disk);
            }
            readonly property int used: disk?.volumes?.length ? Math.max(...disk.volumes.map(v => v.used)) : 0
            readonly property bool bad: MonitorDevices.state(disk) === "fail"
            readonly property string rateText: {
                const bps = reading ? (reading.read ?? 0) + (reading.write ?? 0) : null;
                const s = MonitorFormat.text("disk", bps);
                return s === MonitorFormat.dash ? Translation.tr("idle") : s;
            }
            readonly property string tagText: bad
                ? Translation.tr("Failing")
                : (reading?.temp !== null && reading?.temp !== undefined
                    ? MonitorFormat.temperature(reading.temp)
                    : disk?.removable ? Translation.tr("Removable") : "")

            x: (index % root.cols) * (root.colW + root.gap)
            y: Math.floor(index / root.cols) * (root.rowH + root.gap)
            width: root.colW
            height: root.rowH

            gridCard: true
            showBar: true
            barValue: used
            barColor: bad ? MonitorStyle.er : used > 75 ? MonitorStyle.t : MonitorStyle.p
            base: bad ? MonitorStyle.erc : MonitorStyle.l1
            textColor: bad ? MonitorStyle.onerc : MonitorStyle.tx

            title: disk?.label ?? ""
            tag: tagText
            art: disk?.art ?? ""
            name: disk?.name ?? ""
            about: Translation.tr("%1% used, %2").arg(used).arg(rateText)
            clickable: true
            label: disk?.label ?? ""
            onClicked: MonitorStore.choose(disk)
        }
    }
}

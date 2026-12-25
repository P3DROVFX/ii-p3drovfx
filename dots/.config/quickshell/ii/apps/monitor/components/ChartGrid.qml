import QtQuick
import qs.monitor

/// 30 columns of 10 pill cells for GPU usage. Fixed delegate count; values read by index.
Item {
    id: root
    clip: true
    property var values: []
    property int hoveredIndex: -1
    required property ChartMotion motion

    readonly property int cols: 30
    readonly property int rows: 10
    readonly property real colGap: 6
    readonly property real rowGap: 4
    readonly property real cellW: (root.width - root.colGap * (root.cols - 1)) / root.cols
    readonly property real cellH: (root.height - root.rowGap * (root.rows - 1)) / root.rows

    Item {
        id: strip
        x: root.visible ? root.motion.bars * (root.width + 6) / 30 : 0
        width: root.width
        height: root.height

        Repeater {
            model: root.motion.buffered ? 33 : 30
            Item {
                id: colItem
                required property int index
                readonly property real v: root.values[index] ?? 0
                readonly property real n: v / 10
                x: index * (root.cellW + root.colGap)
                width: Math.max(1, root.cellW)
                height: root.height

                Repeater {
                    model: root.rows
                    Rectangle {
                        required property int index
                        readonly property real f: Math.max(0, Math.min(1, colItem.n - (root.rows - 1 - index)))
                        readonly property bool on: f > 0.08
                        y: index * (root.cellH + root.rowGap)
                        width: colItem.width
                        height: Math.max(1, root.cellH)
                        radius: Math.min(width, height) / 2
                        color: on ? MonitorStyle.mix(colItem.index === root.hoveredIndex ? MonitorStyle.t : MonitorStyle.p, MonitorStyle.hst, (20 + 80 * f) / 100) : MonitorStyle.hst
                    }
                }
            }
        }
    }
}

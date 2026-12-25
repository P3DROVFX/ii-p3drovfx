import QtQuick
import qs.monitor

/// 30 vertically centred capsules for NPU usage. Fixed delegate count; values read by index.
Item {
    id: root
    clip: true
    property var values: []
    property int hoveredIndex: -1
    required property ChartMotion motion
    property real maxVal: 62

    readonly property int count: 30
    readonly property real gap: 6
    readonly property real barW: (root.width - root.gap * (root.count - 1)) / root.count
    Behavior on lo {
        enabled: root.visible && root.motion.moving
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    property real lo: {
        let m = Infinity;
        for (let i = 0; i < root.values.length; i++) {
            const v = root.values[i] ?? 0;
            if (v < m) m = v;
        }
        return isFinite(m) ? m : 0;
    }
    Behavior on hi {
        enabled: root.visible && root.motion.moving
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    property real hi: {
        let m = -Infinity;
        for (let i = 0; i < root.values.length; i++) {
            const v = root.values[i] ?? 0;
            if (v > m) m = v;
        }
        return isFinite(m) ? Math.max(m, root.lo + 0.001) : root.lo + 0.001;
    }

    Item {
        id: strip
        x: root.visible ? root.motion.bars * (root.width + 6) / 30 : 0
        width: root.width
        height: root.height

        Repeater {
            model: root.motion.buffered ? 33 : 30
            Rectangle {
                required property int index
                readonly property real v: root.values[index] ?? 0
                readonly property real frac: Math.max(0, Math.min(1, v / root.maxVal))
                readonly property real share: (42 + 58 * Math.max(0, Math.min(1, (v - root.lo) / Math.max(0.001, root.hi - root.lo)))) / 100
                x: index * (root.barW + root.gap)
                width: Math.max(1, root.barW)
                height: Math.max(22, frac * root.height)
                y: (root.height - height) / 2
                radius: width / 2
                color: index === root.hoveredIndex ? MonitorStyle.t : v < 1 ? MonitorStyle.hst : MonitorStyle.mix(MonitorStyle.p, MonitorStyle.l1, share)
            }
        }
    }
}

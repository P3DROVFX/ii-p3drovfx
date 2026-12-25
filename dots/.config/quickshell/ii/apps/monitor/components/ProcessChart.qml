import QtQuick
import qs.monitor

/**
 * 30-capsule bar chart for a process trail (up to 60 samples, averaged in pairs).
 */
Item {
    id: root
    property var samples: []
    property color foreground: MonitorStyle.p
    property color background: MonitorStyle.hi
    property int barCount: 30
    property int barGap: 4
    property real minBarHeight: 16

    implicitHeight: 74

    readonly property var bars: {
        const src = Array.isArray(root.samples) ? root.samples : [];
        const need = root.barCount * 2;
        const padded = new Array(need);
        const offset = Math.max(0, need - src.length);
        for (let i = 0; i < need; i++) {
            const idx = i - offset;
            const raw = idx >= 0 && idx < src.length ? src[idx] : 0;
            padded[i] = (raw === null || raw === undefined || isNaN(raw)) ? 0 : Math.max(0, Number(raw));
        }
        const out = new Array(root.barCount);
        for (let i = 0; i < root.barCount; i++)
            out[i] = (padded[i * 2] + padded[i * 2 + 1]) * 0.5;
        return out;
    }

    readonly property real minValue: {
        let lo = Infinity;
        for (let i = 0; i < root.bars.length; i++)
            if (root.bars[i] < lo) lo = root.bars[i];
        return isFinite(lo) ? lo : 0;
    }
    readonly property real maxValue: {
        let hi = 0.01;
        for (let i = 0; i < root.bars.length; i++)
            if (root.bars[i] > hi) hi = root.bars[i];
        return hi;
    }
    readonly property real scaleMax: Math.max(0.01, root.maxValue * 1.05)
    readonly property real rangeSpan: Math.max(0.001, root.maxValue - root.minValue)
    readonly property real barWidth: root.barCount > 0 ? Math.max(2, (root.width - root.barGap * (root.barCount - 1)) / root.barCount) : 2

    Row {
        anchors.fill: parent
        spacing: root.barGap

        Repeater {
            model: root.barCount
            Item {
                required property int index
                readonly property real val: root.bars[index] ?? 0
                readonly property real frac: Math.min(1, Math.max(0, val / root.scaleMax))
                readonly property real tintShare: 0.42 + 0.58 * Math.min(1, Math.max(0, (val - root.minValue) / root.rangeSpan))

                width: root.barWidth
                height: root.height

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(root.minBarHeight, frac * parent.height)
                    radius: width / 2
                    color: MonitorStyle.mix(root.foreground, root.background, tintShare)

                    Behavior on height {
                        enabled: !MonitorStyle.still && MonitorData.live
                        NumberAnimation {
                            duration: MonitorStyle.spatial
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on color {
                        enabled: !MonitorStyle.still && MonitorData.live
                        ColorAnimation { duration: MonitorStyle.fast }
                    }
                }
            }
        }
    }
}

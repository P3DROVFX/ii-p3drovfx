import QtQuick
import qs.monitor

/**
 * 30 CPU usage capsules, each the mean of 2 samples.
 */
Item {
    id: root
    property var samples: []
    property bool ready: true
    property real maxVal: 92
    property color fg: MonitorStyle.onpc
    property color bg: MonitorStyle.pc
    required property ChartMotion motion
    property int gap: 5

    clip: true

    readonly property int count: 30
    readonly property real stepW: (root.width + root.gap) / root.count
    readonly property real capW: Math.max(2, (root.width - (root.count - 1) * root.gap) / root.count)

    readonly property var values: {
        const s = root.samples;
        if (root.motion.buffered) return root.motion.pairs(s);
        const out = new Array(root.count);
        if (!root.ready || !s || s.length < 2) {
            for (let j = 0; j < root.count; j++)
                out[j] = 0;
            return out;
        }
        const n = s.length - 1; // index of newest sample (60)
        const odd = MonitorData.beat % 2 === 1;
        for (let j = 0; j < root.count; j++) {
            const offset = (root.count - 1 - j) * 2;
            if (odd) {
                const a = n - offset - 1;
                const b = n - offset;
                const va = a >= 0 && s[a] !== null && s[a] !== undefined ? Number(s[a]) : 0;
                const vb = b >= 0 && s[b] !== null && s[b] !== undefined ? Number(s[b]) : va;
                out[j] = (va + vb) / 2;
            } else {
                if (j === root.count - 1) {
                    const vb = s[n] !== null && s[n] !== undefined ? Number(s[n]) : 0;
                    out[j] = vb;
                } else {
                    const a = n - offset;
                    const b = n - offset + 1;
                    const va = a >= 0 && s[a] !== null && s[a] !== undefined ? Number(s[a]) : 0;
                    const vb = b >= 0 && b <= n && s[b] !== null && s[b] !== undefined ? Number(s[b]) : va;
                    out[j] = (va + vb) / 2;
                }
            }
        }
        return out;
    }

    Behavior on loVal {
        enabled: root.visible && root.motion.moving
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    property real loVal: {
        let m = Infinity;
        for (let i = 0; i < root.values.length; i++)
            if (root.values[i] < m)
                m = root.values[i];
        return isFinite(m) ? m : 0;
    }
    Behavior on hiVal {
        enabled: root.visible && root.motion.moving
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    property real hiVal: {
        let m = -Infinity;
        for (let i = 0; i < root.values.length; i++)
            if (root.values[i] > m)
                m = root.values[i];
        return Math.max(isFinite(m) ? m : 0, root.loVal + 0.001);
    }

    Item {
        id: track
        x: root.motion.bars * root.stepW
        width: root.width
        height: root.height

        Repeater {
            model: root.values.length
            delegate: Rectangle {
                required property int index
                readonly property real v: root.values[index] ?? 0
                readonly property real frac: Math.min(1, Math.max(0, v / root.maxVal))
                readonly property real share: (42 + 58 * Math.max(0, Math.min(1, (v - root.loVal) / Math.max(0.001, root.hiVal - root.loVal)))) / 100

                x: index * (root.capW + root.gap)
                width: root.capW
                height: Math.max(16, frac * track.height)
                y: track.height - height
                radius: width / 2
                color: MonitorStyle.mix(root.fg, root.bg, share)
            }
        }
    }
}

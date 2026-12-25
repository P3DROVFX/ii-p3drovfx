import QtQuick
import qs.monitor

/// The filled share of a usage bar on its way to `to`. It eases out before the next sample is due and
/// ignores changes nobody can see: a list of bars that never rests draws the whole window all the time.
Item {
    id: root
    property real to: 0
    property real span: 1 // pixels of a full bar
    property real value: 0
    visible: false

    function follow(): void {
        if (root.to <= 0 || root.value <= 0 || Math.abs(root.to - root.value) * root.span >= 3)
            root.value = root.to;
    }
    onToChanged: root.follow()
    onSpanChanged: root.follow() // rows are made before they have a width
    Component.onCompleted: root.follow()

    Behavior on value {
        enabled: MonitorData.live && !MonitorStyle.still
        SmoothedAnimation {
            velocity: -1
            duration: Math.min(MonitorData.interval * 0.65, 700)
            maximumEasingTime: -1
        }
    }
}

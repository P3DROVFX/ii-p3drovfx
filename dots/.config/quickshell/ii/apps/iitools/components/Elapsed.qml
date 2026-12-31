import QtQuick
import qs.iitools
import qs.monitor.components

/// Text with a running clock in it: `text` is worked out again each second, only while on screen.
MText {
    id: root
    required property double since
    property var write: clock => clock
    property int _tick: 0
    text: {
        root._tick;
        return root.write(ToolsFormat.clock(root.since > 0 ? Date.now() - root.since : 0));
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && root.since > 0
        onTriggered: root._tick++
    }
}

import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The phone as this PC's webcam, with what is worth reaching for while on a call, and as its microphone.
Item {
    id: root
    readonly property bool stacked: root.width < 860
    readonly property real side: root.stacked ? root.width : root.width >= 1240 ? 364 : 336

    Scroller { // the camera
        id: left
        width: root.stacked ? root.width : root.width - root.side - 12
        height: root.height
        spacing: 12
        end: 104
        CameraView {
            width: left.width
            height: Math.max(372, root.stacked ? Math.min(520, left.width * 0.8) : left.height - dock.height - 12 - left.end)
        }
        CameraDock { id: dock; width: left.width }
        Loader {
            width: left.width
            active: root.stacked
            visible: active
            height: item?.implicitHeight ?? 0
            sourceComponent: MicPane { flat: true }
        }
    }
    Loader {
        x: root.width - width
        width: root.side
        height: root.height
        active: !root.stacked
        sourceComponent: MicPane { end: root.width < 1572 ? 104 : 20 }
    }
}

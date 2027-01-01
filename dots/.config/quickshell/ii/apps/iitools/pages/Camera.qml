import QtQuick
import Quickshell.Widgets
import qs.gallery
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

    ClippingRectangle {
        width: root.stacked ? root.width : root.width - root.side - 12
        height: root.height
        topLeftRadius: MonitorStyle.radiusCard
        topRightRadius: MonitorStyle.radiusCard
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: "transparent"
        contentUnderBorder: true

        Scroller { // the camera
            id: left
            anchors.fill: parent
            spacing: 12
            end: 112
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, left.height)
                startClear: 0
                startSolid: Math.min(0.05, 18 / h)
                endSolid: 1
                endClear: 1
            }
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
    }
    Loader {
        x: root.width - width
        width: root.side
        height: root.height - 12
        active: !root.stacked
        sourceComponent: MicPane { end: root.width < 1572 ? 104 : 20 }
    }
}

import QtQuick
import QtQuick.Shapes
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Mirrored chart: 30 pairs of capsules around an axis (disk) or two edge-to-edge areas (net).
Item {
    id: root
    /// "disk" | "net"
    property string mode: "net"
    property var topBars: []
    property var bottomBars: []
    property var topSamples: []
    property var bottomSamples: []
    property real maxVal: 1e6
    property real barMax: root.maxVal
    Behavior on barMax {
        enabled: root.mode === "disk" && root.motion.moving
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    property int hoveredIndex: -1
    required property ChartMotion motion

    readonly property int count: 30
    readonly property real gap: 6
    readonly property real barW: (root.width - root.gap * (root.count - 1)) / root.count

    readonly property var safeTop: {
        const out = [];
        for (let i = 0; i < root.topSamples.length; i++)
            out.push(root.topSamples[i] ?? 0);
        return out;
    }
    readonly property var safeBottom: {
        const out = [];
        for (let i = 0; i < root.bottomSamples.length; i++)
            out.push(root.bottomSamples[i] ?? 0);
        return out;
    }
    readonly property string topPath: Shapes.half(root.safeTop, Math.max(1, root.maxVal), true, 72)
    readonly property string bottomPath: Shapes.half(root.safeBottom, Math.max(1, root.maxVal * 0.28 / 0.72), false, 72)

    Item { // clips the bars that come and go at the sides; the lower ones reach a little below the plot
        anchors.fill: parent
        anchors.bottomMargin: -root.height * 0.1
        visible: root.mode === "disk"
        clip: true

        Item {
            id: barStrip
            x: visible ? root.motion.bars * (root.width + 6) / 30 : 0
            width: root.width
            height: root.height

            Repeater {
                model: root.motion.buffered ? 33 : 30
                Item {
                    id: pairItem
                    required property int index
                    readonly property real rv: root.topBars[index] ?? 0
                    readonly property real wv: root.bottomBars[index] ?? 0
                    readonly property real rh: Math.min(root.height * 0.62, Math.min(1, rv / Math.max(1, root.barMax)) * root.height * 0.60 + 8)
                    readonly property real wh: Math.min(root.height * 0.42, Math.min(1, wv / Math.max(1, root.barMax)) * root.height * 0.60 + 8)
                    x: index * (root.barW + root.gap)
                    width: Math.max(1, root.barW)
                    height: root.height

                    Rectangle {
                        width: parent.width
                        height: parent.rh
                        y: root.height * 0.635 - height
                        radius: width / 2
                        color: pairItem.index === root.hoveredIndex ? MonitorStyle.tx : MonitorStyle.p
                    }
                    Rectangle {
                        width: parent.width
                        height: parent.wh
                        y: root.height * 0.655
                        radius: width / 2
                        color: pairItem.index === root.hoveredIndex ? MonitorStyle.tx : MonitorStyle.t
                    }
                }
            }
        }
    }

    Item {
        id: areaWrap
        visible: root.mode === "net"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -32
        anchors.rightMargin: -32

        Item {
            id: areaStrip
            x: visible ? root.motion.curve * areaWrap.width / 60 : 0
            width: areaWrap.width
            height: areaWrap.height

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                transform: Scale {
                    xScale: areaWrap.width / 600
                    yScale: areaWrap.height / 100
                }
                ShapePath {
                    fillColor: MonitorStyle.p
                    strokeWidth: -1
                    PathSvg { path: root.topPath }
                }
                ShapePath {
                    fillColor: MonitorStyle.t
                    strokeWidth: -1
                    PathSvg { path: root.bottomPath }
                }
            }
        }
    }
}

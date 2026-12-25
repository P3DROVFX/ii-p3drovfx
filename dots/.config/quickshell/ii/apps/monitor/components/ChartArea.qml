import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Two flat B-spline areas (in use, and in use + cache) clipped to a 23px rounded track.
Item {
    id: root
    property var usedValues: []
    property var cacheValues: []
    property var cacheValue: 0
    property real maxVal: 1
    required property ChartMotion motion

    readonly property var safeUsed: {
        const out = [];
        for (let i = 0; i < root.usedValues.length; i++)
            out.push(root.usedValues[i] ?? 0);
        return out;
    }
    readonly property var safeTotal: {
        const fallback = root.cacheValue ?? 0;
        const out = [];
        for (let i = 0; i < root.usedValues.length; i++) {
            const used = root.usedValues[i] ?? null;
            out.push(used === null ? 0 : Math.min(root.maxVal, used + (root.cacheValues[i] ?? fallback)));
        }
        return out;
    }
    readonly property string frontPath: Shapes.area(root.safeUsed, Math.max(1, root.maxVal))
    readonly property string backPath: Shapes.area(root.safeTotal, Math.max(1, root.maxVal))

    Rectangle {
        id: trackMask
        anchors.fill: parent
        radius: MonitorStyle.radiusChart
        color: MonitorStyle.hst
        visible: false
        layer.enabled: true
    }

    Rectangle {
        id: track
        anchors.fill: parent
        radius: MonitorStyle.radiusChart
        color: MonitorStyle.hst
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: trackMask
        }

        Item {
            id: content
            x: root.visible ? root.motion.curve * root.width / 60 : 0
            width: root.width
            height: root.height

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                transform: Scale {
                    xScale: root.width / 600
                    yScale: root.height / 100
                }
                ShapePath {
                    fillColor: MonitorStyle.cache
                    strokeWidth: -1
                    PathSvg { path: root.backPath }
                }
                ShapePath {
                    fillColor: MonitorStyle.p
                    strokeWidth: -1
                    PathSvg { path: root.frontPath }
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common

/**
 * Material 3 Expressive wavy circular progress ring (matching ui.tsx:WavyRing).
 *
 * Uses scene-graph QtQuick.Shapes (0 Canvas bitmap allocation).
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property real value: 0.0
    property real strokeWidth: 5
    property real amplitude: 2
    property int waves: 9
    property color indicatorColor: Appearance.colors.colPrimary
    property color trackColor: Appearance.colors.colSurfaceContainerHighest

    readonly property real clampedValue: Math.max(0, Math.min(1, root.value))
    property real displayValue: clampedValue

    implicitWidth: 60
    implicitHeight: 60

    Behavior on displayValue {
        enabled: !Appearance.reducedMotion
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }

    readonly property real side: Math.min(width, height)
    readonly property real cx: side / 2.0
    readonly property real cy: side / 2.0
    readonly property real baseR: Math.max(4, cx - strokeWidth / 2.0 - amplitude - 1)
    readonly property real gapRad: (strokeWidth * 1.6) / Math.max(1, baseR)
    readonly property real startRad: -Math.PI / 2.0
    readonly property real endRad: startRad + displayValue * Math.PI * 2.0
    readonly property real trackStartRad: displayValue > 0.005 ? (endRad + gapRad) : startRad
    readonly property real trackEndRad: displayValue > 0.005 ? (startRad + Math.PI * 2.0 - gapRad) : (startRad + Math.PI * 2.0)

    Shape {
        anchors.centerIn: parent
        width: root.side
        height: root.side
        preferredRendererType: Shape.CurveRenderer

        // Remaining smooth track arc
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.trackEndRad > root.trackStartRad ? root.trackColor : "transparent"
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.RoundCap

            PathAngleArc {
                centerX: root.cx
                centerY: root.cy
                radiusX: root.baseR
                radiusY: root.baseR
                startAngle: (root.trackStartRad * 180.0) / Math.PI
                sweepAngle: Math.max(0, ((root.trackEndRad - root.trackStartRad) * 180.0) / Math.PI)
            }
        }

        // Wavy progress indicator arc
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.displayValue > 0.005 ? root.indicatorColor : "transparent"
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: {
                    const v = root.displayValue;
                    if (v <= 0.005)
                        return "";
                    const steps = Math.max(6, Math.round(v * 160));
                    const s0 = root.startRad;
                    const s1 = root.endRad;
                    const R = root.baseR;
                    const amp = root.amplitude;
                    const wv = root.waves;
                    const cx = root.cx;
                    const cy = root.cy;
                    let d = "";
                    for (let i = 0; i <= steps; i++) {
                        const a = s0 + (s1 - s0) * (i / steps);
                        const r = R + amp * Math.sin((a - s0) * wv);
                        const px = cx + r * Math.cos(a);
                        const py = cy + r * Math.sin(a);
                        d += (i === 0 ? "M" : "L") + px.toFixed(2) + " " + py.toFixed(2);
                    }
                    return d;
                }
            }
        }
    }
}

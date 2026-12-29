pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common

// One track and its reading, with round tips even for very small fractions.
// Zero has no cap, so an idle instrument never suggests a nonzero reading.
Shape {
    id: root

    required property real fraction
    property color tint: Appearance.colors.colPrimary
    property real thickness: Math.max(2, width * 0.05)
    property real start: -90
    property real span: 360
    property real trackOpacity: 0.16
    readonly property real arcRadius: Math.max(0, (Math.min(width, height) - thickness) / 2)
    readonly property real value: Math.min(1, Math.max(0, fraction || 0))

    preferredRendererType: Shape.CurveRenderer
    component Arc: PathAngleArc {
        centerX: root.width / 2
        centerY: root.height / 2
        radiusX: root.arcRadius
        radiusY: root.arcRadius
        startAngle: root.start
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: Qt.alpha(root.tint, root.trackOpacity)
        strokeWidth: root.thickness
        capStyle: ShapePath.RoundCap
        Arc { sweepAngle: root.span }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: root.value > 0 ? root.tint : "transparent"
        strokeWidth: root.thickness
        capStyle: ShapePath.RoundCap
        Arc { sweepAngle: root.span * root.value }
    }
}

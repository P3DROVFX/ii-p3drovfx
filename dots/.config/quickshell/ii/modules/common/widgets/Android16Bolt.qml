import QtQuick
import QtQuick.Shapes

Shape {
    id: root

    property real boltWidth: 9.5
    property real boltHeight: 11.5
    property color color: "#ffffff"
    // Extra dilation around the bolt silhouette (0 for the visible bolt, >0 for cutout mask).
    property real outlineWidth: 0
    // Subtle rounding on the bolt corners/tips themselves.
    property real boltStrokeWidth: Math.max(0.6, Math.min(boltWidth, boltHeight) * 0.08)

    width: boltWidth + outlineWidth
    height: boltHeight + outlineWidth
    implicitWidth: width
    implicitHeight: height

    preferredRendererType: Shape.CurveRenderer
    asynchronous: false

    readonly property real originX: (outlineWidth + boltStrokeWidth) / 2
    readonly property real originY: (outlineWidth + boltStrokeWidth) / 2
    readonly property real innerW: Math.max(1, boltWidth - boltStrokeWidth)
    readonly property real innerH: Math.max(1, boltHeight - boltStrokeWidth)

    ShapePath {
        fillColor: root.color
        strokeColor: root.color
        strokeWidth: root.boltStrokeWidth + root.outlineWidth
        joinStyle: ShapePath.RoundJoin
        capStyle: ShapePath.RoundCap

        // Android 16 charging bolt silhouette (measured against reference).
        startX: root.originX + root.innerW * 0.62
        startY: root.originY + root.innerH * 0.02

        PathLine { x: root.originX + root.innerW * 0.03; y: root.originY + root.innerH * 0.56 }
        PathLine { x: root.originX + root.innerW * 0.47; y: root.originY + root.innerH * 0.56 }
        PathLine { x: root.originX + root.innerW * 0.38; y: root.originY + root.innerH * 0.98 }
        PathLine { x: root.originX + root.innerW * 0.97; y: root.originY + root.innerH * 0.44 }
        PathLine { x: root.originX + root.innerW * 0.53; y: root.originY + root.innerH * 0.44 }
        PathLine { x: root.originX + root.innerW * 0.62; y: root.originY + root.innerH * 0.02 }
    }
}

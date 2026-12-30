pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "MoonPaths.js" as MoonPaths

// Keep the font metrics, optical size and animated fill of MaterialSymbol.
// FILL=1 has two cancelling interior contours. Coincident edges can leave
// a dotted seam when the glyph is transformed. Draw only its outer contour.
MaterialSymbol {
    id: root
    required property color symbolColor
    readonly property bool useOutline: truncatedFill === 1
        && (text === "dark_mode" || text === "bedtime" || text === "light_mode")
        && font.family === "Material Symbols Rounded"
    color: useOutline ? "transparent" : symbolColor

    Loader {
        active: root.useOutline
        anchors.centerIn: parent
        sourceComponent: Shape {
            width: 960
            height: 960
            scale: root.font.pixelSize / 960
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                strokeWidth: -1
                fillColor: root.symbolColor
                PathSvg { path: MoonPaths.outlines[root.text + root.opticalSize] ?? "" }
            }
        }
    }
}

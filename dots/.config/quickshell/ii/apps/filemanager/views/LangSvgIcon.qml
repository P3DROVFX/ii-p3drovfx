pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common

/**
 * Pixel-centered 24x24 simple-icons SVG path renderer using QtQuick.Shapes
 * (or crisp centered text glyph such as "{;}" for JSON).
 *
 * Uses Shape.CurveRenderer (zero Canvas / zero bitmap texture RAM) and centers
 * the 24x24 viewBox explicitly so non-square language/brand glyphs keep uniform
 * aspect ratio and balanced margins at every tile/list size.
 */
Item {
    id: root

    property string svgPath: ""
    property string glyph: ""
    property color color: "#ffffff"
    property real iconSize: 20

    implicitWidth: iconSize
    implicitHeight: iconSize

    Shape {
        visible: root.glyph.length === 0 && root.svgPath.length > 0 && root.iconSize > 0
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: root.iconSize / 24.0
        transformOrigin: Item.Center
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true

        ShapePath {
            strokeWidth: -1
            fillColor: root.color
            fillRule: ShapePath.OddEvenFill

            PathSvg {
                path: root.svgPath
            }
        }
    }

    Text {
        visible: root.glyph.length > 0 && root.iconSize > 0
        anchors.centerIn: parent
        text: root.glyph
        color: root.color
        font.family: Appearance.font.family.monospace
        font.pixelSize: Math.max(10, Math.round(root.iconSize * 0.72))
        font.weight: Font.ExtraBold
        font.letterSpacing: -0.5
        renderType: Text.NativeRendering
    }
}

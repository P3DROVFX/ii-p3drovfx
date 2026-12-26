import QtQuick
import QtQuick.Window
import qs.modules.common
import qs.modules.common.widgets

/**
 * A Material shape that stays sharp under the dock lens. MaterialShape is a
 * Canvas painted at its own size; this paints it `renderScale` times larger
 * and draws it scaled back down, so up to that magnification the lens shows
 * real pixels instead of a stretched texture. Morphs between shapes as
 * MaterialShape does.
 *
 * The scaled-down canvas is drawn through a mipmapped texture: a plain `scale`
 * samples a 2-3x larger texture bilinearly and leaves its edges jagged at rest.
 *
 * `outlined`: the shape is the widget's own outline, so on Liquid Glass it takes the lit rim.
 * The rim reads the shape from an opaque texture; the colour's alpha goes to the item then.
 */
Item {
    id: root

    property var shape: MaterialShape.Shape.Circle
    // Or by name ("Cookie9Sided"…), as settings store it; wins over `shape`.
    property string shapeName: ""
    property color color: "transparent"
    property real renderScale: 1
    property real implicitSize: 0
    property bool outlined: false

    implicitWidth: root.implicitSize
    implicitHeight: root.implicitSize

    readonly property real _scale: Math.max(1, Math.min(3, root.renderScale))
    readonly property bool _rimmed: root.outlined && Appearance.dockGlassWidgets === true
    readonly property bool _textured: root._scale > 1 || root._rimmed

    MaterialShape {
        id: canvas
        width: root.width * root._scale
        height: root.height * root._scale
        shape: root.shapeName.length > 0 ? (canvas.shapeMap[root.shapeName] ?? root.shape) : root.shape
        color: root._rimmed ? Qt.rgba(root.color.r, root.color.g, root.color.b, 1) : root.color
    }

    ShaderEffectSource {
        anchors.fill: parent
        visible: root._textured
        opacity: root._rimmed ? root.color.a : 1
        sourceItem: root._textured ? canvas : null
        hideSource: root._textured
        mipmap: true
        smooth: true
    }

    // The rim walks this one: one texel a pixel and no mipmaps, whose level would jump
    // between neighbouring pixels and leave the line dashed.
    ShaderEffectSource {
        id: outline
        width: root.width
        height: root.height
        visible: false
        sourceItem: root._rimmed ? canvas : null
        textureSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio), Math.ceil(root.height * Screen.devicePixelRatio))
        smooth: true
    }
    DockGlass {
        shown: root._rimmed
        plate: outline
    }
}

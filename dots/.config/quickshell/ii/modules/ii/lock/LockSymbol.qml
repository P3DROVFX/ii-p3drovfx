import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * One typed character, in the shapes of PasswordChars, or a plain dot when
 * `lock.materialShapeChars` is off. It springs in and then only moves.
 */
Item {
    id: root

    required property int index
    property real size: 42
    property color ink: Appearance.colors.colOnSurface
    property bool springs: true
    readonly property bool shaped: Config.options.lock.materialShapeChars
    readonly property list<var> shapes: [
        MaterialShape.Shape.Clover4Leaf, MaterialShape.Shape.Arrow, MaterialShape.Shape.Pill,
        MaterialShape.Shape.SoftBurst, MaterialShape.Shape.Diamond, MaterialShape.Shape.ClamShell,
        MaterialShape.Shape.Pentagon
    ]

    width: root.size
    height: root.size

    Loader {
        id: mark
        anchors.centerIn: parent
        sourceComponent: root.shaped ? shape : dot
        NumberAnimation on scale {
            running: root.springs && !Appearance.reducedMotion
            from: 0.2
            to: 1
            duration: Appearance.animation.elementMoveFast.duration * 1.75
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
    }
    Component {
        id: shape
        MaterialShape {
            implicitSize: root.size
            shape: root.shapes[root.index % root.shapes.length]
            color: root.ink
        }
    }
    Component {
        id: dot
        Rectangle {
            implicitWidth: root.size * 0.5
            implicitHeight: implicitWidth
            radius: width / 2
            color: root.ink
        }
    }
}

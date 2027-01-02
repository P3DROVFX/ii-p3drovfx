import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * One typed character, in the shapes of PasswordChars, or a plain dot when
 * `lock.materialShapeChars` is off. It springs in, then only moves, and shrinks away when deleted.
 */
Item {
    id: root

    required property int index
    property real size: 42
    property color ink: Appearance.colors.colOnSurface
    property bool springs: true
    // Deleted: still here until it has left.
    property bool gone: false
    property bool born: false
    Component.onCompleted: root.born = true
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
        scale: root.born && !root.gone ? 1 : 0.2
        opacity: root.gone ? 0 : 1
        Behavior on scale {
            enabled: root.springs && !Appearance.reducedMotion
            NumberAnimation {
                duration: Appearance.animation.elementMoveFast.duration * (root.gone ? 1 : 1.75)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.gone ? Appearance.animationCurves.emphasizedAccel : Appearance.animationCurves.expressiveFastSpatial
            }
        }
        Behavior on opacity {
            enabled: root.springs && !Appearance.reducedMotion
            NumberAnimation { duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.InSine }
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

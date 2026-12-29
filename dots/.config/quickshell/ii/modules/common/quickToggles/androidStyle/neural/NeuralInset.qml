import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// A lit insert for a moving selection or the face of an instrument. It paints
// only: input stays on the day, track or card that owns the action.
Item {
    id: root

    property real radius: Math.min(width, height) / 2
    property color fill: Appearance.colors.colPrimaryContainer
    property color ink: Appearance.colors.colOnPrimaryContainer
    property color light: Appearance.colors.colPrimary
    property bool highlighted: false

    Rectangle {
        anchors.fill: parent
        visible: !paint.visible
        radius: root.radius
        color: root.fill
    }
    NeuralHoverHandler {
        id: hover
        enabled: !Appearance.reducedMotion
        onPositionChanged: if (inside) root.pointAt = position
        onInsideChanged: if (inside) root.pointAt = position
    }
    property point pointAt: Qt.point(width / 2, height / 2)
    Behavior on pointAt {
        enabled: paint.follow > 0.01 && !Appearance.reducedMotion
        PropertyAnimation {
            duration: Appearance.animation.elementMoveSnap.duration
            easing.type: Easing.OutCubic
        }
    }
    NeuralSurface {
        id: paint
        isButton: 1
        margin: 5
        radius: root.radius
        surface: root.fill
        accent: root.light
        ink: root.ink
        heat: hover.inside ? 0.8 : root.highlighted ? 0.42 : 0
        follow: hover.inside ? 1 : 0
        pointer: Qt.vector2d(root.pointAt.x, root.pointAt.y)
        lights: Qt.vector4d(0.12, 0.83, 0.88, 0.15)
    }
}

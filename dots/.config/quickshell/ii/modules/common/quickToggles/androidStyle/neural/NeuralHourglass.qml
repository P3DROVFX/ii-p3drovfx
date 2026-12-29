pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common

// Two tapered reservoirs. Their filled area, rather than the height of the
// triangles, follows the time left and the time already spent.
Item {
    id: root

    required property real progress
    property bool lifted: false
    readonly property color sand: Appearance.colors.colPrimary
    readonly property real amount: Math.max(0, Math.min(1, progress))

    rotation: lifted ? -9 : 0
    Behavior on rotation {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutBack
        }
    }

    component SandPath: ShapePath {
        id: path
        property real top
        property real bottom
        strokeWidth: -1
        startX: root.width * (0.5 - 0.36 * top)
        startY: root.height * (0.49 - 0.38 * top)
        PathLine { x: root.width - path.startX; y: path.startY }
        PathLine { x: root.width * (0.5 + 0.36 * path.bottom); y: root.height * (0.49 - 0.38 * path.bottom) }
        PathLine { x: root.width * (0.5 - 0.36 * path.bottom); y: root.height * (0.49 - 0.38 * path.bottom) }
        PathLine { x: path.startX; y: path.startY }
    }

    component Cup: Shape {
        id: cup
        required property real level
        required property bool upper
        anchors.fill: parent
        rotation: upper ? 0 : 180
        preferredRendererType: Shape.CurveRenderer
        readonly property real edge: upper ? Math.sqrt(level) : 1
        readonly property real neck: upper ? 0 : Math.sqrt(1 - level)

        SandPath { top: 1; bottom: 0; fillColor: Qt.alpha(root.sand, 0.2) }
        SandPath { top: cup.edge; bottom: cup.neck; fillColor: root.sand }
    }

    Cup { upper: true; level: 1 - root.amount }
    Cup { upper: false; level: root.amount }

    component Rim: NeuralInset {
        width: root.width * 0.84
        height: root.height * 0.13
        anchors.horizontalCenter: parent.horizontalCenter
        highlighted: root.lifted
    }
    Rim { y: root.height * 0.02 }
    Rim { y: root.height * 0.85 }
    Rectangle {
        anchors.centerIn: parent
        width: parent.width * 0.08
        height: width
        radius: width / 2
        color: root.sand
    }
}

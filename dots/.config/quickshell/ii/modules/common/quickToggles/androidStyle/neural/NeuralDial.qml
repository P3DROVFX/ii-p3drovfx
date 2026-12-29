pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common

// The clock and stopwatch share a dial. Only the marks respond to hover;
// both hands always point to the real reading.
Item {
    id: root

    required property real minute
    property real hour: -1
    property real elapsed: -1
    property bool lifted: false
    readonly property bool compact: width < 54

    NeuralInset {
        id: face
        anchors.fill: parent
        highlighted: root.lifted
    }
    GaugeArc {
        anchors.fill: parent
        anchors.margins: 2
        visible: root.elapsed >= 0
        thickness: Math.max(2, root.width * 0.043)
        fraction: root.elapsed
    }
    Repeater {
        model: root.compact ? 4 : 12
        delegate: Item {
            id: tick
            required property int index
            anchors.fill: parent
            rotation: index * (root.compact ? 90 : 30)
            readonly property bool major: root.compact || index % 3 === 0

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * (root.elapsed >= 0 ? 0.103 : 0.066)
                width: Math.max(1.5, parent.width * (tick.major ? 0.044 : 0.028))
                height: width * (root.lifted && tick.major ? 1.85 : 1)
                radius: width / 2
                color: face.ink
                opacity: tick.major ? 0.93 : 0.5
                Behavior on height {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }
    }

    component Hand: Rectangle {
        x: (root.width - width) / 2
        y: root.height / 2 - height
        radius: width / 2
        transformOrigin: Item.Bottom
    }
    Hand {
        visible: root.hour >= 0
        width: Math.max(3, root.width * 0.085)
        height: root.height * 0.265
        rotation: 360 * root.hour
        color: face.ink
    }
    Hand {
        width: Math.max(2, root.width * 0.05)
        height: root.height * 0.36
        rotation: 360 * root.minute
        color: Appearance.colors.colPrimary
    }
    Rectangle {
        anchors.centerIn: parent
        width: Math.max(5, root.width * 0.135)
        height: width
        radius: width / 2
        color: face.ink
        border.width: Math.max(1, width * 0.23)
        border.color: Appearance.colors.colPrimary
    }
}

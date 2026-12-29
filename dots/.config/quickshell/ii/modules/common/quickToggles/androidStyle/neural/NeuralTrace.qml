pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// Keep the samples in time order, with the latest one at the right edge.
// Metrics without history show one level, never a fabricated waveform.
Item {
    id: root

    required property color tint
    required property real level
    property var samples: []
    readonly property int capacity: Math.max(2, Math.min(48, Math.floor(width / 3)))
    readonly property bool history: (samples?.length ?? 0) >= 2
    readonly property var points: {
        if (!history || !visible)
            return [];
        const data = samples;
        const count = Math.min(capacity, data.length);
        const result = [];
        for (let i = 0; i < count; ++i) {
            const v = Math.min(1, Math.max(0, data[data.length - count + i] || 0));
            result.push(Qt.point(i * width / (count - 1), 2 + (height - 4) * (1 - v)));
        }
        return result;
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.history
        width: parent.width
        height: Math.max(3, Math.min(7, parent.height * 0.28))
        radius: height / 2
        color: Qt.alpha(root.tint, 0.17)
        Rectangle {
            width: parent.width * root.level
            height: parent.height
            radius: height / 2
            color: root.tint
        }
    }
    Shape {
        anchors.fill: parent
        visible: root.history
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            strokeColor: root.tint
            fillColor: "transparent"
            PathPolyline { path: root.points }
        }
    }
}

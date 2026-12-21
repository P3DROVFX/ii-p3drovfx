pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: vizSlot
sideId: "mediaViz"
contentWidth: face.coverSize

Row {
    id: visualizer
    anchors.centerIn: parent
    spacing: 3
    readonly property int barCount: 5
    readonly property real barWidth: 3
    readonly property real maxHeight: Math.round(face.coverSize * 0.62)
    /**
     * Read from the shared Cava process, which already runs while anything
     * plays; the island adds no work beyond drawing five bars. Nothing is read
     * while the widget is not on show, and paused music rests as dots.
     */
    readonly property var points: vizSlot.present && (MprisController.activePlayer?.isPlaying ?? false)
        ? CavaService.visualizerPoints : []

    Repeater {
        model: visualizer.barCount
        delegate: Rectangle {
            required property int index
            // Spread across the low and middle bands, where music moves most.
            readonly property int source: Math.round(3 + index * 5)
            readonly property real level: visualizer.points.length > source
                ? Math.min(1, visualizer.points[source] / 1000) : 0
            anchors.verticalCenter: parent.verticalCenter
            width: visualizer.barWidth
            height: Math.max(visualizer.barWidth, level * visualizer.maxHeight)
            radius: width / 2
            color: Appearance.colors.colOnLayer0
            opacity: 0.9
        }
    }
}
}

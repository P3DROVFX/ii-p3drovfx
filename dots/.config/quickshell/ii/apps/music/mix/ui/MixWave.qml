// Wavy progress line with a flat remainder track, used in mixer bars and desk headers.
// GPU Shape-based (no Canvas). Running phase only animates when visible and MusicStyle.animate.
import QtQuick
import QtQuick.Shapes
import qs.music

Item {
    id: root

    property real value: 0.45             // 0..1 progress
    property bool running: false
    property real amplitude: MusicStyle.mixWaveAmplitude
    property real wavelength: MusicStyle.mixWaveLength
    property real strokeWidth: 3.0
    property color activeColor: MusicStyle.colPrimary
    property color trackColor: MusicStyle.colOutline
    property real phase: 0

    implicitWidth: 220
    implicitHeight: MusicStyle.mixWaveHeight

    FrameAnimation {
        running: root.running && root.visible && MusicStyle.animate
        onTriggered: root.phase += frameTime * 4.5
    }

    function _wavePoints() {
        const w = Math.max(4, root.width);
        const midY = root.height / 2;
        const endX = w * Math.max(0, Math.min(1, root.value));
        const pts = [];
        const step = 3;
        for (let x = 0; x <= endX; x += step) {
            const y = midY + root.amplitude * Math.sin((x / Math.max(8, root.wavelength)) * Math.PI * 2 + root.phase);
            pts.push(Qt.point(x, y));
        }
        if (endX > 0 && (pts.length === 0 || pts[pts.length - 1].x < endX)) {
            const y = midY + root.amplitude * Math.sin((endX / Math.max(8, root.wavelength)) * Math.PI * 2 + root.phase);
            pts.push(Qt.point(endX, y));
        }
        return pts;
    }

    // Flat remainder track
    Rectangle {
        x: Math.max(0, root.width * Math.max(0, Math.min(1, root.value)) + 4)
        y: (parent.height - root.strokeWidth) / 2
        width: Math.max(0, parent.width - x)
        height: root.strokeWidth
        radius: root.strokeWidth / 2
        color: root.trackColor
        opacity: 0.45
    }

    // Wavy active portion
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: root.value > 0.005

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.activeColor
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: root._wavePoints() }
        }
    }

    // Playhead dot
    Rectangle {
        visible: root.value >= 0 && root.value <= 1
        x: Math.max(0, Math.min(parent.width - width, parent.width * root.value - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: 4
        height: Math.min(parent.height, 14)
        radius: 2
        color: root.activeColor
    }
}

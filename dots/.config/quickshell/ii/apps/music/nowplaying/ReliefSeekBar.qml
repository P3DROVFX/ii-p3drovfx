import QtQuick
import qs.services
import qs.music

// Seek bar of the relief Now Playing: the played part is a thin wave with round ends that
// travels and goes flat when the music stops, then an upright marker, then a straight line.
// `step()` moves the wave; without a known length it is one wave from edge to edge.
Item {
    id: root
    property real ratio: 0
    property bool playing: false
    property bool endless: false
    // Where the next song is mixed in, 0…1; -1 when it is not.
    property real mixStart: -1
    property real mixEnd: -1
    readonly property bool settling: root.playing ? root.amplitude < 4.95 : root.amplitude > 0.05
    signal scrubbed(real ratio)
    signal released()
    signal canceled()

    property real amplitude: root.playing ? 5 : 0
    property real phase: 0
    readonly property real at: root.ratio * root.width
    height: 48

    // Flat in about half a second; the wave moves 27 px a second.
    function step(): void {
        const to = root.playing ? 5 : 0;
        root.amplitude += (to - root.amplitude) * 0.24;
        if (Math.abs(to - root.amplitude) < 0.05) root.amplitude = to;
        if (root.playing) root.phase = (root.phase + 27 * MusicStyle.reliefTick / 1000 / 44) % 1;
    }

    // The stretch of the mix, behind the line.
    Rectangle {
        readonly property bool on: !root.endless && root.mixStart >= 0
        // Kept while it fades out.
        property real start: 0
        property real end: 0
        Behavior on start { enabled: MusicStyle.animate && zone.opacity > 0.05; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on end { enabled: MusicStyle.animate && zone.opacity > 0.05; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        function take(): void { if (on) { start = root.mixStart; end = Math.max(root.mixStart, root.mixEnd); } }
        onOnChanged: take()
        Component.onCompleted: take()
        Connections {
            target: root
            function onMixStartChanged() { zone.take(); }
            function onMixEndChanged() { zone.take(); }
        }
        id: zone
        x: Math.min(start * root.width, root.width - width)
        width: Math.max(18, (end - start) * root.width)
        y: 15
        height: 18
        radius: 9
        color: MusicStyle.reliefRail
        border.width: 2
        border.color: MusicStyle.reliefInk
        opacity: on ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: 300 } }
    }
    ShaderEffect {
        readonly property int pad: 8
        x: -pad
        width: parent.width + pad * 2
        height: parent.height
        visible: root.endless || root.at > 12
        property real startX: pad
        property real endX: pad + (root.endless ? root.width : Math.max(0, root.at - 12))
        property real amplitude: root.amplitude
        property real phase: root.phase
        property real wavelength: 44
        property real thickness: 6
        property vector2d size: Qt.vector2d(width, height)
        property color inkColor: MusicStyle.reliefInk
        fragmentShader: Qt.resolvedUrl("shaders/reliefWave.frag.qsb")
    }
    Rectangle {
        x: root.at + 12
        y: 21
        width: root.width - x
        height: 6
        radius: 3
        visible: !root.endless && width > 0
        color: MusicStyle.reliefRail
    }
    Rectangle {
        x: root.width - 6
        y: 21
        width: 6
        height: 6
        radius: 3
        visible: !root.endless && root.at + 12 <= x
        color: MusicStyle.reliefInk
    }
    Rectangle {
        id: marker
        x: root.at - 3
        y: 4
        width: 6
        height: 40
        radius: 3
        visible: !root.endless
        color: MusicStyle.reliefInk
        activeFocusOnTab: visible
        Accessible.role: Accessible.Slider
        Accessible.name: Translation.tr("Position in the song")
        Accessible.description: Translation.tr("%1 of %2").arg(MusicStyle.formatTime(root.ratio * MusicPlayer.durationMs)).arg(MusicStyle.formatTime(MusicPlayer.durationMs))
        Keys.onLeftPressed: MusicPlayer.seek(MusicPlayer.positionMs - 5000)
        Keys.onRightPressed: MusicPlayer.seek(MusicPlayer.positionMs + 5000)
        MusicFocusRing {
            target: marker
            radiusValue: 3
            ringColor: MusicStyle.reliefInk
        }
    }
    MouseArea {
        anchors.fill: parent
        enabled: !root.endless && MusicPlayer.durationMs > 0
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        function to(mouse): real { return Math.max(0, Math.min(1, mouse.x / Math.max(1, width))); }
        onPressed: mouse => root.scrubbed(to(mouse))
        onPositionChanged: mouse => { if (pressed) root.scrubbed(to(mouse)); }
        onReleased: root.released()
        onCanceled: root.canceled()
    }
}

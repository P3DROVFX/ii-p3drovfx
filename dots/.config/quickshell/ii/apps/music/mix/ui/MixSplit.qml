// Two-colour deck surface split by a GPU-rendered moving wavy vertical seam.
// Uses a single ShaderEffect for both fills; child layer masks activate only while on screen.
// Idle seam (progress < 0) is straight vertical (MixMesa); mixing seam is wavy (MixMesaMixando).
import QtQuick
import qs.music

Item {
    id: root

    property real progress: 0.42          // 0..1 across width (<0 rests straight at idlePosition)
    property real idlePosition: 0.52      // normalized seam x when progress < 0
    property real waveAmplitude: MusicStyle.mixSplitAmplitude
    property real waveLength: MusicStyle.mixSplitWaveLength
    property real waveSpeed: MusicStyle.mixSplitWaveSpeed
    property real cornerRadius: MusicStyle.radiusLarge
    property bool running: false
    property color deckAColor: MusicStyle.colPrimaryContainer
    property color deckBColor: MusicStyle.colTertiaryContainer
    property real phase: 0

    default property alias deckAContent: layerA.data
    property alias deckBContent: layerB.data

    readonly property bool shownOnScreen: root.visible && root.opacity > 0.01 && root.width > 0 && root.height > 0
    readonly property bool mixing: root.progress >= 0 && root.progress <= 1
    readonly property real _u: Math.max(0, Math.min(1, root.progress))
    readonly property real _eased: _u * _u * (3 - 2 * _u)
    readonly property real seamX: root.mixing
        ? (root.width * root.idlePosition - _eased * (root.width * root.idlePosition + root.waveAmplitude * 3))
        : (root.width * root.idlePosition)
    readonly property real activeAmp: (root.mixing && _u < 1 && MusicStyle.animate)
        ? root.waveAmplitude * Math.min(1, _u * 12, (1 - _u) * 12)
        : 0

    FrameAnimation {
        running: root.running && root.mixing && root.shownOnScreen && MusicStyle.animate
        onTriggered: root.phase += frameTime * root.waveSpeed
    }

    // Single ShaderEffect for both Deck A and Deck B fills
    ShaderEffect {
        anchors.fill: parent
        visible: root.shownOnScreen
        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real seamX: root.seamX
        property real amp: root.activeAmp
        property real waveLen: root.waveLength
        property real phase: root.phase
        property real cornerRadius: root.cornerRadius
        property color deckAColor: root.deckAColor
        property color deckBColor: root.deckBColor
        fragmentShader: Qt.resolvedUrl("shaders/mixSplit.frag.qsb")
    }

    // Deck A clipped content (layer enabled only while on screen)
    Item {
        id: layerA
        anchors.fill: parent
        visible: false
        layer.enabled: root.shownOnScreen && layerA.children.length > 0
        layer.smooth: true
    }

    ShaderEffect {
        anchors.fill: parent
        visible: root.shownOnScreen && layerA.children.length > 0
        property variant source: layerA
        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real seamX: root.seamX
        property real amp: root.activeAmp
        property real waveLen: root.waveLength
        property real phase: root.phase
        property real side: 0.0
        fragmentShader: Qt.resolvedUrl("shaders/mixSplitMask.frag.qsb")
    }

    // Deck B clipped content (layer enabled only while on screen)
    Item {
        id: layerB
        anchors.fill: parent
        visible: false
        layer.enabled: root.shownOnScreen && layerB.children.length > 0
        layer.smooth: true
    }

    ShaderEffect {
        anchors.fill: parent
        visible: root.shownOnScreen && layerB.children.length > 0
        property variant source: layerB
        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real seamX: root.seamX
        property real amp: root.activeAmp
        property real waveLen: root.waveLength
        property real phase: root.phase
        property real side: 1.0
        fragmentShader: Qt.resolvedUrl("shaders/mixSplitMask.frag.qsb")
    }
}

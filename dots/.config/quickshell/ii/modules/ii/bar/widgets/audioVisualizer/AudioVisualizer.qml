pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import "Spectrum.js" as Spectrum

Item {
    id: root

    property bool vertical: false
    property bool preview: false
    // Default draws only the spectrum. BarComponent supplies its normal
    // BarGroup, including neighbour joins, insets and transparent mode.
    property int mode: -1
    property color traceColor: Appearance.colors.colOnLayer1
    readonly property alias plot: plate
    readonly property var options: Config.options.bar.audioVisualizer
    readonly property real gain: Math.max(0.25, Math.min(2, options.sensitivity / 100))
    readonly property real thickness: Math.max(12, (vertical ? Appearance.sizes.verticalBarWidth : Appearance.sizes.baseBarHeight) - 8)
    readonly property real span: Math.max(88, Math.min(240, options.lengthPx))
    readonly property bool shown: preview || !options.hideWhenIdle || CavaService.active
    readonly property bool exposed: visible && (Window.window?.visible ?? false) && !GlobalStates.screenLocked
        && (preview || (vertical ? GlobalStates.verticalBarVisibleWidthFor(Screen.name)
                                : GlobalStates.horizontalBarVisibleHeightFor(Screen.name)) > 0)
    readonly property bool listening: exposed && CavaService.active
    readonly property bool example: exposed && preview && !CavaService.active

    implicitWidth: !shown ? 0 : vertical ? thickness : span
    implicitHeight: !shown ? 0 : vertical ? span : thickness
    visible: shown
    Accessible.role: Accessible.Graphic
    Accessible.name: Translation.tr("Audio visualizer")

    // No per-column animations or render clock. Disconnect from the high-rate
    // signal even when auto-hide has only slid the bar off screen.
    property var bands: new Array(16).fill(0)
    property int skipped: 0
    function readFrame(immediate: bool): void {
        if (!listening && !example)
            return;
        const points = example
            ? [10, 30, 70, 140, 210, 480, 900, 600, 360, 240, 120, 100, 50, 35, 80, 120,
               200, 390, 310, 230, 130, 70, 65, 110, 185, 300, 130, 95, 60, 35, 20, 10]
            : CavaService.visualizerPoints;
        if (Spectrum.sample(points, bands, gain, immediate))
            bandsChanged();
    }
    onListeningChanged: readFrame(true)
    onExampleChanged: readFrame(true)
    onGainChanged: readFrame(true)
    Component.onCompleted: readFrame(true)

    Connections {
        target: root.listening ? CavaService : null
        function onVisualizerPointsChanged() {
            if (Appearance.reducedMotion && ++root.skipped < 6)
                return;
            root.skipped = 0;
            root.readFrame(Appearance.reducedMotion);
        }
    }

    // Only playback transitions need a tween. Keep the final frame while
    // folding down to the resting dots, even after Cava clears its list.
    property real reveal: listening || example ? 1 : 0
    Behavior on reveal {
        enabled: root.exposed && !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }

    Item {
        id: plate
        anchors.centerIn: parent
        width: root.span
        height: root.thickness
        rotation: root.vertical ? 90 : 0
        readonly property real inset: root.mode < 0 ? 0 : Math.min(width * 0.14, height * 0.48)

        ShaderEffect {
            id: trace
            anchors.fill: parent
            anchors.leftMargin: plate.inset
            anchors.rightMargin: plate.inset
            visible: GraphicsInfo.api !== GraphicsInfo.Software && status !== ShaderEffect.Error
            readonly property vector2d extent: Qt.vector2d(width, height)
            readonly property color accent: root.traceColor
            readonly property color ink: Appearance.colors.colOnSurface
            readonly property real reveal: root.reveal
            readonly property real mode: root.mode
            function group(i: int): vector4d {
                const b = root.bands;
                return Qt.vector4d(b[i], b[i + 1], b[i + 2], b[i + 3]);
            }
            readonly property vector4d low: group(0)
            readonly property vector4d midLow: group(4)
            readonly property vector4d midHigh: group(8)
            readonly property vector4d high: group(12)
            fragmentShader: Qt.resolvedUrl("shaders/spectrum.frag.qsb")
        }

        // Qt Quick software rendering (or a missing shader): a solid equalizer.
        Repeater {
            model: !trace.visible && root.visible ? 16 : 0
            Rectangle {
                required property int index
                readonly property real pitch: trace.width / 16
                width: Math.min(pitch * 0.64, plate.height * 0.18)
                height: width + (plate.height * 0.73 - width) * root.bands[index] * root.reveal
                x: plate.inset + (index + 0.5) * pitch - width / 2
                anchors.verticalCenter: parent.verticalCenter
                radius: width / 2
                color: root.traceColor
            }
        }
    }
}

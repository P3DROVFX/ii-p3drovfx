pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common

/**
 * Material 3 Expressive wavy progress bar (matching ui.tsx:WavyBar).
 *
 * Uses scene-graph QtQuick.Shapes (0 Canvas bitmap allocation).
 * Amplitude smoothly flattens to 0 when paused/done (`running: false`),
 * and wave sliding runs ONLY while `running && visible && !Appearance.reducedMotion`.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property real value: 0.0
    property bool running: true
    property bool eased: true          // false: `value` is moving smoothly already
    property real strokeWidth: 4
    property real wavelength: 22
    property real amplitude: 3
    property color indicatorColor: Appearance.colors.colPrimary
    property color trackColor: Appearance.colors.colSurfaceContainerHighest

    readonly property real clampedValue: Math.max(0, Math.min(1, root.value))
    property real displayValue: clampedValue
    property real _effAmp: root.running ? root.amplitude : 0

    implicitHeight: 14
    implicitWidth: 160

    Behavior on displayValue {
        enabled: root.eased && !Appearance.reducedMotion
        NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
    }

    Behavior on _effAmp {
        enabled: !Appearance.reducedMotion
        NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
    }

    // Remaining track line (starts 8px after indicator tip)
    Rectangle {
        visible: (root.width - x) > 4
        x: Math.min(root.width, root.width * root.displayValue + 8)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, root.width - x)
        height: root.strokeWidth
        radius: height / 2
        color: root.trackColor
    }

    // End cap dot
    Rectangle {
        visible: root.displayValue < 0.99
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: root.strokeWidth
        height: root.strokeWidth
        radius: width / 2
        color: root.indicatorColor
    }

    // Clipped wavy indicator strip
    Item {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(0, root.width * root.displayValue)
        clip: true

        Shape {
            id: waveShape
            width: Math.max(120, root.width + root.wavelength * 2)
            height: root.height
            preferredRendererType: Shape.CurveRenderer

            NumberAnimation on x {
                from: 0
                to: -root.wavelength
                duration: 900
                loops: Animation.Infinite
                running: root.running && root.visible && !Appearance.reducedMotion && root.displayValue > 0.005
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: root.indicatorColor
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin

                PathSvg {
                    path: {
                        const w = Math.ceil(waveShape.width);
                        const mid = root.height / 2.0;
                        const amp = root._effAmp;
                        const wl = Math.max(8, root.wavelength);
                        const twoPi = Math.PI * 2.0;
                        let s = "";
                        for (let px = 0; px <= w; px += 3) {
                            const py = mid + amp * Math.sin((px / wl) * twoPi);
                            s += (px === 0 ? "M" : "L") + px + " " + py.toFixed(2);
                        }
                        return s;
                    }
                }
            }
        }
    }
}

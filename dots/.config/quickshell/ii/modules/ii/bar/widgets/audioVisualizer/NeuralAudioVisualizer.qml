pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

AudioVisualizer {
    id: root

    property string variant: options.neuralVariant
    mode: variant === "wave" ? 1 : variant === "dots" ? 2 : 0
    traceColor: Appearance.colors.colPrimary

    // Use the bar's normal surface with a primary tint. Its opaque base
    // lets the shader handle coverage and feather only the lit corners.
    readonly property color base: ColorUtils.mix(Appearance.colors.colLayer1Base, Appearance.colors.colPrimary, 0.84)

    NeuralSurface {
        id: light
        parent: root.plot
        z: -1
        isButton: 1
        margin: 4
        diffusion: 1.9
        radius: Config.options.bar.barGroupStyle === 1 ? Appearance.rounding.windowRounding : Appearance.rounding.full
        surface: root.base
        accent: Appearance.colors.colPrimary
        ink: Appearance.colors.colOnSurface
        lights: Qt.vector4d(0.05, 0.22, 0.93, 0.84)
        emphasis: root.reveal * 0.55
    }

    Rectangle {
        parent: root.plot
        anchors.fill: parent
        z: -1
        radius: light.radius
        visible: !light.visible
        color: root.base
    }
}

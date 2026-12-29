pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.quickToggles.androidStyle.neural

// Each cell follows the pointer independently, with quieter ink than the
// buttons. Leave the clock directly on the main card.
NeuralInset {
    id: root
    readonly property bool lifted: hover.hovered && !Appearance.reducedMotion
    readonly property point pointer: hover.point.position

    radius: Appearance.rounding.large
    fill: ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, light, Appearance.m3colors.darkmode ? 0.954 : 0.943)
    ink: ColorUtils.mix(fill, light, 0.62)
    HoverHandler { id: hover }
}

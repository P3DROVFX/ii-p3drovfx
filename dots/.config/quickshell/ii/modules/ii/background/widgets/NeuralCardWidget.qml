import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/*
 * The base of the Neural Expressive widgets: ExpressiveCardWidget's options,
 * size and lock behaviour over a lit NeuralCard in the widget colour scheme.
 * Children sit on the card and lay out in design units.
 */
ExpressiveCardWidget {
    id: root

    readonly property bool useSchemeBackground: root.options?.useSchemeBackground ?? false
    readonly property bool standard: WidgetColorScheme.currentScheme === "default" && !root.useSchemeBackground
    colText: root.standard ? Appearance.colors.colOnSurface : WidgetColorScheme.textColorOnBg
    readonly property color colAccent: WidgetColorScheme.accentColor
    // Not WidgetColorScheme.onAccentColor: QML reads that name as a signal
    // handler and never runs its binding.
    readonly property color colOnAccent: WidgetColorScheme.getOnAccentColor(WidgetColorScheme.currentScheme)

    // Small tags and icons on the card. Some schemes have an accent too close
    // to their own background to write with.
    readonly property color colTag: root.standard ? root.colAccent : root.colText

    default property alias cardContent: neuralCard.data
    readonly property alias neuralCard: neuralCard

    // Rounded title type at a chosen weight and width.
    function titleAxes(weight: real, width: real): var {
        return Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: weight, wdth: width });
    }

    showCard: false

    StyledRectangularShadow {
        target: neuralCard
        visible: (Config.options.background.widgets.enableShadows ?? true) && neuralCard.colSurface.a >= 0.99
        opacity: neuralCard.colSurface.a
    }

    NeuralCard {
        id: neuralCard
        anchors.fill: parent
        colSurface: root.options?.showBackground === false ? "transparent"
            : WidgetColorScheme.tintBackground(!root.standard ? WidgetColorScheme.cardBgColor
            : Appearance.m3colors.darkmode
                ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, root.colAccent, 0.90)
                : ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, root.colAccent, 0.94))
        colLight: Appearance.m3colors.darkmode ? ColorUtils.mix(root.colOnAccent, root.colAccent, 0.78) : root.colAccent
        colDots: Appearance.m3colors.darkmode ? root.colAccent : root.colOnAccent
        sideFade: 12
    }
}

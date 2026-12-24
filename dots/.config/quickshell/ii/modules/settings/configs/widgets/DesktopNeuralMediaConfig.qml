import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.media

ContentPage {
    id: root
    forceWidth: false
    signal goBack()

    property bool fade: false
    property bool tall: false
    property bool square: false
    readonly property var options: fade ? Config.options.background.widgets.media_neural_fade
                                        : tall ? Config.options.background.widgets.media_neural_tall
                                               : square ? Config.options.background.widgets.media_neural_square
                                                        : Config.options.background.widgets.media_neural

    RowLayout {
        spacing: 12

        RippleButton {
            implicitWidth: implicitHeight
            implicitHeight: 40
            topLeftRadius: Appearance.rounding.full
            topRightRadius: Appearance.rounding.full
            bottomLeftRadius: Appearance.rounding.full
            bottomRightRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive

            MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSecondaryContainer
            }

            onClicked: root.goBack()
        }

        StyledText {
            text: root.fade ? Translation.tr("Neural Fade (2x1)")
                : root.tall ? Translation.tr("Neural Media (1x2)")
                : root.square ? Translation.tr("Neural Media (1x1)")
                : Translation.tr("Neural Media (2x1)")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: preview.implicitHeight * preview.scale + 44

        Component { id: original; NeuralMediaWidget { isPreview: true } }
        Component { id: backdrop; NeuralFadeMediaWidget { isPreview: true } }
        Component { id: portrait; NeuralTallMediaWidget { isPreview: true } }
        Component { id: tile; NeuralSquareMediaWidget { isPreview: true } }

        Loader {
            id: preview
            anchors.centerIn: parent
            sourceComponent: root.fade ? backdrop : root.tall ? portrait : root.square ? tile : original
            scale: Math.min(1, Math.max(0, parent.width - 44) / Math.max(1, implicitWidth), root.tall ? 460 / Math.max(1, implicitHeight) : 1)
        }
    }

    ConfigSlider {
        buttonIcon: "aspect_ratio"
        text: Translation.tr("Widget Size")
        value: root.options.widgetSize
        from: 50
        to: 200
        stepSize: 10
        onValueChanged: root.options.widgetSize = value
    }

    ConfigSwitch {
        buttonIcon: "palette"
        text: Translation.tr("Dynamic album colors")
        checked: root.options.dynamicAlbumColors
        onCheckedChanged: root.options.dynamicAlbumColors = checked
    }

    ConfigSwitch {
        visible: root.tall || root.square
        buttonIcon: "format_color_fill"
        text: Translation.tr("Use color scheme background")
        checked: (root.tall || root.square) && root.options.useSchemeBackground
        onCheckedChanged: if (root.tall || root.square) root.options.useSchemeBackground = checked
    }

    ConfigRow {
        visible: !root.fade
        uniform: true

        ConfigSwitch {
            buttonIcon: "label"
            text: Translation.tr("Player tag")
            checked: !root.fade && root.options.showPlayerChip
            onCheckedChanged: if (!root.fade) root.options.showPlayerChip = checked
        }
        ConfigSwitch {
            buttonIcon: "timer"
            text: Translation.tr("Times")
            checked: !root.fade && root.options.showTimes
            onCheckedChanged: if (!root.fade) root.options.showTimes = checked
        }
    }
}

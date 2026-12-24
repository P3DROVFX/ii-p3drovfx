import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.clock

ContentPage {
    id: root
    forceWidth: false
    signal goBack()

    property bool tall: false
    readonly property var options: tall ? Config.options.background.widgets.clock_neural_tall
                                        : Config.options.background.widgets.clock_neural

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
            text: root.tall ? Translation.tr("Neural Clock (1x2)") : Translation.tr("Neural Clock (2x1)")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: preview.implicitHeight * preview.scale + 44

        Component { id: wide; NeuralClockWidget { isPreview: true } }
        Component { id: portrait; NeuralTallClockWidget { isPreview: true } }

        Loader {
            id: preview
            anchors.centerIn: parent
            sourceComponent: root.tall ? portrait : wide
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
        buttonIcon: "format_color_fill"
        text: Translation.tr("Use color scheme background")
        checked: root.options.useSchemeBackground
        onCheckedChanged: root.options.useSchemeBackground = checked
    }

    ConfigRow {
        uniform: true

        ConfigSwitch {
            buttonIcon: "calendar_today"
            text: Translation.tr("Show date")
            checked: root.options.showDate
            onCheckedChanged: root.options.showDate = checked
        }

        ConfigSwitch {
            buttonIcon: "timer"
            text: Translation.tr("Show seconds")
            checked: root.options.showSeconds
            onCheckedChanged: root.options.showSeconds = checked
        }
    }
}

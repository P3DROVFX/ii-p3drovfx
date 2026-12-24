import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.DateWidget

ContentPage {
    id: root
    forceWidth: false
    signal goBack()

    property bool square: false
    readonly property var options: square ? Config.options.background.widgets.calendar_neural_square
                                        : Config.options.background.widgets.calendar_neural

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
            text: root.square ? Translation.tr("Neural Calendar (1x1)") : Translation.tr("Neural Calendar (2x1)")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: preview.implicitHeight * preview.scale + 44

        Component { id: wide; NeuralCalendarWidget { isPreview: true } }
        Component { id: compact; NeuralSquareCalendarWidget { isPreview: true } }

        Loader {
            id: preview
            anchors.centerIn: parent
            sourceComponent: root.square ? compact : wide
            scale: Math.min(1, Math.max(0, parent.width - 44) / Math.max(1, implicitWidth))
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

    ConfigSwitch {
        buttonIcon: "event"
        text: Translation.tr("Show events")
        checked: root.options.showEvents
        onCheckedChanged: root.options.showEvents = checked
    }
}

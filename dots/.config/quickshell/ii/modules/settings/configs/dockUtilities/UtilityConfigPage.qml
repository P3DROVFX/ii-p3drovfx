import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The frame of a utility widget's options page: back button, title, and the
 * page's sections as content. Options use the original config components
 * (ConfigSwitch, ConfigSelectionArray, ConfigSpinBox…) with their tooltips.
 */
Item {
    id: root
    anchors.fill: parent

    property bool showBackButton: false
    signal goBack()
    property string title: ""
    property string nativeKind: ""
    property string utilityKind: ""
    readonly property var shapeConfig: root.nativeKind === "overview" ? null
        : root.nativeKind ? Config.options.dock.widgetShapes
        : root.utilityKind ? Config.options.dock.utilities[root.utilityKind] : null
    readonly property string shapeKey: root.nativeKind || "squareShape"
    default property alias content: page.contentData
    // For a host that draws this page in a card (the dock's Edit Mode menu):
    // the height it needs, and the padding under the last control.
    readonly property alias flickable: page.flickable
    property alias bottomContentPadding: page.bottomContentPadding

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false

        RowLayout {
            visible: root.showBackButton
            spacing: 12

            RippleButton {
                implicitWidth: implicitHeight
                implicitHeight: 40
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                onClicked: root.goBack()

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            StyledText {
                text: root.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.family: Appearance.font.family.title
                color: Appearance.colors.colOnLayer0
            }
        }

        WidgetColorsSection {
            kind: root.nativeKind || root.utilityKind
        }

        Loader {
            Layout.fillWidth: true
            active: !!root.shapeConfig
            visible: active
            sourceComponent: ContentSection {
                title: Translation.tr("Shape")
                icon: "category"
                tooltip: Translation.tr("Choose a shape for this widget. Default restores its original appearance.")

                ShapePicker {
                    Layout.fillWidth: true
                    allowDefault: true
                    current: root.shapeConfig?.[root.shapeKey] ?? ""
                    onPicked: name => root.shapeConfig[root.shapeKey] = name
                }
            }
        }
    }
}

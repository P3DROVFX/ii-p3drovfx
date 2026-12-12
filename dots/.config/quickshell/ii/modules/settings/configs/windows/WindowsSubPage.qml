import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    required property string title
    property bool showBackButton: false
    signal goBack()

    RowLayout {
        visible: root.showBackButton
        spacing: 12
        RippleButton {
            implicitWidth: 40
            implicitHeight: 40
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colBackgroundActive: Appearance.colors.colSecondaryContainerActive
            Accessible.name: Translation.tr("Back")
            onClicked: root.goBack()
            MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: 22
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
        StyledText {
            text: root.title
            font.family: Appearance.font.family.title
            font.variableAxes: Appearance.font.variableAxes.titleRounded
            font.pixelSize: Appearance.font.pixelSize.huge
            color: Appearance.colors.colOnLayer0
        }
    }
}

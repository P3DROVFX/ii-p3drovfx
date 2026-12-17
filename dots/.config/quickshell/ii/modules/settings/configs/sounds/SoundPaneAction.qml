import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/** A tonal pill action in a pane header: icon + label, icon-only when `compact`. */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property bool compact: false

    implicitHeight: 36
    implicitWidth: root.compact ? implicitHeight : actionRow.implicitWidth + 28
    buttonRadius: height / 2
    buttonRadiusPressed: Appearance.rounding.small
    colBackground: Appearance.colors.colSecondaryContainer
    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: Appearance.colors.colSecondaryContainerActive
    colRipple: Appearance.colors.colSecondaryContainerActive
    Accessible.name: root.label

    contentItem: Item {
        RowLayout {
            id: actionRow
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                text: root.symbol
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSecondaryContainer
            }
            StyledText {
                visible: !root.compact
                text: root.label
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
    }
}

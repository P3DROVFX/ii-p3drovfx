import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * A tonal pill action in a pane header: icon + label, icon-only when `compact`.
 * `primary` is the one emphasised action of a block; `danger` deletes something.
 */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property bool compact: false
    property bool primary: false
    property bool danger: false

    readonly property color colContent: root.danger ? Appearance.colors.colOnErrorContainer
        : root.primary ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

    implicitHeight: 36
    implicitWidth: root.compact ? implicitHeight : actionRow.implicitWidth + 28
    buttonRadius: height / 2
    buttonRadiusPressed: Appearance.rounding.small
    colBackground: root.danger ? Appearance.colors.colErrorContainer
        : root.primary ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
    colBackgroundHover: root.danger ? Appearance.colors.colErrorContainerHover
        : root.primary ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: root.danger ? Appearance.colors.colErrorContainerActive
        : root.primary ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
    colRipple: root.colBackgroundActive
    Accessible.name: root.label

    contentItem: Item {
        RowLayout {
            id: actionRow
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                text: root.symbol
                iconSize: Appearance.font.pixelSize.larger
                color: root.colContent
            }
            StyledText {
                visible: !root.compact
                text: root.label
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: root.colContent
            }
        }
    }
}

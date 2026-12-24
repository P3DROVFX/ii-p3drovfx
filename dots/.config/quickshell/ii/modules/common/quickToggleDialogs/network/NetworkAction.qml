import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: action

    property string symbol
    property bool primary: false
    property bool destructive: false
    readonly property color ink: destructive ? Appearance.colors.colOnErrorContainer
        : primary ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

    padding: 0
    implicitHeight: 40
    implicitWidth: text ? Math.max(40, label.implicitWidth + (primary ? 48 : 32)) : 40
    buttonRadius: Appearance.rounding.full
    buttonRadiusPressed: Appearance.rounding.small
    colBackground: destructive ? Appearance.colors.colErrorContainer
        : primary ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
    colBackgroundHover: destructive ? Appearance.colors.colErrorContainerHover
        : primary ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: destructive ? Appearance.colors.colErrorContainerActive
        : primary ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
    colRipple: colBackgroundActive

    contentItem: Item {
        RowLayout {
            id: label
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol {
                visible: !!action.symbol
                text: action.symbol
                iconSize: 20
                color: action.ink
            }
            StyledText {
                visible: !!action.text
                text: action.text
                font.variableAxes: ({ "wght": 600 })
                color: action.ink
            }
        }
    }
}

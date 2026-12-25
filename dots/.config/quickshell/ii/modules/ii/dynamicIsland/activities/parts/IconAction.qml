import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/** A square of a card's button row: a glyph, its name in the tooltip. Something it switched on lights it and squares it. */
NeuralButton {
    id: action
    property string hint: ""
    property bool on: false

    width: 52
    height: 52
    minimumWidth: 0
    horizontalPadding: 0
    iconSize: 24
    materialIcon: ""
    buttonRadius: action.on ? Appearance.rounding.normal : action.height / 2
    colText: action.on ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
    colBackground: action.on ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
    colBackgroundHover: action.on ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: action.on ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
    Accessible.name: action.hint
    StyledToolTip {
        text: action.hint
    }
}

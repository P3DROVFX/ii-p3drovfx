import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/// The hub's button: a pill with an icon and a label. `prominent` is for the one main action.
RippleButtonWithIcon {
    id: root

    property bool prominent: false

    implicitHeight: 40
    horizontalPadding: 16
    buttonRadius: Appearance.rounding.full
    buttonRadiusPressed: Appearance.rounding.small
    colBackground: root.prominent ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
    colBackgroundHover: root.prominent ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
    colRipple: root.prominent ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
    colText: root.prominent ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
    opacity: root.enabled ? 1 : 0.4
}

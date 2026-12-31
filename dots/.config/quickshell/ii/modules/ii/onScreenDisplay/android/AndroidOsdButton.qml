import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * One 40 px button of the pill. Selected it is a filled circle, otherwise a rounded square, as
 * the Pixel's ringer options; `plain` drops the resting fill (the "more" button).
 */
RippleButton {
    id: root

    property string iconName: ""
    property string tooltip: ""
    property bool plain: false
    readonly property bool leftSide: Config.options.osd.position === "left"

    implicitWidth: AndroidOsdStyle.buttonSize
    implicitHeight: AndroidOsdStyle.buttonSize
    buttonRadius: (toggled || plain) ? AndroidOsdStyle.pill(height) : AndroidOsdStyle.optionRadius
    colBackground: plain ? "transparent" : AndroidOsdStyle.track
    colBackgroundHover: AndroidOsdStyle.hover
    colBackgroundActive: AndroidOsdStyle.press
    colRipple: AndroidOsdStyle.press
    colBackgroundToggled: Appearance.colors.colPrimary
    colBackgroundToggledHover: Appearance.colors.colPrimaryHover
    colBackgroundToggledActive: Appearance.colors.colPrimaryActive
    colRippleToggled: Appearance.colors.colPrimaryActive

    readonly property color contentColor: toggled ? Appearance.colors.colOnPrimary
        : plain ? Appearance.colors.colPrimary : AndroidOsdStyle.trackContent

    contentItem: Item {
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.iconName
            iconSize: AndroidOsdStyle.iconSize
            fill: root.toggled ? 1 : 0
            color: root.contentColor
        }
    }

    // Beside the pill: above the button it covered the ringer option next to it.
    StyledToolTip {
        x: root.leftSide ? root.width + AndroidOsdStyle.gap * 2 : -width - AndroidOsdStyle.gap * 2
        y: (root.height - height) / 2
        text: root.tooltip
        extraVisibleCondition: root.tooltip !== "" && root.hovered
    }
}

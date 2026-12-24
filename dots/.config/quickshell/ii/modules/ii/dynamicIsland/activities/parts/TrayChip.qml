import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/** A small action, or another live thing, at the foot of a live card. Round until the pointer squares it. */
RippleButton {
    id: chip
    property string symbol: ""
    property string label: ""
    /** Something counting: its digits hold their columns. */
    property bool counting: false
    readonly property real contentRowWidth: row.implicitWidth
    property color colText: chip.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface

    implicitHeight: 36
    implicitWidth: Math.max(chip.implicitHeight, chip.label === "" ? 0 : row.implicitWidth + 26)
    buttonRadius: chip.hovered || chip.toggled ? Appearance.rounding.small : chip.height / 2
    buttonRadiusPressed: Appearance.rounding.verysmall
    // The island is translucent: the theme's hover step is a whisper on it.
    colBackground: Appearance.colors.colSurfaceContainerHighest
    colBackgroundHover: ColorUtils.mix(chip.colBackground, Appearance.colors.colOnSurface, 0.86)
    colBackgroundActive: ColorUtils.mix(chip.colBackground, Appearance.colors.colOnSurface, 0.74)
    colRipple: chip.colBackgroundActive
    animationsEnabled: !Appearance.reducedMotion
    Accessible.name: chip.label

    Behavior on implicitWidth {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(chip)
    }

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol {
                visible: chip.symbol !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.symbol
                iconSize: chip.label === "" ? 22 : 18
                fill: 1
                color: chip.colText
            }
            StyledText {
                visible: chip.label !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.label
                font.pixelSize: Appearance.font.pixelSize.normal
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
                font.features: chip.counting ? ({ "tnum": 1 }) : ({})
                color: chip.colText
            }
        }
    }
}

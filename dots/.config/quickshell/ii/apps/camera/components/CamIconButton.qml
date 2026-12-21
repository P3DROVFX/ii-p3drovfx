import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * Round 44×44 icon button (tonal | transparent | high | toggled).
 */
RippleButton {
    id: root

    property string symbol: ""
    property string tooltip: ""
    property string variant: "tonal"        // tonal | transparent | onHi
    property real size: CameraStyle.control
    property real iconSize: CameraStyle.iconButtonIcon
    property bool filled: false

    readonly property color colBase: variant === "tonal" ? CameraStyle.colSecondaryContainer
        : variant === "onHi" ? CameraStyle.colSurfaceHigh
        : "transparent"
    readonly property color colBaseHover: variant === "tonal" ? CameraStyle.colSecondaryContainerHover
        : variant === "onHi" ? CameraStyle.colSurfaceHighHover
        : CameraStyle.colSurfaceHighestHover
    readonly property color colBaseActive: variant === "tonal" ? CameraStyle.colSecondaryContainerActive
        : variant === "onHi" ? CameraStyle.colSurfaceHighActive
        : CameraStyle.colSurfaceHighestActive
    readonly property color colIcon: root.toggled ? CameraStyle.colOnPrimary
        : variant === "tonal" ? CameraStyle.colOnSecondaryContainer
        : CameraStyle.colOnSurface

    focusPolicy: Qt.NoFocus
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    implicitWidth: root.size
    implicitHeight: root.size
    buttonRadius: CameraStyle.pill(root.size)
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.colBase
    colBackgroundHover: root.colBaseHover
    colRipple: root.colBaseActive
    colBackgroundToggled: CameraStyle.colPrimary
    colBackgroundToggledHover: CameraStyle.colPrimaryHover
    colRippleToggled: CameraStyle.colPrimaryActive
    opacity: root.enabled ? 1 : 0.38
    scale: root.down && root.enabled ? 0.95 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    contentItem: Item {
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: root.iconSize
            fill: root.filled || root.toggled ? 1 : 0
            color: root.colIcon

            Behavior on color {
                animation: CameraStyle.motionFast.colorAnimation.createObject(this)
            }
        }
    }

    StyledToolTip {
        text: root.tooltip
        extraVisibleCondition: root.tooltip.length > 0 && root.hovered
    }
}

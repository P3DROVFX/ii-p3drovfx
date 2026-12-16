import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * QuickBar pill toggle: 44×44 circle when off (or icon-only), expands smoothly
 * with padLeft 10 / padRight 14 and gap 4 when on with a label ("3s", "×5").
 */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property bool active: false
    property bool compact: false
    property string tooltip: ""

    readonly property bool showLabel: root.active && root.label.length > 0 && !root.compact
    readonly property int targetWidth: root.showLabel
        ? Math.max(CameraStyle.control, row.implicitWidth + 10 + 14)
        : CameraStyle.control

    focusPolicy: Qt.NoFocus
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    implicitHeight: CameraStyle.control
    implicitWidth: root.targetWidth
    buttonRadius: CameraStyle.pill(CameraStyle.control)
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.active ? CameraStyle.colSecondaryContainer : "transparent"
    colBackgroundHover: root.active ? CameraStyle.colSecondaryContainerHover : CameraStyle.colSurfaceHighestHover
    colRipple: root.active ? CameraStyle.colSecondaryContainerActive : CameraStyle.colSurfaceHighestActive
    scale: root.down && root.enabled ? 0.95 : 1.0

    Behavior on implicitWidth {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    contentItem: Item {
        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: root.showLabel ? 4 : 0

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: root.symbol
                iconSize: CameraStyle.iconButtonIcon
                fill: root.active ? 1 : 0
                color: root.active ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
            }

            StyledText {
                visible: root.showLabel
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: root.label
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.DemiBold
                color: root.active ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
            }
        }
    }

    StyledToolTip {
        text: root.tooltip
        extraVisibleCondition: root.tooltip.length > 0 && root.hovered
    }
}

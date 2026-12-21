import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * Base labelled button for ii Camera.
 * Enforces strict horizontal + vertical centering (IMPLEMENTATION_PLAN.md §8.1):
 * icon + text are a single centered RowLayout inside zeroed RippleButton paddings.
 */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property bool symbolFilled: false
    property string variant: "tonal"       // filled | tonal | high | text | outline | onHi
    property bool danger: false
    property int padLeft: symbol.length > 0 ? 18 : 22
    property int padRight: 22
    property int gap: 8
    property int iconSize: CameraStyle.buttonIcon
    property int textSize: CameraStyle.textBody
    property int textWeight: Font.DemiBold
    property int fixedHeight: CameraStyle.control
    property string tooltip: ""

    readonly property color colContainer: variant === "filled" ? CameraStyle.colPrimary
        : variant === "tonal" ? CameraStyle.colSecondaryContainer
        : variant === "high" ? CameraStyle.colSurfaceHighest
        : variant === "onHi" ? CameraStyle.colSurfaceHigh
        : "transparent"
    readonly property color colContainerHover: variant === "filled" ? CameraStyle.colPrimaryHover
        : variant === "tonal" ? CameraStyle.colSecondaryContainerHover
        : variant === "high" ? CameraStyle.colSurfaceHighestHover
        : variant === "onHi" ? CameraStyle.colSurfaceHighHover
        : CameraStyle.colSurfaceHighestHover
    readonly property color colContainerActive: variant === "filled" ? CameraStyle.colPrimaryActive
        : variant === "tonal" ? CameraStyle.colSecondaryContainerActive
        : variant === "high" ? CameraStyle.colSurfaceHighestActive
        : variant === "onHi" ? CameraStyle.colSurfaceHighActive
        : CameraStyle.colSurfaceHighestActive
    readonly property color colContent: danger ? CameraStyle.colError
        : variant === "filled" ? CameraStyle.colOnPrimary
        : variant === "tonal" ? CameraStyle.colOnSecondaryContainer
        : variant === "text" ? CameraStyle.colPrimary
        : CameraStyle.colOnSurface

    focusPolicy: Qt.NoFocus
    colBackground: root.colContainer
    colBackgroundHover: root.colContainerHover
    colRipple: root.colContainerActive
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    implicitHeight: root.fixedHeight
    implicitWidth: row.implicitWidth + root.padLeft + root.padRight
    buttonRadius: CameraStyle.pill(root.fixedHeight)
    buttonRadiusPressed: CameraStyle.radiusSmall
    opacity: root.enabled ? 1 : 0.38
    scale: root.down && root.enabled ? 0.95 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    // Dashed outline for variant === "outline" (e.g. "Reset to Defaults")
    Canvas {
        id: dashedOutline
        anchors.fill: parent
        visible: root.variant === "outline"
        z: 2
        property color strokeColor: CameraStyle.colOutline
        property real cornerRadius: root.buttonRadius
        onStrokeColorChanged: requestPaint()
        onCornerRadiusChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (width < 4 || height < 4)
                return;
            const lw = 1.5;
            const half = lw / 2;
            const w = width - lw;
            const h = height - lw;
            const r = Math.min(cornerRadius, w / 2, h / 2);
            ctx.save();
            ctx.strokeStyle = strokeColor;
            ctx.lineWidth = lw;
            ctx.setLineDash([5, 4]);
            ctx.beginPath();
            ctx.moveTo(half + r, half);
            ctx.lineTo(half + w - r, half);
            ctx.arcTo(half + w, half, half + w, half + r, r);
            ctx.lineTo(half + w, half + h - r);
            ctx.arcTo(half + w, half + h, half + w - r, half + h, r);
            ctx.lineTo(half + r, half + h);
            ctx.arcTo(half, half + h, half, half + h - r, r);
            ctx.lineTo(half, half + r);
            ctx.arcTo(half, half, half + r, half, r);
            ctx.closePath();
            ctx.stroke();
            ctx.restore();
        }
    }

    contentItem: Item {
        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: root.gap

            MaterialSymbol {
                visible: root.symbol.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: root.symbol
                iconSize: root.iconSize
                fill: root.symbolFilled ? 1 : 0
                color: root.colContent
            }

            StyledText {
                visible: root.label.length > 0
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: root.label
                font.family: CameraStyle.fontMain
                font.pixelSize: root.textSize
                font.weight: root.textWeight
                color: root.colContent
            }
        }
    }

    StyledToolTip {
        text: root.tooltip
        extraVisibleCondition: root.tooltip.length > 0 && root.hovered
    }
}

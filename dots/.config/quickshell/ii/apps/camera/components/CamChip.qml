import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * Filter / selection chip (h 44, radius 14, pad 16, gap 6).
 * Selected: SecondaryContainer (`sc`/`onsc`). Unselected: dashed `ol` 1.5 px outline.
 */
RippleButton {
    id: root

    property string label: ""
    property string symbol: ""
    property bool showCheck: true
    property bool selected: false

    readonly property string effectiveSymbol: root.symbol.length > 0
        ? root.symbol
        : (root.selected && root.showCheck ? "check" : "")

    focusPolicy: Qt.NoFocus
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    implicitHeight: CameraStyle.control
    implicitWidth: row.implicitWidth + 32
    buttonRadius: CameraStyle.chipRadius
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.selected ? CameraStyle.colSecondaryContainer : "transparent"
    colBackgroundHover: root.selected ? CameraStyle.colSecondaryContainerHover : CameraStyle.colSurfaceHighestHover
    colRipple: root.selected ? CameraStyle.colSecondaryContainerActive : CameraStyle.colSurfaceHighestActive
    opacity: root.enabled ? 1 : 0.38
    scale: root.down && root.enabled ? 0.95 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    Canvas {
        anchors.fill: parent
        visible: !root.selected
        z: 2
        property color strokeColor: CameraStyle.colOutline
        onStrokeColorChanged: requestPaint()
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
            const r = Math.min(CameraStyle.chipRadius, w / 2, h / 2);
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
            spacing: 6

            MaterialSymbol {
                visible: root.effectiveSymbol.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: root.effectiveSymbol
                iconSize: CameraStyle.chipIcon
                fill: root.symbol.length > 0 && root.selected ? 1 : 0
                color: root.selected ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.maximumWidth: Math.max(24, root.width - 28 - (root.effectiveSymbol.length > 0 ? (CameraStyle.chipIcon + 6) : 0))
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.label
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.Medium
                color: root.selected ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
            }
        }
    }
}

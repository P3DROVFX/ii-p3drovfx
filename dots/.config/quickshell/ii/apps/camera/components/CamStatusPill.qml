import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera

/**
 * Phone connection status pill in the app bar (IMPLEMENTATION_PLAN.md §6.6).
 * Connected:    tc / ontc, smartphone FILL 1 + "<phoneName> · Connected"
 * Disconnected: transparent + dashed ol 1.5 px, colSubtext, mobile_off + "Phone not connected"
 */
RippleButton {
    id: root

    property bool connected: false
    property string phoneName: ""

    readonly property string labelText: root.connected
        ? Translation.tr("%1 · Connected").arg(root.phoneName.length > 0 ? root.phoneName : Translation.tr("Phone"))
        : Translation.tr("Phone not connected")

    focusPolicy: Qt.NoFocus
    leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
    implicitHeight: CameraStyle.control
    implicitWidth: row.implicitWidth + 14 + 18
    buttonRadius: CameraStyle.pill(CameraStyle.control)
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.connected ? CameraStyle.colTertiaryContainer : "transparent"
    colBackgroundHover: root.connected ? CameraStyle.colTertiaryContainerHover : CameraStyle.colSurfaceHighestHover
    colRipple: root.connected ? CameraStyle.colTertiaryContainerActive : CameraStyle.colSurfaceHighestActive
    scale: down ? 0.95 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    Canvas {
        anchors.fill: parent
        visible: !root.connected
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
            const r = Math.min(CameraStyle.pill(CameraStyle.control), w / 2, h / 2);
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
            spacing: 8

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: root.connected ? "smartphone" : "mobile_off"
                iconSize: CameraStyle.buttonIcon
                fill: root.connected ? 1 : 0
                color: root.connected ? CameraStyle.colOnTertiaryContainer : CameraStyle.colSubtext
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: root.labelText
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.DemiBold
                color: root.connected ? CameraStyle.colOnTertiaryContainer : CameraStyle.colSubtext
            }
        }
    }
}

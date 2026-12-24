pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A connected Bluetooth device, as a pill: its glyph, and its battery in figures while it
 * is in front. Behind another bubble the glyph alone, red when the battery is low.
 */
Item {
    id: pill
    required property var host

    readonly property bool phone: pill.host.activityId === "btPhone"
    property int percent: pill.phone ? (EarbudsControlService.primaryBatteryPercent(BluetoothStatus.phoneDevice) ?? -1)
        : EarbudsControlService.glancePercent
    readonly property bool known: pill.percent >= 0
    readonly property bool low: pill.known && pill.percent <= 15
    readonly property bool wide: pill.known && !pill.host.compact
    readonly property real markerInset: Math.max(3, Math.round(pill.host.diameter * 0.14))
    readonly property real markerSize: pill.host.diameter - 2 * pill.markerInset
    readonly property real preferredWidth: !pill.known ? pill.host.diameter
        : Math.round(pill.markerInset + pill.markerSize + 6 + number.implicitWidth + pill.host.endPadding + 2)
    readonly property var heroItems: [marker]

    MaterialShapeWrappedMaterialSymbol {
        id: marker
        x: pill.markerInset
        anchors.verticalCenter: parent.verticalCenter
        shape: pill.phone ? MaterialShape.Shape.Square : MaterialShape.Shape.Circle
        implicitSize: pill.markerSize
        iconSize: Math.round(pill.markerSize * 0.68)
        padding: 2
        text: pill.phone ? "smartphone" : "headphones"
        color: pill.low ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
        colSymbol: pill.low ? Appearance.m3colors.m3onError : Appearance.colors.colOnPrimary
    }
    StyledText {
        id: number
        anchors.verticalCenter: parent.verticalCenter
        readonly property real from: pill.markerInset + pill.markerSize
        x: number.from + (pill.preferredWidth - number.from - pill.markerInset - number.implicitWidth) / 2
        text: pill.percent + "%"
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
        font.features: ({ "tnum": 1 })
        color: pill.low ? Appearance.m3colors.m3error : pill.host.colText
        opacity: pill.wide ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(number)
        }
    }
}

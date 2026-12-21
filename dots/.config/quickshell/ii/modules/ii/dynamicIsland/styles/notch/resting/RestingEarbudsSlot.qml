pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: earbudsSlot
sideId: "earbuds"
contentWidth: earbudsGlance.implicitWidth

Row {
    id: earbudsGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2
    readonly property int iconSize: Math.round(face.glanceSize * 0.66)

    // The user's device picture (Settings → Bluetooth device images, then
    // built-in art by MAC/name) when there is one; the headphones glyph
    // otherwise. Row lays out visible children only, so they never stack.
    Image {
        id: earbudImage
        anchors.verticalCenter: parent.verticalCenter
        source: EarbudsControlService.glanceDevice
            ? BluetoothDeviceImages.sourceFor(EarbudsControlService.glanceDevice) : ""
        sourceSize: Qt.size(earbudsGlance.iconSize, earbudsGlance.iconSize)
        width: earbudsGlance.iconSize
        height: earbudsGlance.iconSize
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready
    }

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        text: "headphones"
        iconSize: earbudsGlance.iconSize
        color: Appearance.colors.colOnLayer0
        visible: earbudImage.status !== Image.Ready
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Math.max(0, EarbudsControlService.glancePercent) + "%"
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}

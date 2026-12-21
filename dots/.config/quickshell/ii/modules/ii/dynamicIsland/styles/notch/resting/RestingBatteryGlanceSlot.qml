pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: batteryGlanceSlot
sideId: "batteryGlance"
contentWidth: batteryGlance.implicitWidth

Row {
    id: batteryGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2
    readonly property int iconSize: Math.round(face.glanceSize * 0.66)
    readonly property color tint: Battery.isLowAndUnplugged
        ? Appearance.colors.colError : Appearance.colors.colOnLayer0

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        text: Battery.isCharging ? "bolt" : Icons.getBatteryIcon(Battery.percent)
        fill: 1
        iconSize: batteryGlance.iconSize
        color: batteryGlance.tint
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Battery.percent + "%"
        color: batteryGlance.tint
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}

pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: dateSlot
sideId: "date"
contentWidth: dateGlance.implicitWidth

Row {
    id: dateGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 4

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        text: "calendar_today"
        fill: 1
        iconSize: Math.round(face.glanceSize * 0.6)
        color: Appearance.colors.colPrimary
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: DateTime.longDate
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}

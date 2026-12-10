pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: reminderSlot
sideId: "reminderSoon"
contentWidth: reminderGlance.implicitWidth

Row {
    id: reminderGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 4
    readonly property var upcoming: RemindersService.upcoming

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        text: "notifications_active"
        fill: 1
        iconSize: Math.round(face.glanceSize * 0.62)
        color: Appearance.colors.colPrimary
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: reminderGlance.upcoming
            ? Qt.locale().toString(new Date(reminderGlance.upcoming.at), Config.options?.time?.format ?? "hh:mm")
            : ""
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}

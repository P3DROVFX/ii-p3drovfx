pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: callSlot
sideId: "phoneCall"
contentWidth: callGlance.implicitWidth

Rectangle {
    id: callGlance
    anchors.verticalCenter: parent.verticalCenter
    implicitWidth: callRow.implicitWidth + 16
    implicitHeight: Math.round(face.glanceSize * 0.82)
    radius: height / 2
    color: "#34C759"

    property double now: Date.now()
    Timer {
        interval: 1000
        repeat: true
        running: callSlot.present && PhoneCallService.callState === "talking"
        triggeredOnStart: true
        onTriggered: callGlance.now = Date.now()
    }
    readonly property int seconds: Math.max(0, Math.floor((callGlance.now - PhoneCallService.stateSince) / 1000))

    Row {
        id: callRow
        anchors.centerIn: parent
        spacing: 4

        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: "call"
            fill: 1
            iconSize: Math.round(face.glanceSize * 0.5)
            color: "#000000"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Math.floor(callGlance.seconds / 60) + ":" + String(callGlance.seconds % 60).padStart(2, "0")
            color: "#000000"
            font.family: face.clockFamily
            font.pixelSize: face.clockSize - 2
            font.weight: Font.Bold
            font.features: ({ "tnum": 1 })
        }
    }
}
}

pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: phoneLiveSlot
sideId: "phoneLive"
contentWidth: phoneLiveGlance.implicitWidth

Row {
    id: phoneLiveGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
    readonly property var live: face.isPresent("phoneLive") ? face.phoneLive : null
    readonly property int iconSize: Math.round(face.glanceSize * 0.7)

    Item {
        anchors.verticalCenter: parent.verticalCenter
        width: phoneLiveGlance.iconSize + 6
        height: width

        CircularProgress {
            anchors.fill: parent
            visible: (phoneLiveGlance.live?.progress ?? -1) >= 0
            lineWidth: 2
            value: Math.max(0, phoneLiveGlance.live?.progress ?? 0)
            colPrimary: Appearance.colors.colOnLayer0
            colSecondary: Appearance.colors.colLayer2
        }

        Image {
            anchors.centerIn: parent
            width: phoneLiveGlance.iconSize
            height: width
            source: phoneLiveGlance.live?.iconPath ? "file://" + phoneLiveGlance.live.iconPath : ""
            sourceSize: Qt.size(width * 2, height * 2)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 150)
        elide: Text.ElideRight
        text: phoneLiveGlance.live
            ? (phoneLiveGlance.live.critical || phoneLiveGlance.live.text || phoneLiveGlance.live.title)
            : ""
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize - 2
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}

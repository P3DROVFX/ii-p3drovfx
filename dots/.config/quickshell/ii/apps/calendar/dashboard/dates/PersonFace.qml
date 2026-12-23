import QtQuick
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** A contact as a round picture: the photo, or initials on a tone their name always picks. */
Rectangle {
    id: face

    property string name: ""
    property string photo: ""
    property real size: DashboardStyle.rowShape
    readonly property var tones: [[DashboardStyle.sc, DashboardStyle.onsc], [DashboardStyle.tc, DashboardStyle.ontc],
        [DashboardStyle.p, DashboardStyle.onp], [DashboardStyle.t, DashboardStyle.ont]]
    readonly property var tone: {
        let hash = 0;
        for (let i = 0; i < face.name.length; i++)
            hash = (hash * 31 + face.name.charCodeAt(i)) | 0;
        return face.tones[Math.abs(hash) % 4];
    }

    implicitWidth: face.size
    implicitHeight: face.size
    radius: width / 2
    color: face.tone[0]

    DText {
        anchors.centerIn: parent
        visible: picture.status !== Image.Ready
        text: face.name.split(/\s+/).filter(part => part.length > 0).slice(0, 2).map(part => part.charAt(0).toUpperCase()).join("")
        size: Math.round(face.height * 0.38)
        weight: DashboardStyle.weightBold
        color: face.tone[1]
        elide: Text.ElideNone
    }

    ClippingRectangle {
        anchors.fill: parent
        visible: picture.status === Image.Ready
        radius: face.radius
        color: "transparent"

        Image {
            id: picture
            anchors.fill: parent
            source: face.photo.length > 0 ? "file://" + face.photo : ""
            sourceSize: Qt.size(Math.ceil(face.width * 2), Math.ceil(face.height * 2))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }
}

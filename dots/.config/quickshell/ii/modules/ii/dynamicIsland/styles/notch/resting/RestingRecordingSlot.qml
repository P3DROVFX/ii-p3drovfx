pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: recordingSlot
sideId: "recording"
contentWidth: recordingGlance.preferredWidth

AuxiliaryBubbleContent {
    id: recordingGlance
    anchors.verticalCenter: parent.verticalCenter
    width: recordingGlance.preferredWidth
    activityId: recordingSlot.present || recordingSlot.width > 0.5 ? recordingSlot.sideId : ""
    diameter: face.glanceSize
    glanceOnly: true
}
}

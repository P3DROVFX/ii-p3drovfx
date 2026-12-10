pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: timerSlot
sideId: "timer"
contentWidth: timerGlance.preferredWidth

AuxiliaryBubbleContent {
    id: timerGlance
    anchors.verticalCenter: parent.verticalCenter
    width: timerGlance.preferredWidth
    activityId: timerSlot.present || timerSlot.width > 0.5 ? timerSlot.sideId : ""
    diameter: face.glanceSize
    glanceOnly: true
}
}

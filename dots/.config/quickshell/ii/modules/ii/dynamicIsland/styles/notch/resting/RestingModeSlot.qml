pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: modeSlot
sideId: "mode"
contentWidth: face.glanceSize

AuxiliaryBubbleContent {
    anchors.verticalCenter: parent.verticalCenter
    width: face.glanceSize
    activityId: face.isPresent("mode") ? "mode" : ""
    diameter: face.glanceSize
    glanceOnly: true
}

MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
        if (Modes.activeModeId)
            Modes.openAndReveal("mode", Modes.activeModeId);
        else
            GlobalStates.modesOpen = true;
    }
}
}

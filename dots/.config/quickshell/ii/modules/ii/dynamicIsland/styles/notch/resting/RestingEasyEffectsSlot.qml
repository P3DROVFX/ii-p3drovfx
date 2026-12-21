pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: easyEffectsSlot
sideId: "easyEffects"
contentWidth: face.glanceSize

AuxiliaryBubbleContent {
    anchors.verticalCenter: parent.verticalCenter
    width: face.glanceSize
    activityId: face.isPresent("easyEffects") ? "easyEffects" : ""
    diameter: face.glanceSize
    glanceOnly: true
    interactive: false
}

MouseArea {
    property real wheelDelta: 0
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: GlobalStates.openEasyEffectsApp("presets")
    onWheel: wheel => {
        wheelDelta += wheel.angleDelta.y;
        if (Math.abs(wheelDelta) < 120)
            return;
        EasyEffects.cyclePreset(wheelDelta > 0 ? -1 : 1);
        wheelDelta = 0;
    }
}
}

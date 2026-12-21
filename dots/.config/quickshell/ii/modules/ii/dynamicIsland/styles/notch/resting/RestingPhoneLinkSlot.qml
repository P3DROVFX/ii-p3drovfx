pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: phoneLinkSlot
sideId: "phoneLink"
contentWidth: phoneLinkGlance.preferredWidth

AuxiliaryBubbleContent {
    id: phoneLinkGlance
    anchors.verticalCenter: parent.verticalCenter
    width: phoneLinkGlance.preferredWidth
    activityId: phoneLinkSlot.present || phoneLinkSlot.width > 0.5 ? phoneLinkSlot.sideId : ""
    diameter: face.glanceSize
    glanceOnly: true
}

MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
        const page = GlobalStates.phoneCameraRunning ? "PhoneWebcamPage.qml" : "PhoneMicPage.qml";
        GlobalStates.phoneRequestSubPage = Qt.resolvedUrl(
            Quickshell.shellPath("modules/ii/sidebarPolicies/phone/" + page));
        GlobalStates.policiesRequestTabIcon = "smartphone";
        GlobalStates.openLeftSidebar();
    }
}
}

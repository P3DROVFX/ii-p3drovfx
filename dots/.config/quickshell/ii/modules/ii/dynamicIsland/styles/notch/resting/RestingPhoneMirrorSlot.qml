pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble
import "../../../core/PhoneMirror.js" as PhoneMirror

RestingSideSlot {
id: phoneMirrorSlot
sideId: "phoneMirror"
contentWidth: phoneMirrorGlance.preferredWidth

AuxiliaryBubbleContent {
    id: phoneMirrorGlance
    anchors.verticalCenter: parent.verticalCenter
    width: phoneMirrorGlance.preferredWidth
    activityId: phoneMirrorSlot.present || phoneMirrorSlot.width > 0.5 ? phoneMirrorSlot.sideId : ""
    diameter: face.glanceSize
    glanceOnly: true
}

MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
        const sessions = PhoneMirror.sessionsFrom(HyprlandData.windowList);
        if (sessions.length > 0) {
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${sessions[0].address}" })`);
        } else {
            GlobalStates.phoneRequestSubPage = Qt.resolvedUrl(
                Quickshell.shellPath("modules/ii/sidebarPolicies/phone/PhoneScrcpyPage.qml"));
            GlobalStates.policiesRequestTabIcon = "smartphone";
            GlobalStates.openLeftSidebar();
        }
    }
}
}

import QtQuick
import Quickshell.Widgets
import qs.music

// A dock surface: rounded, clips its content (cover art), and is opaque to the page
// underneath — clicks, hover and wheel stop here. Right click asks for the player menu.
ClippingRectangle {
    id: root
    signal rightClicked()
    signal leftClicked()
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) root.rightClicked();
            else if (mouse.button === Qt.LeftButton) root.leftClicked();
        }
    }
}

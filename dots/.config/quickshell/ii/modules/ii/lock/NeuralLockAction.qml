pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// Keep the password as the only keyboard target, including after a media click.
// Disabled preview ancestors must not make the entire scene look unavailable.
NeuralButton {
    id: root

    required property string label
    property bool available: true
    property bool showTip: true
    enabled: available && !busy
    opacity: !available ? 0.4 : busy ? 0.84 : 1
    focusPolicy: Qt.NoFocus
    requireReleaseInside: true
    Accessible.name: label
    iconMotion: NeuralButton.IconMotion.Lift
    iconSize: Math.min(26, height * 0.5)
    textSize: Appearance.font.pixelSize.smallie
    textWidth: 105
    minimumWidth: height
    implicitHeight: 40
    horizontalPadding: mainText ? 12 : 0
    verticalPadding: 0

    // A lock has no overlay window. Keep tips in the lock surface.
    StyledToolTipContent {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.top
        anchors.bottomMargin: 6
        shown: root.showTip && root.hovered && root.label !== ""
        text: root.label
        z: 10
    }
}

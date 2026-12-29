// Pill toggle switch used inside the Mix pill and the transition editor.
// Smooth thumb slide and track colour transition honouring MusicStyle.animate.
import QtQuick
import qs.services
import qs.music

Item {
    id: root

    property bool checked: false
    property bool interactive: true
    property string accessibleLabel: Translation.tr("Toggle")
    property color checkedTrackColor: MusicStyle.colPrimary
    property color offTrackColor: MusicStyle.colSurfaceHighest
    property color checkedThumbColor: MusicStyle.colOnPrimary
    property color offThumbColor: MusicStyle.colSubtext
    property real trackWidth: MusicStyle.mixSwitchWidth
    property real trackHeight: MusicStyle.mixSwitchHeight
    property real thumbSize: MusicStyle.mixSwitchThumb

    signal toggled(bool checked)

    implicitWidth: root.trackWidth
    implicitHeight: root.trackHeight
    activeFocusOnTab: root.interactive

    Accessible.role: Accessible.CheckBox
    Accessible.name: root.accessibleLabel
    Accessible.checked: root.checked

    Keys.onSpacePressed: if (root.interactive) root.toggled(!root.checked)
    Keys.onReturnPressed: if (root.interactive) root.toggled(!root.checked)

    Rectangle {
        id: track
        anchors.fill: parent
        radius: MusicStyle.pill(height)
        color: root.checked ? root.checkedTrackColor : root.offTrackColor
        border.width: root.checked ? 0 : 1
        border.color: MusicStyle.colOutline
        opacity: root.enabled ? 1 : 0.45

        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }

        Rectangle {
            id: thumb
            readonly property real pad: Math.round((track.height - width) / 2)
            width: root.checked ? root.thumbSize : Math.round(root.thumbSize * 0.78)
            height: width
            radius: width / 2
            y: pad
            x: root.checked ? (track.width - width - pad) : (pad + 1)
            color: root.checked ? root.checkedThumbColor : root.offThumbColor

            Behavior on x { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
            Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
            Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive && root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }

    MusicFocusRing { target: root; radius: MusicStyle.pill(root.height) }
}

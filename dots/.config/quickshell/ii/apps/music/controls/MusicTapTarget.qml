import QtQuick
import qs.music

// Gives a hand-made clickable area (a TapHandler card, a poster, a rank row) what a real
// button has: a name and role for screen readers, Tab focus, Enter/Space and the focus ring.
// It takes no pointer input: the area keeps its own TapHandler.
Item {
    id: root
    property string label: ""
    property string description: ""
    property int role: Accessible.Button
    property real radiusValue: MusicStyle.radiusSmall
    property color ringColor: MusicStyle.colPrimary
    property bool focusable: true
    signal activated()

    anchors.fill: parent
    z: 5
    activeFocusOnTab: root.focusable && root.visible
    Accessible.role: root.role
    Accessible.name: root.label
    Accessible.description: root.description
    Accessible.focusable: root.focusable
    Accessible.onPressAction: root.activated()
    Keys.onReturnPressed: root.activated()
    Keys.onEnterPressed: root.activated()
    Keys.onSpacePressed: root.activated()
    MusicFocusRing { radiusValue: root.radiusValue; ringColor: root.ringColor }
}

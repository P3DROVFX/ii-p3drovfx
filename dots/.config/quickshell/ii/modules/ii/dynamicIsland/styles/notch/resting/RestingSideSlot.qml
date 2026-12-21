pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var face
id: slot
required property string sideId
required property real contentWidth
readonly property bool present: face.isPresent(slot.sideId)
/** Left end: the gap is to the right of the content; right end: to its left. */
readonly property bool leftSide: face.leftIds.indexOf(slot.sideId) !== -1
default property alias contents: holder.data

x: face.slotX(slot.sideId)
width: slot.present ? slot.contentWidth + face.itemGap : 0
height: face.height
opacity: slot.present ? 1 : 0
visible: slot.width > 0.5
Behavior on width {
    animation: Appearance.animation.elementResize.numberAnimation.createObject(slot)
}
Behavior on opacity {
    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(slot)
}

Item {
    id: holder
    x: slot.leftSide ? 0 : face.itemGap
    width: slot.contentWidth
    height: parent.height
}
}

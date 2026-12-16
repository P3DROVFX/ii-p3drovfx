pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common

/**
 * Material 3 Expressive push-layout right side sheet slot.
 *
 * Smoothly animates width (0 <-> sheetWidth) and its gap to the content beside it
 * (leftMargin 0 <-> layoutGap), so the parent RowLayout must use spacing 0: a RowLayout
 * ignores negative margins, so a closed sheet could not cancel the spacing before it.
 * Exposes `shouldMount` so callers can lazily unload inner content when collapsed (0 RAM).
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property bool open: false
    property real sheetWidth: 352
    property real layoutGap: 12
    // A Behavior never animates a property's first value, so a sheet its Loader creates
    // already open would appear at full width. slideIn opens it one tick later instead.
    property bool slideIn: false
    property bool _armed: !root.slideIn
    readonly property bool _shown: root.open && root._armed

    readonly property bool shouldMount: root.open || root.width > 1
    // Width (plus gap) the sheet takes now and where its slide ends, so the content beside it
    // can lay out for its final width at once.
    readonly property real pushOccupied: root.Layout.preferredWidth + root.Layout.leftMargin
    readonly property real pushTarget: root._shown ? root.sheetWidth + root.layoutGap : 0

    Component.onCompleted: if (!root._armed) Qt.callLater(() => root._armed = true)

    Layout.fillHeight: true
    Layout.preferredWidth: root._shown ? root.sheetWidth : 0
    Layout.leftMargin: root._shown ? root.layoutGap : 0
    clip: true

    Behavior on Layout.preferredWidth {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }

    Behavior on Layout.leftMargin {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
}

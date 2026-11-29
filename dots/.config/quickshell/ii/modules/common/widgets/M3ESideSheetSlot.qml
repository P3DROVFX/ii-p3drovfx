pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common

/**
 * Material 3 Expressive push-layout right side sheet slot.
 *
 * Smoothly animates width (0 <-> sheetWidth) and compensates parent RowLayout spacing
 * with a negative leftMargin when closed so adjacent content expands cleanly to the edge.
 * Exposes `shouldMount` so callers can lazily unload inner content when collapsed (0 RAM).
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property bool open: false
    property real sheetWidth: 352
    property real layoutGap: 12

    readonly property bool shouldMount: root.open || root.width > 1

    Layout.fillHeight: true
    Layout.preferredWidth: root.open ? root.sheetWidth : 0
    Layout.leftMargin: root.open ? 0 : -root.layoutGap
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

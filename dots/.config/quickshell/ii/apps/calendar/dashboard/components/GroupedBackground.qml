import QtQuick
import qs.calendar.dashboard

/**
 * Corner radii of an item in an M3E grouped list: 23 at the ends of the
 * group, 6 between neighbours, 23 all round when it stands alone.
 * Use as a background, or read `top`/`bottom` for a RippleButton.
 */
Rectangle {
    id: root

    property int position: 0
    property int count: 1
    property real outer: DashboardStyle.radiusGroupOuter
    property real inner: DashboardStyle.radiusGroupInner
    readonly property real topRadius: root.position === 0 ? root.outer : root.inner
    readonly property real bottomRadius: root.position === root.count - 1 ? root.outer : root.inner

    topLeftRadius: root.topRadius
    topRightRadius: root.topRadius
    bottomLeftRadius: root.bottomRadius
    bottomRightRadius: root.bottomRadius
}

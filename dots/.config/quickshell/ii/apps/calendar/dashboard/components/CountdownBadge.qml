import QtQuick
import qs.services
import qs.calendar.dashboard

/** "7 days" 30/34 650 + "left" 13/600 at 80 %, on one baseline. "Today" on the day. */
Row {
    id: root

    property var days: null
    property color color: DashboardStyle.tx
    property real size: 30

    spacing: 6
    visible: root.days !== null && root.days >= 0

    DText {
        id: big
        text: root.days === 0 ? Translation.tr("Today") : DashboardFormat.daysText(root.days ?? 0)
        size: root.size
        lineHeightPx: root.size + 4
        weight: DashboardStyle.weightTitle
        tracking: -0.3
        color: root.color
        elide: Text.ElideNone
    }

    DText {
        visible: root.days !== 0
        anchors.baseline: big.baseline
        text: Translation.tr("remaining")
        size: DashboardStyle.metaSize
        weight: DashboardStyle.weightSemi
        color: root.color
        opacity: 0.8
        elide: Text.ElideNone
    }
}

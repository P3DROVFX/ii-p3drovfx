import QtQuick
import qs.calendar.dashboard

/** "LINKS · 4": 12/700, tracking .2, sub. */
DText {
    property string count: ""
    property string caption: ""
    text: caption.toUpperCase() + (count.length > 0 ? " · " + count : "")
    size: DashboardStyle.captionSize
    lineHeightPx: 16
    weight: DashboardStyle.weightBold
    tracking: 0.2
    color: DashboardStyle.sub
}

import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * StyledText at a fixed design weight. The weight goes through the variable
 * `wght` axis (and Font.weight for fallbacks); it is never animated, so the
 * number of font faces stays bounded.
 */
StyledText {
    id: root

    property int weight: DashboardStyle.weightRegular
    property real size: DashboardStyle.bodySize
    property real lineHeightPx: 0
    property real tracking: 0

    color: DashboardStyle.tx
    font.pixelSize: root.size
    font.weight: root.weight >= 650 ? Font.DemiBold : root.weight >= 550 ? Font.Medium : Font.Normal
    font.letterSpacing: root.tracking
    font.variableAxes: ({ "wght": root.weight, "wdth": 100, "ROND": Appearance.font.variableAxes.main.ROND ?? 0 })
    lineHeightMode: root.lineHeightPx > 0 ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: root.lineHeightPx > 0 ? root.lineHeightPx : 1
    elide: Text.ElideRight
}

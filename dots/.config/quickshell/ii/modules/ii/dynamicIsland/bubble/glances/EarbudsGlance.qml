pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

BatteryRing {
    required property var host
    diameter: host.diameter
    glyphColor: host.colText
    percent: EarbudsControlService.glancePercent
    glyph: "headphones"
}

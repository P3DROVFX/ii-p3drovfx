import QtQuick
import qs.modules.common.widgets
import qs.monitor

/// Body text. Weight and width come from `axes` (MonitorStyle.axes*): a variable font ignores
/// font.weight once StyledText has set its axes. `leading` is the line's height in pixels.
StyledText {
    id: root
    property var axes: MonitorStyle.axesText
    property real size: 15
    property real leading: 0
    // Digits of one width, so live numbers do not shake. It widens the spaces too: not for words.
    property bool tabular: root.axes !== MonitorStyle.axesWide && (root.axes === MonitorStyle.axesDigits || /^[\d\u2013-]/.test(root.text))

    shouldUseNumberFont: false
    color: MonitorStyle.tx
    elide: Text.ElideRight
    font.family: MonitorStyle.family
    font.pixelSize: root.size
    font.variableAxes: root.axes
    font.features: root.tabular ? MonitorStyle.tabular : MonitorStyle.proportional
    renderType: root.size >= 60 ? Text.CurveRendering : Text.QtRendering // large glyphs show facets otherwise
    lineHeightMode: root.leading > 0 ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: root.leading > 0 ? root.leading : 1
}

import QtQuick
import qs.modules.common.widgets
import qs.services

/// The shell's text, in the sizes of the hub.
StyledText {
    id: root

    /// The font is variable, so its weight is an axis and not `font.weight`.
    property int weight: 450

    color: HubTheme.m3onSurface
    font.family: HubTheme.font
    font.pixelSize: Math.round(18 * HubTheme.u)
    font.variableAxes: ({ "wght": root.weight })
    elide: Text.ElideRight
    textFormat: Text.PlainText
}

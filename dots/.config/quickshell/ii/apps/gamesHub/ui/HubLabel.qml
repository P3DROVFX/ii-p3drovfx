import QtQuick
import qs.services

Text {
    color: HubTheme.m3onSurface
    font.family: HubTheme.font
    font.pixelSize: Math.round(18 * HubTheme.u)
    elide: Text.ElideRight
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter
}

import QtQuick
import qs.modules.common.widgets

/** Uppercase 12 px bold tile caption (letter-spacing 0.2). */
StyledText {
    id: root

    property color colText: WeatherStyle.colSubtext

    font.family: WeatherStyle.fontMain
    font.pixelSize: WeatherStyle.textTileCaption
    font.weight: Font.Bold
    font.letterSpacing: 0.6
    font.capitalization: Font.AllUppercase
    color: root.colText
    elide: Text.ElideRight
}

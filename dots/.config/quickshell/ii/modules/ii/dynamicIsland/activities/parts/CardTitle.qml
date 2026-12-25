import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/** What a live card is about, in the quiet line over its big number. */
StyledText {
    textFormat: Text.PlainText
    font.family: Appearance.font.family.title
    font.pixelSize: Appearance.font.pixelSize.large
    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 700, wdth: 104 })
    color: Appearance.colors.colSubtext
    elide: Text.ElideRight
}

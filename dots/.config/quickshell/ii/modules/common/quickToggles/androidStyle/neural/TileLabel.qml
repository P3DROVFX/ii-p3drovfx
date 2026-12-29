import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// Numeric faces keep the rounded title axes even when the string is all digits.
// Fit the actual shaped glyphs. Longer names elide instead of shrinking to dots.
StyledText {
    property bool display: false
    property int weight: display ? 860 : 570
    property int stretch: display ? 112 : 100
    font.family: display ? Appearance.font.family.title : Appearance.font.family.main
    font.variableAxes: Object.assign({}, display ? Appearance.font.variableAxes.titleRounded : Appearance.font.variableAxes.main,
        { wght: weight, wdth: stretch })
    font.pixelSize: display ? Math.max(10, Math.round(height * 0.81)) : Appearance.font.pixelSize.smallie
    textFormat: Text.PlainText
    fontSizeMode: display ? Text.Fit : Text.FixedSize
    minimumPixelSize: 9
    maximumLineCount: 1
    elide: Text.ElideRight
    color: display ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant
}

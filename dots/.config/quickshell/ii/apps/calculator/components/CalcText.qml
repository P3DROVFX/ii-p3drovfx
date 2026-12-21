pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets

StyledText {
    property int size: 15
    property int weight: 500
    font.family: CalculatorStyle.fontMain
    font.pixelSize: size
    font.weight: Font.Normal
    font.variableAxes: ({
            "wght": weight
        })
    textFormat: Text.PlainText
    color: CalculatorStyle.colOnSurface
    elide: Text.ElideRight
}

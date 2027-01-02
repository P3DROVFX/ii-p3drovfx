import QtQuick
import qs.services

Text {
    id: root

    property real size: 24
    property bool filled: false
    readonly property int pixels: Math.round(root.size * HubTheme.u)

    color: HubTheme.m3onSurface
    // NativeRendering and Material's own optical sizes: see modules/common/widgets/MaterialSymbol.qml.
    renderType: Text.NativeRendering
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    font {
        family: HubTheme.iconFont
        pixelSize: root.pixels
        hintingPreference: Font.PreferNoHinting
        variableAxes: ({
                "FILL": root.filled ? 1 : 0,
                "wght": 400,
                "opsz": root.pixels < 22 ? 20 : root.pixels < 32 ? 24 : root.pixels < 44 ? 40 : 48
            })
    }
}

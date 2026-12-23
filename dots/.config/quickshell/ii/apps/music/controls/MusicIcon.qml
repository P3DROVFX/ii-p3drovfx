import QtQuick
import qs.modules.common.widgets
import qs.music

// Glifo Material Symbols numa caixa quadrada de `size`. A largura de layout nunca
// depende do avanço do glifo nem do carregamento da fonte.
Item {
    id: root
    property string symbol: ""
    property real size: MusicStyle.iconSmall
    property color color: MusicStyle.colOnSurface
    property bool filled: true   // The app uses filled symbols; outlined only to say "off".

    implicitWidth: root.size
    implicitHeight: root.size

    MaterialSymbol {
        anchors.centerIn: parent
        width: root.size
        height: root.size
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: root.symbol
        iconSize: root.size
        fill: root.filled ? 1 : 0
        color: root.color
    }
}

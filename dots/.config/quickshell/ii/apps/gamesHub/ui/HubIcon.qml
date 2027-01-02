import QtQuick
import qs.modules.common.widgets
import qs.services

/// The shell's icon, in the sizes of the hub.
MaterialSymbol {
    id: root

    property real size: 24
    property bool filled: false

    iconSize: Math.round(root.size * HubTheme.u)
    fill: root.filled ? 1 : 0
    color: HubTheme.m3onSurface
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
}

import QtQuick
import qs.modules.common.widgets

/// A tooltip that only exists while the pointer is there.
Loader {
    id: root
    property string text: ""
    property bool shown: false
    anchors.fill: parent
    active: root.shown && root.text !== ""
    sourceComponent: Item {
        id: spot
        readonly property bool hovered: true
        StyledToolTip { text: root.text }
    }
}

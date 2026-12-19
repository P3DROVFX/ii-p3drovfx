import QtQuick
import qs.modules.common.widgets
import qs.music

// MusicFormRow with a switch on the right (§7.1). The whole row toggles.
MusicFormRow {
    id: root
    property bool checked: false
    property bool enabledSwitch: true
    signal toggled(bool value)
    on: checked
    StyledSwitch {
        checked: root.checked
        enabled: root.enabledSwitch
        onClicked: root.toggled(!root.checked)
    }
    MouseArea {
        parent: root
        anchors.fill: parent
        z: -1
        enabled: root.enabledSwitch
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}

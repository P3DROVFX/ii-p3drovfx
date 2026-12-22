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
        id: rowSwitch
        checked: root.checked
        enabled: root.enabledSwitch
        Accessible.name: root.title
        Accessible.description: root.description
        onClicked: root.toggled(!root.checked)
    }
    // The shell switch keeps the shell's colours unless a scheme (album art) is on.
    Binding { target: rowSwitch; property: "activeColor"; when: !!MusicStyle.dynamic; value: MusicStyle.sc(null, "colPrimary") }
    Binding { target: rowSwitch; property: "inactiveColor"; when: !!MusicStyle.dynamic; value: MusicStyle.sc(null, "colSurfaceHighest") }
    Binding { target: rowSwitch; property: "activeThumbColor"; when: !!MusicStyle.dynamic; value: MusicStyle.sc(null, "colOnPrimary") }
    Binding { target: rowSwitch; property: "inactiveThumbColor"; when: !!MusicStyle.dynamic; value: MusicStyle.sc(null, "colSubtext") }
    MouseArea {
        parent: root
        anchors.fill: parent
        z: -1
        enabled: root.enabledSwitch
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}

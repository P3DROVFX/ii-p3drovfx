import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// A phone that asks to pair.
Rectangle {
    id: root
    property var request
    implicitHeight: 72
    radius: 23
    color: MonitorStyle.pc
    MaterialSymbol { id: glyph; x: 14; anchors.verticalCenter: parent.verticalCenter; text: "phonelink_setup"; iconSize: 26; fill: 1; color: MonitorStyle.onpc }
    Column {
        anchors { left: glyph.right; leftMargin: 12; right: buttons.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
        MText { width: parent.width; text: Translation.tr("Pairing request"); axes: MonitorStyle.axesStrong; color: MonitorStyle.onpc; leading: 22 }
        MText { width: parent.width; text: root.request.name; size: 13; leading: 18; color: MonitorStyle.onpc }
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        spacing: 8
        TextButton { tone: "inherit"; ink: MonitorStyle.onpc; compact: true; icon: "close"; text: Translation.tr("Decline"); onClicked: PhoneLink.ask("device.decline", root.request.id) }
        TextButton { base: MonitorStyle.onpc; ink: MonitorStyle.pc; text: Translation.tr("Accept"); onClicked: PhoneLink.ask("device.accept", root.request.id) }
    }
}

import QtQuick
import QtQuick.Controls as Controls
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components

/// A search box, or any one-line field: icon, text, and a button to empty it.
Rectangle {
    id: root
    property alias text: input.text
    property string icon: "search"
    property string placeholder: ""
    property color base: MonitorStyle.l2
    signal accepted

    implicitHeight: 48
    radius: input.activeFocus ? 16 : root.height / 2
    color: input.activeFocus ? MonitorStyle.sc : root.base
    readonly property color ink: input.activeFocus ? MonitorStyle.onsc : MonitorStyle.tx
    Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }
    Behavior on radius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
    function focusInput(): void {
        input.forceActiveFocus();
    }

    MaterialSymbol {
        id: glyph
        visible: root.icon !== ""
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        iconSize: 20
        color: MonitorStyle.sub
    }
    Controls.TextField {
        id: input
        anchors {
            left: glyph.visible ? glyph.right : parent.left; leftMargin: glyph.visible ? 10 : 16
            right: clear.visible ? clear.left : parent.right; rightMargin: 8
            verticalCenter: parent.verticalCenter
        }
        background: null
        padding: 0
        placeholderText: root.placeholder
        placeholderTextColor: MonitorStyle.sub
        color: root.ink
        selectedTextColor: MonitorStyle.onp
        selectionColor: MonitorStyle.p
        font.family: MonitorStyle.family
        font.pixelSize: 15
        font.variableAxes: MonitorStyle.axesText
        renderType: Text.QtRendering
        Accessible.name: root.placeholder
        onAccepted: root.accepted()
        Keys.onEscapePressed: event => {
            event.accepted = input.text !== "";
            input.clear();
        }
    }
    RoundButton {
        id: clear
        visible: input.text !== "" && root.icon === "search"
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        size: 36
        quiet: true
        icon: "close"
        text: Translation.tr("Clear")
        onClicked: input.clear()
    }
    HoverHandler { cursorShape: Qt.IBeamCursor }
    TapHandler { onTapped: input.forceActiveFocus() }
}

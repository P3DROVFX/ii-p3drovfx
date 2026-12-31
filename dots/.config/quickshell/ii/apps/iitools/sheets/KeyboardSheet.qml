import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// What is typed here is typed on the phone, letter by letter.
Sheet {
    id: root
    title: Translation.tr("Type on the phone")
    line: PhoneLink.device.isIi ? Translation.tr("Goes to the field in focus there") : Translation.tr("Through KDE Connect's keyboard")
    readonly property var special: ({ [Qt.Key_Backspace]: "backspace", [Qt.Key_Return]: "enter", [Qt.Key_Enter]: "enter", [Qt.Key_Tab]: "tab", [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down", [Qt.Key_Delete]: "delete", [Qt.Key_Home]: "home", [Qt.Key_End]: "end", [Qt.Key_PageUp]: "page_up", [Qt.Key_PageDown]: "page_down", [Qt.Key_Escape]: "esc" })
    Rectangle {
        width: root.scroller.width
        height: hint.implicitHeight + 24
        radius: 23
        color: MonitorStyle.pc
        MaterialSymbol { x: 14; y: 13; text: "info"; iconSize: 22; color: MonitorStyle.onpc }
        MText { id: hint; x: 48; y: 12; width: parent.width - 62; size: 13; leading: 18; wrapMode: Text.Wrap; color: MonitorStyle.onpc
            text: PhoneLink.device.isIi ? Translation.tr("Tap a text field on the phone. What you type here shows there.") : Translation.tr("On the phone, change the keyboard to \"KDE Connect Remote Keyboard\" and tap a text field. What you type here shows there.") }
    }
    Rectangle {
        id: pad
        width: root.scroller.width
        height: Math.max(200, root.height - 330)
        radius: 23
        color: MonitorStyle.hst
        border.width: echo.activeFocus ? 3 : 0
        border.color: MonitorStyle.p
        clip: true
        // The box only echoes; keys go out as they are pressed.
        Controls.TextArea {
            id: echo
            anchors.fill: parent
            leftPadding: 18
            rightPadding: 18
            topPadding: 16
            background: null
            wrapMode: TextEdit.Wrap
            placeholderText: Translation.tr("Click here and start typing…")
            placeholderTextColor: MonitorStyle.sub
            color: MonitorStyle.tx
            font.family: MonitorStyle.family
            font.pixelSize: 18
            font.variableAxes: MonitorStyle.axesText
            renderType: Text.QtRendering
            Accessible.name: placeholderText
            property string sent: ""
            onTextChanged: { // letters, accents and dead keys once they are whole
                if (text.length > sent.length && text.startsWith(sent))
                    PhoneLink.ask("type.text", text.slice(sent.length));
                sent = text;
            }
            Keys.onPressed: event => {
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0, alt = (event.modifiers & Qt.AltModifier) !== 0, shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                if (ctrl && event.key === Qt.Key_V) {
                    root.paste();
                    event.accepted = true;
                } else if (root.special[event.key] !== undefined) {
                    if (event.key === Qt.Key_Escape && !ctrl) {
                        event.accepted = false; // closes the sheet
                        return;
                    }
                    PhoneLink.ask("type.key", root.special[event.key], shift, ctrl, alt);
                    if (event.key === Qt.Key_Backspace) {
                        sent = text.slice(0, -1);
                        text = sent;
                        cursorPosition = text.length;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        sent = "";
                        text = "";
                    }
                    event.accepted = true;
                } else if ((ctrl || alt) && event.text !== "") {
                    PhoneLink.ask("type.key", String.fromCharCode(event.key).toLowerCase(), shift, ctrl, alt);
                    event.accepted = true;
                }
            }
            Component.onCompleted: forceActiveFocus()
        }
    }
    function paste(): void {
        if ((Quickshell.clipboardText ?? "") === "")
            ToolsStore.say(Translation.tr("Clipboard is empty"), false);
        else
            PhoneLink.ask("type.paste");
    }
    Item {
        width: root.scroller.width
        height: 44
        MText { x: 6; width: parent.width - paste.width - 18; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Ctrl+V sends the PC's clipboard"); size: 13; leading: 18; wrapMode: Text.Wrap; color: MonitorStyle.sub }
        TextButton { id: paste; anchors.right: parent.right; icon: "content_paste"; text: Translation.tr("Paste"); onClicked: root.paste() }
    }
}

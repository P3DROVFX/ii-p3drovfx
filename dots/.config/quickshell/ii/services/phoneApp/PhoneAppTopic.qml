import QtQuick

/**
 * One subject the ii tools app can follow. `read` returns a plain object; everything it reads is
 * tracked like in any binding, so the topic is sent again when, and only when, its text changes.
 * Nothing is read while no window asks for it.
 */
QtObject {
    id: root

    required property string name
    required property var read
    property bool wanted: false
    readonly property string text: root.wanted ? JSON.stringify(root.read() ?? null) : ""

    signal changed(string name, string text)

    onTextChanged: if (root.text !== "") root.changed(root.name, root.text)
}

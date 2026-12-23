import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

/**
 * A text row: the title, and the field under it at full width.
 *
 * `value` is what the setting holds and `edited` is what was typed, once the field is left or
 * Enter is pressed - never per keystroke, since each write can cost a config reload. Commands and
 * paths are often wider than the row, so the field scrolls instead of wrapping.
 */
AppSettingRow {
    id: root

    property string text: ""
    property string icon: ""
    property string placeholderText: ""
    property string tooltip: ""
    property string badgeText: ""
    property string value: ""
    property alias inputText: field.text
    property alias textField: field

    signal edited(string text)

    title: root.text
    symbol: root.icon
    help: root.tooltip

    // Typing in a field whose text is being rewritten underneath is maddening, so an edit in
    // progress always wins over an incoming value.
    onValueChanged: {
        if (!field.activeFocus) field.text = root.value;
    }

    HyprBadge {
        text: root.badgeText
    }

    below: MaterialTextField {
        id: field
        Layout.fillWidth: true
        placeholderText: root.placeholderText
        wrapMode: TextInput.NoWrap
        onEditingFinished: {
            if (field.text !== root.value) root.edited(field.text);
        }
    }
}

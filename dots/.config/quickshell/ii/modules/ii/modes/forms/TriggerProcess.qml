pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.modes
import QtQuick
import QtQuick.Layouts

/**
 * Parameters of the `process` condition. `row` is the TriggerRow this form
 * unfolds from; every change goes back through it.
 */
ColumnLayout {
    required property var row

    spacing: 10

    ChipInput {
        Layout.fillWidth: true
        values: row.trigger.names
        placeholder: Translation.tr("Program name, e.g. claude or nvim")
        onChanged: list => row.set({ names: list })
    }

    FormHint {
        text: Translation.tr("Matches the process name exactly, as pgrep -x sees it "
            + "(the first 15 characters). Works whatever window or terminal it runs in.")
    }
}

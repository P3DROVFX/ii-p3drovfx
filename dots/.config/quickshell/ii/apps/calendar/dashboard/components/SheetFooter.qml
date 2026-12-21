import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.calendar.dashboard

/**
 * Secondary (dashed) + primary (filled, flex) buttons, height 52. A
 * destructive secondary asks for confirmation inline: it turns into
 * "Confirm …" for 4 s instead of opening a dialog.
 */
RowLayout {
    id: root

    property string secondaryText: Translation.tr("Cancel")
    property string secondarySymbol: ""
    property string primaryText: ""
    property string primarySymbol: "check"
    property bool primaryEnabled: true
    property bool destructive: false
    property string confirmText: Translation.tr("Confirm deletion")
    property bool confirming: false
    signal secondaryClicked()
    signal primaryClicked()

    spacing: 8

    Timer {
        id: confirmTimer
        interval: 4000
        onTriggered: root.confirming = false
    }

    DButton {
        implicitHeight: 52
        variant: "dashed"
        destructive: root.destructive
        symbol: root.secondarySymbol
        label: root.confirming ? root.confirmText : root.secondaryText
        onClicked: {
            if (root.destructive && !root.confirming) {
                root.confirming = true;
                confirmTimer.restart();
                return;
            }
            root.confirming = false;
            root.secondaryClicked();
        }
    }

    DButton {
        Layout.fillWidth: true
        implicitHeight: 52
        variant: "filled"
        enabled: root.primaryEnabled
        symbol: root.primarySymbol
        iconFill: 1
        fontSize: 16
        label: root.primaryText
        onClicked: root.primaryClicked()
    }
}

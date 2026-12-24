pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RowLayout {
    id: root
    signal dismiss()

    Layout.fillWidth: true
    spacing: 8
    NetworkAction {
        symbol: "settings"
        text: Translation.tr("Details")
        onClicked: {
            GlobalStates.openSettingsPage("privacy")
            root.dismiss()
        }
    }
    Item { Layout.fillWidth: true }
    NetworkAction {
        primary: true
        text: Translation.tr("Done")
        onClicked: root.dismiss()
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: tray
    readonly property var items: TrayService.pinnedItems.concat(TrayService.unpinnedItems)
    readonly property real preferredWidth: host.diameter

    MaterialSymbol {
        anchors.centerIn: parent
        text: "expand_more"
        fill: 1
        iconSize: host.glyphSize(0.55)
        color: Appearance.colors.colPrimary
    }

    CountBadge {
        diameter: host.diameter
        visible: tray.items.length > 1
        label: String(tray.items.length)
    }
}

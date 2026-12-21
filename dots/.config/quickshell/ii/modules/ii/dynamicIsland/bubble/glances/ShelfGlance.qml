pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: shelfItem
    readonly property var items: FileShelf.items
    readonly property real preferredWidth: host.diameter

    MaterialSymbol {
        anchors.centerIn: parent
        text: "shelves"
        fill: 1
        iconSize: host.glyphSize(0.55)
        color: Appearance.colors.colTertiary
    }

    CountBadge {
        diameter: host.diameter
        visible: shelfItem.items.length > 1
        label: String(shelfItem.items.length)
    }
}

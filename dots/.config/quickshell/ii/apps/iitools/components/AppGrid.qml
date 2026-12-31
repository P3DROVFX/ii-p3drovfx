import QtQuick
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Apps in rows, with a star on hover. Only the rows near what is visible of `view` have icons in
/// them: a phone can have hundreds.
Item {
    id: root
    property var list: []
    property int across: 4
    property bool icons: true
    property var stars: []
    property Flickable view
    readonly property real step: 92
    readonly property int lines: Math.ceil(root.list.length / root.across)
    height: root.lines * root.step

    // The scroller that really moves may be the page's, around the pane.
    readonly property Flickable mover: {
        let item = root.view;
        if (item?.interactive)
            return item;
        for (item = item?.parent; item; item = item.parent)
            if (item.contentY !== undefined && item.interactive)
                return item;
        return null;
    }
    readonly property real offset: {
        root.mover?.contentY;
        root.y;
        root.parent?.y;
        return root.mover ? root.mapToItem(root.mover, 0, 0).y : 0;
    }
    readonly property int first: Math.max(0, Math.floor(-root.offset / root.step) - 1)
    readonly property int pool: Math.min(root.lines, Math.ceil((root.mover?.height ?? 600) / root.step) + 3)

    Repeater {
        model: root.pool * root.across
        DynCard {
            id: tile
            required property int index
            // Tiles that scroll out at one end come back at the other; the rest keep their app.
            readonly property int line: ToolsFormat.wrap(Math.floor(tile.index / root.across), root.first, root.pool)
            readonly property int at: tile.line * root.across + tile.index % root.across
            readonly property var app: root.list[tile.at] ?? null
            readonly property bool starred: tile.app !== null && root.stars.includes(tile.app.id)
            visible: tile.app !== null
            x: (tile.at % root.across) * width
            y: Math.floor(tile.at / root.across) * root.step
            width: root.width / root.across
            height: root.step - 2
            radii: 17
            clickable: true
            base: "transparent"
            color: tile.hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.08) : "transparent"
            label: tile.app?.name ?? ""
            onClicked: PhoneLink.ask("apps.launch", tile.app.id)
            AppIcon { id: icon; anchors.horizontalCenter: parent.horizontalCenter; y: 10; size: 50; source: root.icons ? tile.app?.icon ?? "" : "" }
            MText { x: 2; width: parent.width - 4; anchors.top: icon.bottom; anchors.topMargin: 7; horizontalAlignment: Text.AlignHCenter; text: tile.app?.name ?? ""; size: 12.5; leading: 16; tabular: false }
            RoundButton {
                visible: tile.hovered || tile.starred
                anchors { right: parent.right; top: parent.top; margins: 2 }
                size: 32
                quiet: true
                checked: tile.starred
                icon: "star"
                text: tile.starred ? Translation.tr("Remove %1 from favorites").arg(tile.label) : Translation.tr("Add %1 to favorites").arg(tile.label)
                onClicked: PhoneLink.ask("apps.star", tile.app.id)
            }
        }
    }
}

import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The phone's apps, favorites first: a tap opens one in a window of its own.
Item {
    id: root
    property int columns: 4
    property int rows: 2
    readonly property int across: root.width > 460 && root.columns === 4 ? 8 : 4
    readonly property var stars: PhoneLink.option("phone.scrcpy.appMode.favoritePackages", [])
    readonly property var items: PhoneLink.apps.list.slice().sort((a, b) => root.stars.includes(b.id) - root.stars.includes(a.id)).slice(0, root.rows >= 3 || root.columns === 4 ? 8 : 4)

    CardTitle {
        id: title
        x: 16
        y: 14
        width: parent.width - 32
        text: Translation.tr("Open a phone app")
        RoundButton { size: 36; quiet: true; icon: "arrow_forward"; text: Translation.tr("See every app"); onClicked: ToolsStore.go("screen") }
    }
    CardNote {
        visible: root.items.length === 0
        anchors { fill: parent; topMargin: 48; margins: 12 }
        icon: "apps"
        text: PhoneLink.apps.loading ? Translation.tr("Loading apps…") : !PhoneLink.apps.supported ? Translation.tr("App mode needs scrcpy 4.0 or newer.") : Translation.tr("The app list has not been loaded yet.")
        TextButton {
            visible: PhoneLink.apps.supported && !PhoneLink.apps.loading
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            small: true
            icon: "refresh"
            text: Translation.tr("Load apps")
            onClicked: PhoneLink.ask("apps.refresh")
        }
    }
    Grid {
        id: grid
        anchors { left: parent.left; right: parent.right; margins: 16 }
        readonly property int lines: Math.ceil(root.items.length / root.across)
        readonly property real room: root.height - title.y - title.height - 12
        y: title.y + title.height + Math.max(4, (room - height) / 2)
        columns: root.across
        columnSpacing: 4
        rowSpacing: 10
        Repeater {
            model: root.items
            IconTile {
                required property var modelData
                width: (grid.width - 4 * (root.across - 1)) / root.across
                side: Math.min(66, width - 8, (grid.room - 10 * (grid.lines - 1)) / Math.max(1, grid.lines) - 28)
                name: modelData.name
                source: modelData.icon
                tip: Translation.tr("%1 in a window").arg(modelData.name)
                onClicked: PhoneLink.ask("apps.launch", modelData.id)
            }
        }
    }
}

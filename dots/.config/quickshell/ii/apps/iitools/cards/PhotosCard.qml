import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The latest pictures of the phone.
Item {
    id: root
    property int columns: 2
    property int rows: 3
    readonly property bool tall: root.columns === 2 && root.rows >= 3
    readonly property var items: PhoneLink.recents.items.slice(0, root.columns === 4 ? 5 : root.tall ? 4 : 3)
    Follow { topics: ["recents", "files"] }

    CardNote {
        anchors.fill: parent
        anchors.bottomMargin: 40
        visible: root.items.length === 0
        icon: "photo_library"
        text: PhoneLink.recents.state === "ready" ? Translation.tr("The phone's photos and videos show here.") : Translation.tr("Turn on the gallery on the phone: ii tools → Tools → Phone gallery.")
    }
    Item {
        id: frame
        anchors.fill: parent
        anchors.margins: 10
        readonly property var weights: [1.5, 0.8, 0.7, 1, 1].slice(0, root.items.length)
        readonly property real sum: weights.reduce((a, b) => a + b, 0)
        Repeater {
            model: root.items
            ShapedImage {
                id: photo
                required property var modelData
                required property int index
                readonly property int last: root.items.length - 1
                readonly property real rowTop: root.tall && index > 0 ? (frame.height - 4) * 0.6 + 4 : 0
                readonly property real third: (frame.width - 4 * (last - 1)) / Math.max(1, last)
                readonly property bool hovered: hover.hovered
                x: root.tall ? (index === 0 ? 0 : (index - 1) * (third + 4)) : frame.weights.slice(0, index).reduce((a, b) => a + b, 0) / frame.sum * (frame.width - 4 * last) + 4 * index
                y: rowTop
                width: root.tall ? (index === 0 ? frame.width : third) : frame.weights[index] / frame.sum * (frame.width - 4 * last)
                height: root.tall ? (index === 0 && last > 0 ? (frame.height - 4) * 0.6 : frame.height - rowTop) : frame.height
                source: PhoneLink.files.thumbs.includes(modelData.id) || PhoneLink.fixture ? `${PhoneLink.recents.thumbs}/${modelData.id}.jpg` : ""
                radii: hovered ? 40 : root.tall
                    ? [index === 0 ? 23 : 8, index === 0 ? 23 : 8, index === last ? 23 : 8, index === 1 || last === 0 ? 23 : 8]
                    : [index === 0 ? 23 : 8, index === last ? 23 : 8, index === last ? 23 : 8, index === 0 ? 23 : 8]
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Open %1").arg(modelData.name)
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: ToolsStore.openPhoto(photo.modelData.id) }
                MaterialSymbol { anchors.centerIn: parent; visible: photo.modelData.kind === "video"; text: "play_circle"; iconSize: 34; fill: 1; color: "white" }
            }
        }
    }
    DynCard {
        x: 18
        y: root.tall && root.items.length > 0 ? 18 : root.height - 54
        width: chip.implicitWidth + 24
        height: 36
        radii: 18
        clickable: true
        base: MonitorStyle.hi
        label: Translation.tr("Recent photos")
        onClicked: ToolsStore.go("gallery")
        Row {
            id: chip
            anchors.centerIn: parent
            spacing: 7
            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "photo_library"; iconSize: 18; color: MonitorStyle.tx }
            MText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Recent photos"); size: 14; axes: MonitorStyle.axesStrong }
            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "arrow_forward"; iconSize: 18; color: MonitorStyle.tx }
        }
    }
}

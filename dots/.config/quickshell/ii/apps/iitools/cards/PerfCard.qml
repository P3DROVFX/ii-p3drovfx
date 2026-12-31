import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// How the phone is doing. It only measures while this card (or its sheet) is on screen.
Item {
    id: root
    property int columns: 4
    property int rows: 2
    readonly property bool alone: root.columns === 2 && root.rows === 2
    readonly property bool beside: root.columns === 4 && root.width > 520
    Follow { topics: ["perf"] }
    PerfReader { id: reader }

    CardNote {
        anchors.fill: parent
        visible: !PhoneLink.perf.available
        icon: "monitoring"
        text: Translation.tr("This phone does not report its performance. Update ii tools on it.")
    }
    MemoryCard {
        id: memory
        visible: PhoneLink.perf.available
        x: 12
        y: 12
        reader: reader
        width: root.beside ? (root.width - 32) * 0.4 : root.width - 24
        height: root.beside || root.alone ? root.height - 24 : (root.height - 32) * 0.36
        clickable: true
        label: Translation.tr("See all of the performance")
        onClicked: ToolsStore.toggleSheet("stats")
    }
    StatTiles {
        visible: memory.visible && !root.alone
        x: root.beside ? memory.width + 20 : 12
        y: root.beside ? 12 : memory.height + 20
        width: root.width - 12 - x
        tileHeight: (root.height - y - 12 - 8) / 2
        tiles: reader.tiles
    }
}

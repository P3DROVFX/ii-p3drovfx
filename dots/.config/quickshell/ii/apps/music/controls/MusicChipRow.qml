pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

Item {
    id: root

    // Array of { id, label, symbol? }
    property var items: []
    property string selectedId: ""
    property bool showClear: false
    property bool exclusive: true
    signal selected(string itemId)
    signal cleared()

    implicitHeight: MusicStyle.chipHeight
    implicitWidth: row.implicitWidth

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: row.implicitWidth
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick

        Row {
            id: row
            spacing: MusicStyle.gapSmall
            height: parent.height

            Repeater {
                model: root.items
                delegate: MusicChip {
                    required property var modelData
                    label: modelData.label ?? ""
                    symbol: modelData.symbol ?? ""
                    selected: (modelData.id ?? "") === root.selectedId
                    exclusiveRole: root.exclusive
                    onClicked: root.selected(modelData.id ?? "")
                }
            }

            MusicChip {
                visible: root.showClear && root.selectedId.length > 0
                label: Translation.tr("Clear")
                symbol: "close"
                selected: false
                onClicked: root.cleared()
            }
        }

        WheelHandler {
            orientation: Qt.Vertical
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const maxX = Math.max(0, flick.contentWidth - flick.width);
                if (maxX <= 0) {
                    event.accepted = false;
                    return;
                }
                const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x;
                flick.contentX = Math.max(0, Math.min(maxX, flick.contentX + delta));
                event.accepted = true;
            }
        }
    }
}

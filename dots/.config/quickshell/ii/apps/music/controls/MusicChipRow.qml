pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null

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
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick

        Row {
            id: row
            spacing: MusicStyle.gapSmall
            height: parent.height

            Repeater {
                model: root.items
                delegate: MusicChip {
                    scheme: root.scheme
                    required property var modelData
                    label: modelData.label ?? ""
                    symbol: modelData.symbol ?? ""
                    selected: (modelData.id ?? "") === root.selectedId
                    exclusiveRole: root.exclusive
                    onClicked: root.selected(modelData.id ?? "")
                }
            }

            MusicChip {
                scheme: root.scheme
                visible: root.showClear && root.selectedId.length > 0
                label: Translation.tr("Clear")
                symbol: "close"
                selected: false
                onClicked: root.cleared()
            }
        }

        TouchpadScrollHandler {
            flickable: flick
            orientation: Qt.Horizontal
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Read-only facts (addresses, adapters, bands) as caption-over-value tiles. Entries are
 * `{ label, value }`; empty values are left out. Columns are balanced over the rows the
 * set needs, so a set never ends with a lone straggler.
 */
Grid {
    id: root

    property var entries: []

    readonly property var shown: root.entries.filter(entry => (entry.value ?? "").length > 0)
    readonly property real minTileWidth: 180
    readonly property int maxCols: Math.max(1, Math.floor((root.width + root.spacing) / (root.minTileWidth + root.spacing)))
    readonly property int rowCount: Math.max(1, Math.ceil(root.shown.length / root.maxCols))
    readonly property real tileWidth: Math.floor((root.width - root.spacing * (root.columns - 1)) / root.columns)

    Layout.fillWidth: true
    visible: root.shown.length > 0
    spacing: 4
    columns: Math.max(1, Math.ceil(root.shown.length / root.rowCount))

    Repeater {
        model: root.shown

        delegate: Rectangle {
            id: tile
            required property var modelData

            width: root.tileWidth
            implicitHeight: tileColumn.implicitHeight + 22
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            ColumnLayout {
                id: tileColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 14
                    rightMargin: 14
                }
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: tile.modelData.label
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    id: valueText
                    Layout.fillWidth: true
                    text: tile.modelData.value
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer2

                    HoverHandler {
                        id: valueHover
                    }
                    StyledToolTip {
                        text: tile.modelData.value
                        extraVisibleCondition: valueText.truncated && valueHover.hovered
                    }
                }
            }
        }
    }
}

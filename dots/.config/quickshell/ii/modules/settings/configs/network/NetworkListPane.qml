import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.sounds

/**
 * A pane holding one list of the Network page (networks, devices, profiles): a header
 * that states the count, its actions, the rows as one grouped shape, and an empty state
 * in place of the rows when there are none.
 */
Rectangle {
    id: root

    property string symbol: ""
    property string title: ""
    property string subtitle: ""
    property string description: ""
    property bool empty: false
    property string emptyText: ""
    property alias actions: header.actions
    default property alias rows: rowColumn.data

    implicitHeight: column.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 14

        SoundPaneHeader {
            id: header
            symbol: root.symbol
            title: root.title
            subtitle: root.subtitle
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.description.length > 0
            text: root.description
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        ColumnLayout {
            id: rowColumn
            Layout.fillWidth: true
            visible: !root.empty
            spacing: 4
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            visible: root.empty && root.emptyText.length > 0
            spacing: 14

            MaterialShapeWrappedMaterialSymbol {
                text: root.symbol
                iconSize: 20
                padding: 10
                shape: MaterialShape.Shape.Cookie7Sided
                color: Appearance.colors.colSecondaryContainer
                colSymbol: Appearance.colors.colOnSecondaryContainer
            }

            StyledText {
                Layout.fillWidth: true
                text: root.emptyText
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/// One subject of a hub page: a shape icon, a title, what it is set to right now, and the
/// controls under it. `actions` sits at the end of the header.
Rectangle {
    id: root

    property string symbol: ""
    property string title: ""
    property string subtitle: ""
    property var shape: MaterialShape.Shape.Cookie9Sided
    property alias actions: actionRow.data
    default property alias content: body.data

    Layout.fillWidth: true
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
        spacing: 18

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            MaterialShapeWrappedMaterialSymbol {
                text: root.symbol
                iconSize: 24
                padding: 12
                fill: 1
                shape: root.shape
                color: Appearance.colors.colSecondaryContainer
                colSymbol: Appearance.colors.colOnSecondaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.title
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.subtitle !== ""
                    text: root.subtitle
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            RowLayout {
                id: actionRow
                spacing: 8
            }
        }

        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: 14
        }
    }
}

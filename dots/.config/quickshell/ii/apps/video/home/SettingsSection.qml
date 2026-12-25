pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets

Column {
    id: root

    property string title: ""
    property string iconName: ""
    property var shape: MaterialShape.Shape.Cookie7Sided
    default property alias content: bodyCol.data

    width: parent ? parent.width : implicitWidth
    spacing: 8

    RowLayout {
        width: root.width
        spacing: 10

        Item { width: 2; height: 1 }

        MaterialShapeWrappedMaterialSymbol {
            shape: root.shape
            text: root.iconName
            iconSize: 16
            padding: 7
            color: VideoStyle.colPrimaryContainer
            colSymbol: VideoStyle.colOnPrimaryContainer
        }

        StyledText {
            Layout.fillWidth: true
            text: root.title
            font.family: Appearance.font.family.title
            font.pixelSize: 17
            font.variableAxes: VideoStyle.axesTitle
            color: VideoStyle.colText
            elide: Text.ElideRight
        }
    }

    Column {
        id: bodyCol
        width: root.width
        spacing: 3
    }
}

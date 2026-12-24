pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: empty
    required property string symbol
    required property string title
    property string description
    Layout.fillWidth: true
    Layout.topMargin: 24
    Layout.bottomMargin: 24
    spacing: 8
    MaterialShapeWrappedMaterialSymbol {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: 6
        shape: MaterialShape.Shape.Cookie7Sided
        text: empty.symbol
        iconSize: 32
        padding: 16
    }
    StyledText {
        Layout.fillWidth: true
        text: empty.title
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        font.family: Appearance.font.family.title
        font.variableAxes: Appearance.font.variableAxes.titleRounded
        font.pixelSize: Appearance.font.pixelSize.larger
        color: Appearance.colors.colOnSurface
    }
    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colOnSurfaceVariant
        visible: !!text
        text: empty.description
        horizontalAlignment: Text.AlignHCenter
    }
}
